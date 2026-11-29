// Defines the persisted canvas document schema, element data, and validation.
// Used by the editor, storage, clipboard, and project import/export flows.

// Immutable values stay independent of Flutter metadata.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes

import 'dart:ui';

import 'package:json_annotation/json_annotation.dart';

part 'canvas_document.g.dart';
part 'canvas_element.dart';
part 'document_codec.dart';

// ---------- Constants ----------

const textNodeMinimumWidth = 160.0;
const textNodeMinimumHeight = 52.0;
const canvasFontSizes = <double>[12, 13, 14, 16, 18, 24, 32, 48];
const defaultTextFontSize = 14.0;
const defaultShapeLabelFontSize = 13.0;

const codeBlockMinimumSize = Size(280, 240);
const mediaNodeMinimumWidth = 120.0;
const arrowMinimumLength = 4.0;
const arrowStrokeWidthMinimum = 1.0;
const arrowStrokeWidthMaximum = 5.75;
const shapeMinimumSize = Size.square(32);
const penStreamlineMinimum = 0.0;
const penStreamlineMaximum = 1.0;
const penStreamlineDefault = 0.5;

// ---------- Document value ----------

/// Holds the background, ordered elements, and navigation index of a canvas.
/// Used as the shared document value across editing, storage, and transfer.
@_strictJson
final class CanvasDocument {
  // ---------- Construction ----------

  CanvasDocument({
    required CanvasBackgroundKind background,
    required List<CanvasElementData> elements,
    List<CanvasIndexNode> index = const [],
  }) : this._json(schemaVersion: version, background: background, elements: elements, index: index);

  CanvasDocument._json({
    required int schemaVersion,
    required CanvasBackgroundKind background,
    required List<CanvasElementData> elements,
    required List<CanvasIndexNode> index,
  }) : this._(schemaVersion, background, List.unmodifiable(elements), List.unmodifiable(index));

  CanvasDocument._(this.schemaVersion, this.background, this.elements, this.index);

  factory CanvasDocument.fromJson(Object? json) {
    final CanvasDocument document;
    try {
      document = _decode(json, 'document', _$CanvasDocumentFromJson);
      // Treat a tree too deep for the codec as an invalid imported document.
      // ignore: avoid_catching_errors
    } on StackOverflowError {
      throw const FormatException('Canvas index is too deeply nested');
    }
    if (document.schemaVersion != version) {
      throw const FormatException('document.version must be $version');
    }
    validateElementRelationships(document.elements);
    document.validateIndex();
    return document;
  }

  // ---------- Constants ----------

  static const version = 9;

  // ---------- State ----------

  @JsonKey(name: 'version', fromJson: _jsonInt)
  final int schemaVersion;
  final CanvasBackgroundKind background;
  final List<CanvasElementData> elements;
  @JsonKey(required: true)
  final List<CanvasIndexNode> index;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanvasDocument &&
          background == other.background &&
          _valuesEqual(elements, other.elements) &&
          _valuesEqual(index, other.index);

  @override
  int get hashCode => Object.hash(background, Object.hashAll(elements), Object.hashAll(index));

  // ---------- Serialization ----------

  Map<String, Object?> toJson() => _$CanvasDocumentToJson(this);

  // ---------- Copying ----------

  CanvasDocument copyWith({
    CanvasBackgroundKind? background,
    List<CanvasElementData>? elements,
    List<CanvasIndexNode>? index,
  }) => CanvasDocument._(
    schemaVersion,
    background ?? this.background,
    elements == null ? this.elements : List.unmodifiable(elements),
    index == null || identical(index, this.index) ? this.index : List.unmodifiable(index),
  );

  void validateIndex() {
    if (index.isEmpty) return;
    final remaining = {
      for (final element in elements)
        if (isCanvasIndexTarget(element)) element.id,
    };
    final pending = [...index];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (!remaining.remove(node.elementId)) {
        throw FormatException('Invalid or repeated canvas index target: ${node.elementId}');
      }
      if (node.label.isEmpty || node.label != node.label.trim()) {
        throw const FormatException('Canvas index labels must be nonblank and trimmed');
      }
      pending.addAll(node.children);
    }
  }
}

enum CanvasIndexDropPosition { before, inside, after }

@_strictJson
final class CanvasIndexNode {
  CanvasIndexNode({required this.elementId, required this.label, List<CanvasIndexNode> children = const []})
    : children = children.isEmpty ? const [] : List.unmodifiable(children);

  CanvasIndexNode._json({required String elementId, required String label, List<CanvasIndexNode> children = const []})
    : this(elementId: elementId, label: label, children: children);

  factory CanvasIndexNode.fromJson(Object? json) => _$CanvasIndexNodeFromJson(_jsonMap(json, 'index node'));

  final String elementId;
  final String label;
  @JsonKey(disallowNullValue: true)
  final List<CanvasIndexNode> children;

  Map<String, Object?> toJson() {
    final json = _$CanvasIndexNodeToJson(this);
    if (children.isEmpty) json.remove('children');
    return json;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanvasIndexNode &&
          elementId == other.elementId &&
          label == other.label &&
          _valuesEqual(children, other.children);

  @override
  int get hashCode => Object.hash(elementId, label, Object.hashAll(children));
}

bool isCanvasIndexTarget(CanvasElementData? value) =>
    value is TextElementData || value is CodeElementData || value is ShapeElementData;

bool isArrowAttachmentTarget(CanvasElementData value) => switch (value) {
  ShapeElementData() || TextElementData() || CodeElementData() || MediaElementData() => true,
  ArrowElementData() || PenElementData() => false,
};

void validateArrowAttachment(ArrowAttachment attachment, CanvasElementData? target) {
  if (attachment.targetId.isEmpty) {
    throw const FormatException('Arrow attachment targetId must not be empty');
  }
  if (target == null || target.id != attachment.targetId || !isArrowAttachmentTarget(target)) {
    throw FormatException('Invalid arrow attachment target: ${attachment.targetId}');
  }
}

void validateElementRelationships(Iterable<CanvasElementData> elements) {
  final byId = <String, CanvasElementData>{};
  for (final element in elements) {
    if (byId.containsKey(element.id)) {
      throw FormatException('Duplicate canvas element id: ${element.id}');
    }
    byId[element.id] = element;
  }
  for (final arrow in byId.values.whereType<ArrowElementData>()) {
    if (arrow.startAttachment case final attachment?) {
      validateArrowAttachment(attachment, byId[attachment.targetId]);
    }
    if (arrow.endAttachment case final attachment?) {
      validateArrowAttachment(attachment, byId[attachment.targetId]);
    }
  }
}
