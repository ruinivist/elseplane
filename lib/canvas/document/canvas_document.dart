// Defines the persisted canvas document schema, element data, and validation.
// Used by the editor, storage, clipboard, and project import/export flows.

// Immutable values stay independent of Flutter metadata.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes

import 'dart:ui';

import 'package:elseplane/attachments/attachment_reference.dart' show isPdfReference;
import 'package:elseplane/canvas/document/canvas_color.dart';
import 'package:json_annotation/json_annotation.dart';

export 'package:elseplane/canvas/document/canvas_color.dart';

part 'canvas_document.g.dart';
part 'canvas_element.dart';
part 'document_codec.dart';

// ---------- Constants ----------

const textNodeDefaultSize = Size(420, 220);
const textNodeMinimumWidth = 160.0;
const textNodeMinimumHeight = 52.0;
const canvasFontSizes = <double>[12, 13, 14, 16, 18, 24, 32, 48];
const defaultTextFontSize = 14.0;
const defaultShapeLabelFontSize = 13.0;

const codeBlockDefaultSize = Size(600, 400);
const codeBlockMinimumSize = Size(280, 240);
const mediaNodeDefaultWidth = 480.0;
const mediaNodeMinimumWidth = 120.0;
const pdfDefaultSize = Size(480, 640);
const pdfMinimumSize = Size(280, 160);
const arrowMinimumLength = 4.0;
const normalStrokeWidth = 2.0;
const normalPenWidth = 8.0;
const arrowStrokeWidthMinimum = 0.2;
const arrowStrokeWidthMaximum = 4.0;
const frameMinimumSize = Size(160, 120);
const shapeMinimumSize = Size.square(32);
const penStreamlineMinimum = 0.0;
const penStreamlineMaximum = 1.0;
const penStreamlineDefault = 0.5;
const canvasOutlineMaxDepth = 3;

// ---------- Document value ----------

typedef CanvasViewport = ({Offset offset, double scale});

const CanvasViewport defaultCanvasViewport = (offset: Offset.zero, scale: 1);
const canvasMinScale = 0.1;
const canvasMaxScale = 2.0;

// Keep positions within the range where the grid can step through cells on web.
bool isValidCanvasViewport(CanvasViewport viewport) =>
    viewport.offset.dx.abs() <= 1e15 &&
    viewport.offset.dy.abs() <= 1e15 &&
    viewport.scale.isFinite &&
    viewport.scale > 0;

CanvasViewport _canonicalViewport(CanvasViewport viewport) {
  if (!isValidCanvasViewport(viewport)) throw const FormatException('Invalid canvas viewport');
  return (offset: viewport.offset, scale: viewport.scale.clamp(canvasMinScale, canvasMaxScale));
}

/// Holds the background, ordered elements, outline, and saved view of a canvas.
/// Used as the shared document value across editing, storage, and transfer.
@_strictJson
final class CanvasDocument {
  // ---------- Construction ----------

  CanvasDocument({
    required CanvasBackgroundKind background,
    required List<CanvasElementData> elements,
    List<CanvasOutlineNode> outline = const [],
    CanvasViewport viewport = defaultCanvasViewport,
  }) : this._json(
         schemaVersion: version,
         background: background,
         elements: elements,
         outline: outline,
         viewport: viewport,
       );

  CanvasDocument._json({
    required int schemaVersion,
    required CanvasBackgroundKind background,
    required List<CanvasElementData> elements,
    required List<CanvasOutlineNode> outline,
    required CanvasViewport viewport,
  }) : this._(schemaVersion, background, List.unmodifiable(elements), List.unmodifiable(outline), viewport);

  CanvasDocument._(this.schemaVersion, this.background, this.elements, this.outline, CanvasViewport viewport)
    : viewport = _canonicalViewport(viewport);

  /// What a new canvas holds. Always another object, because the editor of one canvas must not go on in the next.
  factory CanvasDocument.empty() => CanvasDocument(background: CanvasBackgroundKind.dotGrid, elements: []);

  factory CanvasDocument.fromJson(Object? json) {
    final document = _decode(json, 'document', _$CanvasDocumentFromJson);
    validateElementRelationships(document.elements);
    document.validateOutline();
    return document;
  }

  // ---------- Constants ----------

  static const version = 15;

  static int _readVersion(Object? value) {
    if (_jsonInt(value) != version) {
      throw const FormatException('Unsupported document version');
    }
    return version;
  }

  // ---------- State ----------

  @JsonKey(name: 'version', fromJson: _readVersion)
  final int schemaVersion;
  final CanvasBackgroundKind background;
  final List<CanvasElementData> elements;
  @JsonKey(disallowNullValue: true, defaultValue: [], fromJson: _outlineFromJson)
  final List<CanvasOutlineNode> outline;
  @JsonKey(disallowNullValue: true, fromJson: _viewportFromJson, toJson: _viewportToJson)
  final CanvasViewport viewport;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CanvasDocument && viewport == other.viewport && hasSameContentAs(other);

  /// Whether everything except the saved view matches, including stacking order.
  /// Elements shared between snapshots compare by identity.
  bool hasSameContentAs(CanvasDocument other) =>
      background == other.background && valuesEqual(elements, other.elements) && valuesEqual(outline, other.outline);

  @override
  int get hashCode => Object.hash(background, viewport, Object.hashAll(elements), Object.hashAll(outline));

  // ---------- Serialization ----------

  Map<String, Object?> toJson() {
    final json = _$CanvasDocumentToJson(this);
    if (outline.isEmpty) json.remove('outline');
    return json;
  }

  // ---------- Copying ----------

  CanvasDocument copyWith({
    CanvasBackgroundKind? background,
    List<CanvasElementData>? elements,
    List<CanvasOutlineNode>? outline,
    CanvasViewport? viewport,
  }) => CanvasDocument._(
    schemaVersion,
    background ?? this.background,
    elements == null ? this.elements : List.unmodifiable(elements),
    outline == null || identical(outline, this.outline) ? this.outline : List.unmodifiable(outline),
    viewport ?? this.viewport,
  );

  void validateOutline() {
    if (outline.isEmpty) return;
    final remaining = {
      for (final element in elements)
        if (isOutlineTarget(element)) element.id,
    };
    void validate(List<CanvasOutlineNode> nodes, int depth) {
      for (final node in nodes) {
        if (depth > canvasOutlineMaxDepth) {
          throw const FormatException('Canvas outline is too deeply nested');
        }
        if (!remaining.remove(node.elementId)) {
          throw FormatException('Invalid or repeated canvas outline target: ${node.elementId}');
        }
        validate(node.children, depth + 1);
      }
    }

    validate(outline, 1);
  }
}

final class CanvasOutlineNode {
  CanvasOutlineNode({required this.elementId, List<CanvasOutlineNode> children = const []})
    : children = children.isEmpty ? const [] : List.unmodifiable(children);

  final String elementId;
  final List<CanvasOutlineNode> children;

  Map<String, Object?> toJson() => {
    'elementId': elementId,
    if (children.isNotEmpty) 'children': children.map((node) => node.toJson()).toList(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanvasOutlineNode && elementId == other.elementId && valuesEqual(children, other.children);

  @override
  int get hashCode => Object.hash(elementId, Object.hashAll(children));
}

List<CanvasOutlineNode> _outlineFromJson(Object? json, [int depth = 1]) {
  if (json is! List) throw const FormatException('Canvas outline must be a list');
  if (json.isEmpty) return const [];
  if (depth > canvasOutlineMaxDepth) {
    throw const FormatException('Canvas outline is too deeply nested');
  }
  return [
    for (final value in json) _outlineNodeFromJson(value, depth),
  ];
}

CanvasOutlineNode _outlineNodeFromJson(Object? value, int depth) {
  final node = _jsonMap(value, 'outline node');
  final id = node['elementId'];
  if (id is! String || node.keys.any((key) => key != 'elementId' && key != 'children')) {
    throw const FormatException('Canvas outline nodes require elementId and allow only optional children');
  }
  return CanvasOutlineNode(
    elementId: id,
    children: node.containsKey('children') ? _outlineFromJson(node['children'], depth + 1) : const [],
  );
}

bool isOutlineTarget(CanvasElementData value) => switch (value) {
  TextElementData() || FrameElementData() => true,
  ShapeElementData() || CodeElementData() || MediaElementData() || ArrowElementData() || PenElementData() => false,
};

bool isArrowAttachmentTarget(CanvasElementData value) => switch (value) {
  ShapeElementData() || TextElementData() || CodeElementData() || MediaElementData() => true,
  FrameElementData() || ArrowElementData() || PenElementData() => false,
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
  for (final member in byId.values.whereType<FrameMemberData>()) {
    if (member.frameId != null && byId[member.frameId] is! FrameElementData) {
      throw FormatException('Invalid frame owner: ${member.frameId}');
    }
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
