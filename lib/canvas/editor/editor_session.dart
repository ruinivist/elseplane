// Owns the open document, interaction state, and accepted edit operations.
// Used by Workspace for durability and canvas presentation for edit requests.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_history.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:flutter/foundation.dart';

export 'editor_history.dart' show CanvasTool;

// ---------- Context and defaults ----------

enum EditorField { markdown, source, title, mediaUrl, frameName, shapeText }

enum CanvasOutlineDropPosition { before, inside, after }

typedef EditorContext = ({String id, EditorField field});

/// What the user is working on: selected objects, or the one field being typed in.
sealed class CanvasInteraction;

/// An empty selection means that nothing is selected or being typed in.
final class Selection extends CanvasInteraction {
  Selection([Iterable<String> ids = const []]) : ids = Set.unmodifiable(ids);
  final Set<String> ids;
}

final class Typing extends CanvasInteraction {
  Typing(this.field);
  final EditorContext field;
}

typedef DrawingDefaults = ({
  Color color,
  double width,
  double streamline,
  ShapeKind shapeKind,
  Color shapeColor,
  Color? shapeFill,
  double shapeWidth,
  Color arrowColor,
  ArrowStrokeStyle arrowStyle,
  double arrowWidth,
});

extension DrawingDefaultsChanges on DrawingDefaults {
  DrawingDefaults copyWith({
    Color? color,
    double? width,
    double? streamline,
    ShapeKind? shapeKind,
    Color? shapeColor,
    Color? shapeFill,
    bool clearShapeFill = false,
    double? shapeWidth,
    Color? arrowColor,
    ArrowStrokeStyle? arrowStyle,
    double? arrowWidth,
  }) => (
    color: color ?? this.color,
    width: width ?? this.width,
    streamline: streamline ?? this.streamline,
    shapeKind: shapeKind ?? this.shapeKind,
    shapeColor: shapeColor ?? this.shapeColor,
    shapeFill: clearShapeFill ? null : shapeFill ?? this.shapeFill,
    shapeWidth: shapeWidth ?? this.shapeWidth,
    arrowColor: arrowColor ?? this.arrowColor,
    arrowStyle: arrowStyle ?? this.arrowStyle,
    arrowWidth: arrowWidth ?? this.arrowWidth,
  );
}

// ---------- Session ----------

/// Coordinates edits and interaction state for one open canvas.
/// Owned by Workspace and observed by canvas presentation.
class EditorSession extends ChangeNotifier {
  // ---------- Construction ----------

  EditorSession(CanvasDocument document, {required Color initialColor, DrawingDefaults? defaults})
    : _defaults =
          defaults ??
          (
            color: initialColor,
            width: 4,
            streamline: penStreamlineDefault,
            shapeKind: ShapeKind.roundedRectangle,
            shapeColor: initialColor,
            shapeFill: null,
            shapeWidth: 2,
            arrowColor: initialColor,
            arrowStyle: ArrowStrokeStyle.solid,
            arrowWidth: 2,
          ),
      _document = document {
    _validateDocument(document);
    _byId = {for (final value in document.elements) value.id: value};
    _lifetimes = {for (final id in _byId.keys) id: Object()};
    _history = EditorHistory(_snapshot);
  }

  // ---------- State ----------

  CanvasDocument _document;
  late Map<String, CanvasElementData> _byId;
  late Map<String, Object> _lifetimes;
  late final EditorHistory _history;
  final _operationFinished = ChangeNotifier();
  Listenable get operationFinished => _operationFinished;
  final _documentChanges = ChangeNotifier();
  final _toolChanges = ValueNotifier<CanvasTool>(CanvasTool.select);
  CanvasInteraction _interaction = Selection();
  CanvasTool _tool = CanvasTool.select;
  bool _live = true;
  int _restorationGeneration = 0;
  DrawingDefaults _defaults;
  DrawingDefaults get defaults => _defaults;
  CanvasDocument get document => _document;
  Listenable get documentChanges => _documentChanges;
  ValueListenable<CanvasTool> get toolListenable => _toolChanges;
  CanvasInteraction get interaction => _interaction;

  /// Empty while typing.
  Set<String> get selectedIds => switch (_interaction) {
    Selection(:final ids) => ids,
    Typing() => const {},
  };
  bool isSelected(String id) => selectedIds.contains(id);
  EditorContext? get editing => switch (_interaction) {
    Typing(:final field) => field,
    Selection() => null,
  };

  /// The object that shows its buttons and options: the one being typed in, or the only selected one.
  String? get controlsId => editing?.id ?? selectedIds.singleOrNull;
  CanvasTool get tool => _tool;
  bool get isLive => _live;
  int get restorationGeneration => _restorationGeneration;
  EditorSnapshot get _snapshot => (
    document: document.viewport == defaultCanvasViewport
        ? document
        : document.copyWith(viewport: defaultCanvasViewport),
    tool: tool,
  );

  CanvasElementData? element(String id) => _byId[id];
  Object? elementLifetime(String id) => _lifetimes[id];

  void setDrawingDefaults(DrawingDefaults value) {
    if (!_live || value == _defaults) return;
    _defaults = value;
    notifyListeners();
  }

  // ---------- Interaction state and history ----------

  /// Selects exactly [ids], which ends typing.
  void setSelection(Iterable<String> ids) {
    if (!_live) return;
    final next = Selection(ids);
    assert(next.ids.isEmpty || tool == CanvasTool.select, 'Only the Select tool can have a selection');
    if (next.ids.any((id) => element(id) == null)) throw ArgumentError('Unknown selected element');
    if (editing != null) {
      finishOperation();
    } else if (setEquals(next.ids, selectedIds)) {
      return;
    }
    _interaction = next;
    notifyListeners();
  }

  /// Starts typing in [field].
  void editField(EditorContext field) {
    if (!_live || field == editing) return;
    assert(tool == CanvasTool.select, 'Only the Select tool can open a field');
    final target = element(field.id);
    final valid = switch (field.field) {
      EditorField.markdown => target is TextElementData,
      EditorField.source => target is CodeElementData,
      EditorField.title => target is CodeElementData || target is MediaElementData && target.pdf != null,
      EditorField.mediaUrl => target is MediaElementData,
      EditorField.frameName => target is FrameElementData,
      EditorField.shapeText => target is ShapeElementData,
    };
    if (!valid) throw ArgumentError('Unknown editing field');
    finishOperation();
    _interaction = Typing(field);
    notifyListeners();
  }

  /// Selects the object being typed in, if any.
  void endTyping() {
    if (editing case final field?) setSelection([field.id]);
  }

  void chooseTool(CanvasTool value) {
    if (!_live) return;
    finishOperation();
    _applyTool(value);
    finishOperation();
  }

  void _applyTool(CanvasTool value) {
    _interaction = Selection();
    _tool = value;
    _notifyInteraction();
  }

  void finishOperation() {
    if (!_live) return;
    _history.finish(_snapshot);
    _operationFinished.notifyListeners();
  }

  // Without a step to take, both still clear the interaction state.
  void undo() => _restore(_history.undo(_snapshot));
  void redo() => _restore(_history.redo(_snapshot));

  /// Drops the unfinished edits of a drag and returns to the interaction state [before] it, with typing ended.
  /// A drag ends typing before it edits, so while a field is open there is only text, which stays.
  void cancelOperation(CanvasInteraction before) {
    if (editing != null) return;
    _restore(
      _history.cancel(_snapshot),
      select: switch (before) {
        Selection(:final ids) => ids,
        Typing(:final field) => [field.id],
      },
    );
  }

  void _restore(EditorSnapshot? snapshot, {Iterable<String> select = const []}) {
    if (!_live) return;
    if (snapshot == null) return setSelection(const []);
    final restored = snapshot.document.viewport == document.viewport
        ? snapshot.document
        : snapshot.document.copyWith(viewport: document.viewport);
    final changed = document != restored;
    _restorationGeneration++;
    _tool = snapshot.tool;
    if (changed) _setDocument(restored);
    _interaction = Selection(select.where(_byId.containsKey));
    _notifyInteraction();
    if (changed) _documentChanges.notifyListeners();
  }

  // ---------- Document operations ----------

  bool setViewport(CanvasViewport viewport) {
    if (!_live || viewport == document.viewport || !isValidCanvasViewport(viewport)) return false;
    _document = document.copyWith(viewport: viewport);
    _documentChanges.notifyListeners();
    return true;
  }

  bool isElementInOutline(String id) => _findOutlineNode(document.outline, id) != null;

  void setElementInOutline(String id, {required bool included}) {
    if (!_live ||
        (element(id) is! TextElementData && element(id) is! FrameElementData) ||
        included == isElementInOutline(id)) {
      return;
    }
    _commitOutline(
      included ? [...document.outline, CanvasOutlineNode(elementId: id)] : _pruneOutline(document.outline, {id}),
    );
  }

  bool canMoveOutlineNode(String sourceId, String targetId, CanvasOutlineDropPosition position) =>
      _movedOutline(sourceId, targetId, position) != null;

  bool moveOutlineNode(String sourceId, String targetId, CanvasOutlineDropPosition position) {
    final outline = _movedOutline(sourceId, targetId, position);
    if (outline == null) return false;
    _commitOutline(outline);
    return true;
  }

  List<CanvasOutlineNode>? _movedOutline(String sourceId, String targetId, CanvasOutlineDropPosition position) {
    if (!_live || sourceId == targetId) return null;
    final root = document.outline;
    final source = _findOutlineNode(root, sourceId);
    if (source == null ||
        _findOutlineNode(source.children, targetId) != null ||
        _findOutlineNode(root, targetId) == null) {
      return null;
    }
    final withoutSource = _rewriteOutline(root, (node) => node.elementId == sourceId ? [] : [node]);
    final next = _rewriteOutline(withoutSource, (node) {
      if (node.elementId != targetId) return [node];
      return switch (position) {
        CanvasOutlineDropPosition.before => [source, node],
        CanvasOutlineDropPosition.inside => [
          CanvasOutlineNode(elementId: node.elementId, children: [...node.children, source]),
        ],
        CanvasOutlineDropPosition.after => [node, source],
      };
    });

    bool fits(List<CanvasOutlineNode> nodes, int depth) =>
        nodes.isEmpty || depth <= canvasOutlineMaxDepth && nodes.every((node) => fits(node.children, depth + 1));

    return listEquals(root, next) || !fits(next, 1) ? null : next;
  }

  void _commitOutline(List<CanvasOutlineNode> outline) {
    finishOperation();
    _publish(document.copyWith(outline: outline));
    finishOperation();
  }

  static CanvasOutlineNode? _findOutlineNode(List<CanvasOutlineNode> nodes, String id) {
    for (final node in nodes) {
      if (node.elementId == id) return node;
      if (_findOutlineNode(node.children, id) case final found?) return found;
    }
    return null;
  }

  static List<CanvasOutlineNode> _pruneOutline(List<CanvasOutlineNode> nodes, Set<String> removed) =>
      _rewriteOutline(nodes, (node) => removed.contains(node.elementId) ? node.children : [node]);

  static List<CanvasOutlineNode> _rewriteOutline(
    List<CanvasOutlineNode> nodes,
    Iterable<CanvasOutlineNode> Function(CanvasOutlineNode) replace,
  ) {
    if (nodes.isEmpty) return nodes;
    final next = <CanvasOutlineNode>[];
    for (final node in nodes) {
      final children = _rewriteOutline(node.children, replace);
      next.addAll(
        replace(
          identical(children, node.children) ? node : CanvasOutlineNode(elementId: node.elementId, children: children),
        ),
      );
    }
    return listEquals(nodes, next) ? nodes : next;
  }

  /// With a [result], also returns to Select and applies it in the same operation.
  void insert(List<CanvasElementData> values, {CanvasInteraction? result, bool finish = true}) {
    if (!_live || values.isEmpty) return;
    final next = document.copyWith(
      elements: [...values.whereType<FrameElementData>(), ...document.elements, ...values.whereType<FrameMemberData>()],
    );
    _validateDocument(next);
    finishOperation();
    if (result != null) {
      _tool = CanvasTool.select;
      _interaction = result;
    }
    _publish(next);
    if (finish) finishOperation();
  }

  void convertElements(Iterable<CanvasElementData> replacements) {
    if (!_live) return;
    final converted = <String, CanvasElementData>{};
    final removedFromOutline = <String>{};
    for (final value in replacements) {
      final current = element(value.id);
      if (converted.containsKey(value.id) ||
          !(current is TextElementData && value is CodeElementData ||
              current is CodeElementData && value is TextElementData)) {
        throw ArgumentError('Expected a unique Text or Code block of the opposite type');
      }
      converted[value.id] = value;
      if (current is TextElementData) removedFromOutline.add(value.id);
    }
    if (converted.isEmpty) return;
    final next = document.copyWith(
      elements: [for (final value in document.elements) converted[value.id] ?? value],
      outline: _pruneOutline(document.outline, removedFromOutline),
    );
    _validateDocument(next);
    finishOperation();
    _interaction = Selection(converted.keys);
    _publish(next);
    finishOperation();
  }

  void remove(Iterable<String> ids, {Map<String, ({Offset? start, Offset? end})> resolvedEnds = const {}}) {
    if (!_live) return;
    final removed = ids.toSet();
    if (!removed.any(_byId.containsKey)) return;
    _remove(removed, resolvedEnds: resolvedEnds);
  }

  void _remove(
    Set<String> removed, {
    Set<String> detach = const {},
    Map<String, ({Offset? start, Offset? end})> resolvedEnds = const {},
  }) {
    final elements = <CanvasElementData>[];
    for (var value in document.elements) {
      if (removed.contains(value.id)) continue;
      if (value is ArrowElementData) value = _detachRemovedTargets(value, removed, resolvedEnds[value.id]);
      if (value is FrameMemberData && removed.contains(value.frameId)) {
        value = value.copyWith(clearFrameId: true, autoFrame: true);
      } else if (value is FrameMemberData && detach.contains(value.id)) {
        value = value.copyWith(clearFrameId: true, autoFrame: false);
      }
      elements.add(value);
    }
    _interaction = switch (_interaction) {
      Selection(:final ids) => Selection(ids.difference(removed)),
      Typing(:final field) when removed.contains(field.id) => Selection(),
      final typing => typing,
    };
    _publish(document.copyWith(elements: elements, outline: _pruneOutline(document.outline, removed)));
  }

  ArrowElementData _detachRemovedTargets(
    ArrowElementData arrow,
    Set<String> removed,
    ({Offset? start, Offset? end})? resolved,
  ) {
    final detachStart = removed.contains(arrow.startAttachment?.targetId);
    final detachEnd = removed.contains(arrow.endAttachment?.targetId);
    if (!detachStart && !detachEnd) return arrow;
    return arrow.copyWith(
      start: detachStart ? resolved?.start : null,
      end: detachEnd ? resolved?.end : null,
      clearStartAttachment: detachStart,
      clearEndAttachment: detachEnd,
    )..validate();
  }

  void setBackground(CanvasBackgroundKind value) => _publish(document.copyWith(background: value));

  bool ownerLocked(CanvasElementData? value) => value is FrameMemberData && _byId[value.frameId]?.locked == true;
  bool isLocked(String id) => element(id)?.locked == true || ownerLocked(element(id));
  Iterable<FrameMemberData> members(String id) =>
      document.elements.whereType<FrameMemberData>().where((m) => m.frameId == id);

  bool hasMembers(String id) => members(id).isNotEmpty;

  Set<String> withFrameMembers(Iterable<String> targets) {
    final ids = targets.toSet();
    ids.addAll(document.elements.whereType<FrameMemberData>().where((m) => ids.contains(m.frameId)).map((m) => m.id));
    return ids;
  }

  /// What the Lock command would do to [ids]. It does nothing if the returned ids are empty.
  ({bool lock, Set<String> ids}) lockChange(Set<String> ids) {
    if (ids.any((id) => element(id) == null)) return (lock: true, ids: const {});
    final lockable = ids.where((id) => !isLocked(id)).toSet();
    if (lockable.isNotEmpty) return (lock: true, ids: lockable);
    final unlockable = ids.where((id) => element(id)!.locked).toSet();
    return unlockable.isEmpty ? (lock: true, ids: const {}) : (lock: false, ids: unlockable);
  }

  void toggleLock(Set<String> ids) {
    if (!_live) return;
    final change = lockChange(ids);
    if (change.ids.isEmpty) return;
    finishOperation();
    _change(change.ids, (v) => v.copyWith(locked: change.lock));
    finishOperation();
  }

  void setFrameName(String id, String name) => _change([id], (v) => (v as FrameElementData).copyWith(name: name));

  void resizeFrame(String id, Offset delta) => _transform([id], (v) {
    final f = v as FrameElementData;
    return f.copyWith(
      size: Size(
        (f.size.width + delta.dx).clamp(frameMinimumSize.width, double.infinity),
        (f.size.height + delta.dy).clamp(frameMinimumSize.height, double.infinity),
      ),
    );
  });

  void fitFrame(String id, Rect Function(CanvasElementData) bounds) {
    if (!_live) return;
    final frame = element(id);
    if (frame is! FrameElementData || frame.locked) return;
    final contents = members(id).toList();
    if (contents.isEmpty) return;
    final rect = fittedFrame(contents.map(bounds));
    finishOperation();
    _change([id], (v) => frame.copyWith(position: rect.topLeft, size: rect.size));
    finishOperation();
  }

  bool canTransfer(Set<String> ids) =>
      ids.isNotEmpty && ids.every((id) => element(id) is FrameMemberData && !ownerLocked(element(id)));

  void transfer(Set<String> ids, String? owner) {
    if (!_live) return;
    if (!canTransfer(ids) || owner != null && (element(owner) is! FrameElementData || isLocked(owner))) return;
    finishOperation();
    _change(ids, (v) => (v as FrameMemberData).copyWith(frameId: owner, clearFrameId: owner == null, autoFrame: false));
    finishOperation();
  }

  void ungroup(Set<String> ids) {
    if (!_live) return;
    if (ids.any((id) => element(id) == null)) return;
    final wrappers = ids.where((id) => element(id) is FrameElementData).toSet();
    final detach = ids.where((id) {
      final v = element(id);
      return v is FrameMemberData && v.frameId != null && !wrappers.contains(v.frameId) && !ownerLocked(v);
    }).toSet();
    if (wrappers.isEmpty && detach.isEmpty) return;
    finishOperation();
    _remove(wrappers, detach: detach);
    finishOperation();
  }

  Iterable<FrameElementData> get _unlockedFrames =>
      document.elements.reversed.whereType<FrameElementData>().where((f) => !f.locked);

  String? _containingFrame(Iterable<FrameElementData> frames, Offset point) =>
      frames.where((f) => frameBody(f).contains(point)).firstOrNull?.id;

  String? frameAt(Offset point) => _containingFrame(_unlockedFrames, point);

  bool canDrop(CanvasElementData? value) => value is FrameMemberData && value.autoFrame && !isLocked(value.id);

  Iterable<FrameMemberData> dropMembers(Set<String> ids) =>
      ids.map(element).whereType<FrameMemberData>().where((v) => canDrop(v) && !ids.contains(v.frameId));

  void placeMember(
    FrameMemberData value,
    Offset Function(FrameMemberData) center,
    ArrowGeometry Function(ArrowElementData) resolve, {
    CanvasInteraction? result,
  }) {
    if (!_live) return;
    final owner = value.autoFrame ? resolveFrames([value], center, resolve)[value.id] : null;
    insert([value.copyWith(frameId: owner)], result: result);
  }

  Map<String, String?> resolveFrames(
    Iterable<FrameMemberData> values,
    Offset Function(FrameMemberData) center,
    ArrowGeometry Function(ArrowElementData) resolve, {
    FrameElementData? drawn,
  }) {
    final frames = drawn == null ? _unlockedFrames.toList() : [drawn];
    if (frames.isEmpty) {
      return {
        for (final v in values)
          if (!ownerLocked(v)) v.id: null,
      };
    }
    final owners = <String, String?>{};
    String? owner(String? id) {
      if (owners.containsKey(id)) return owners[id];
      final target = _byId[id];
      return target is FrameMemberData ? target.frameId : null;
    }

    for (final v in values) {
      if (v is ArrowElementData || ownerLocked(v)) continue;
      owners[v.id] = _containingFrame(frames, center(v));
    }
    for (final arrow in values.whereType<ArrowElementData>()) {
      if (ownerLocked(arrow)) continue;
      final a = owner(arrow.startAttachment?.targetId);
      final b = owner(arrow.endAttachment?.targetId);
      final g = resolve(arrow);
      owners[arrow.id] = frames
          .where((f) {
            if (a != null && a != f.id || b != null && b != f.id) return false;
            final body = frameBody(f);
            return (a == f.id || body.contains(g.start)) && (b == f.id || body.contains(g.end));
          })
          .firstOrNull
          ?.id;
    }
    return owners;
  }

  void applyDrop(Map<String, String?> owners) {
    if (!_live) return;
    final eligible = owners.keys.where((id) {
      final v = element(id);
      final owner = owners[id];
      return canDrop(v) && (owner == null || element(owner) is FrameElementData && !isLocked(owner));
    });
    _change(
      eligible,
      (v) => (v as FrameMemberData).copyWith(frameId: owners[v.id], clearFrameId: owners[v.id] == null),
    );
  }

  void setAutoFrame(
    Set<String> ids,
    bool enabled,
    Offset Function(FrameMemberData) center,
    ArrowGeometry Function(ArrowElementData) resolve,
  ) {
    if (!_live || !canTransfer(ids)) return;
    final owners = enabled ? resolveFrames(ids.map((id) => element(id)! as FrameMemberData), center, resolve) : null;
    finishOperation();
    _change(
      ids,
      (v) => (v as FrameMemberData).copyWith(
        autoFrame: enabled,
        frameId: owners?[v.id],
        clearFrameId: enabled && owners?[v.id] == null,
      ),
    );
    finishOperation();
  }

  void createFrame(
    FrameElementData frame,
    Offset Function(FrameMemberData) center,
    ArrowGeometry Function(ArrowElementData) resolve, {
    Set<String>? wrap,
  }) {
    if (!_live || wrap != null && !canTransfer(wrap)) return;
    final adopted =
        wrap ??
        resolveFrames(
          document.elements.whereType<FrameMemberData>().where((v) => v.frameId == null && v.autoFrame),
          center,
          resolve,
          drawn: frame,
        ).entries.where((e) => e.value != null).map((e) => e.key).toSet();
    final next = document.copyWith(
      elements: [
        frame,
        for (final v in document.elements)
          if (v is FrameMemberData && adopted.contains(v.id))
            v.copyWith(frameId: frame.id, autoFrame: wrap == null)
          else
            v,
      ],
      outline: [
        ...document.outline,
        CanvasOutlineNode(elementId: frame.id),
      ],
    );
    _validateDocument(next);
    finishOperation();
    _tool = CanvasTool.select;
    _interaction = Selection([frame.id]);
    _publish(next);
    finishOperation();
  }

  void _transform(Iterable<String> ids, CanvasElementData Function(CanvasElementData) change, {bool promote = false}) =>
      _change(ids.where((id) => !isLocked(id)), change, promote: promote);

  void move(Iterable<String> ids, Offset delta, {bool promote = true}) {
    if (delta == Offset.zero) return;
    _transform(
      withFrameMembers(ids),
      (value) => moveElement(value, delta, keepAttachedEndpoints: true),
      promote: promote,
    );
  }

  void resizeText(String id, Size renderedSize, Offset delta) =>
      _transform([id], (value) => resizeTextElement(value as TextElementData, renderedSize, delta), promote: true);

  void resizeCode(String id, Size size) =>
      _transform([id], (value) => resizeCodeElement(value as CodeElementData, size), promote: true);

  void resizeMedia(String id, Offset delta, double aspectRatio) =>
      _transform([id], (value) => resizeMediaElement(value as MediaElementData, delta, aspectRatio), promote: true);

  void resizeShape(String id, Offset delta) =>
      _transform([id], (value) => resizeShapeElement(value as ShapeElementData, delta), promote: true);

  void rotate(String id, double angle) => _transform(
    [id],
    (value) => switch (value) {
      final TextElementData a => a.copyWith(rotation: angle),
      final CodeElementData a => a.copyWith(rotation: angle),
      final MediaElementData a => a.copyWith(rotation: angle),
      _ => throw ArgumentError('Element does not support rotation'),
    },
    promote: true,
  );

  void setArrowPoint(String id, int index, Offset position) =>
      _transform([id], (value) => moveArrowPoint(value as ArrowElementData, index, position), promote: true);

  void setArrowEndpoint(
    String id, {
    required bool start,
    required Offset position,
    required Offset opposite,
    ArrowAttachment? attachment,
  }) => _transform([id], (value) {
    final arrow = value as ArrowElementData;
    if (attachment != null) {
      validateArrowAttachment(attachment, element(attachment.targetId));
      if (attachment == (start ? arrow.startAttachment : arrow.endAttachment)) return arrow;
    }
    final point = attachment == null
        ? minimumLengthArrowPoint(position, opposite, start ? arrow.start : arrow.end)
        : position;
    return start
        ? arrow.copyWith(start: point, startAttachment: attachment, clearStartAttachment: attachment == null)
        : arrow.copyWith(end: point, endAttachment: attachment, clearEndAttachment: attachment == null);
  }, promote: true);

  void setMarkdown(String id, String markdown) =>
      _change([id], (a) => (a as TextElementData).copyWith(markdown: markdown), promote: true);
  void setShapeText(String id, String text) =>
      _change([id], (a) => (a as ShapeElementData).copyWith(text: text), promote: true);
  void setShapeLabelStyle(String id, {double? fontSize, String? fontFamily, Color? color, bool clearColor = false}) =>
      _change(
        [id],
        (a) => (a as ShapeElementData).copyWith(
          labelFontSize: fontSize,
          labelFontFamily: fontFamily,
          labelColor: color,
          clearLabelColor: clearColor,
        ),
      );
  void setTextStyle(String id, TextNodeStyle style) =>
      _change([id], (a) => (a as TextElementData).copyWith(style: style));
  void setCodeSource(String id, String source) =>
      _change([id], (a) => (a as CodeElementData).copyWith(source: source), promote: true);
  void setCodeTitle(String id, String title) =>
      _change([id], (a) => (a as CodeElementData).copyWith(title: title), promote: true);
  void setCodeLanguage(String id, CodeLanguage language) =>
      _change([id], (a) => (a as CodeElementData).copyWith(language: language));
  void setCodeBackground(String id, BlockBackgroundKind background) =>
      _change([id], (a) => (a as CodeElementData).copyWith(background: background));
  void setLineNumbers(String id, {required bool value}) =>
      _change([id], (a) => (a as CodeElementData).copyWith(showLineNumbers: value));
  void setPdfTitle(String id, String title) => _change([id], (value) {
    final media = value as MediaElementData;
    final pdf = media.pdf!;
    return media.copyWith(pdf: (title: title, height: pdf.height, position: pdf.position));
  }, promote: true);

  void setPdfPosition(String id, PdfPosition position) {
    final media = element(id);
    if (!_live || media is! MediaElementData || media.pdf == null || media.pdf!.position == position) return;
    _change([id], (value) => (value as MediaElementData).withPdfPosition(position));
  }

  /// Records an image's measured shape without adding an undo step.
  void setMediaAspectRatio(String id, double aspectRatio) {
    final media = element(id);
    if (!_live || media is! MediaElementData || media.aspectRatio == aspectRatio) return;
    _change([id], (value) => (value as MediaElementData).copyWith(aspectRatio: aspectRatio));
  }

  bool setMediaUrl(String id, String url, {PdfView? pdf, double? aspectRatio}) {
    if (!_live) return false;
    _change(
      [id],
      (a) => (a as MediaElementData).copyWith(url: url, pdf: pdf, aspectRatio: aspectRatio),
      promote: true,
    );
    return true;
  }

  void setShapeOptions(
    String id, {
    ShapeKind? kind,
    Color? strokeColor,
    Color? fillColor,
    bool clearFillColor = false,
    double? strokeWidth,
  }) => _change(
    [id],
    (a) => (a as ShapeElementData).copyWith(
      kind: kind,
      strokeColor: strokeColor,
      fillColor: fillColor,
      clearFillColor: clearFillColor,
      strokeWidth: strokeWidth,
    ),
  );
  void setArrowOptions(String id, {Color? color, ArrowStrokeStyle? strokeStyle, double? strokeWidth}) => _change([
    id,
  ], (a) => (a as ArrowElementData).copyWith(color: color, strokeStyle: strokeStyle, strokeWidth: strokeWidth));

  // ---------- Ordering ----------

  void promoteAuto(Iterable<String> ids) {
    final targets = ids.toSet();
    final promoted = document.elements
        .where((a) => a is! FrameElementData && targets.contains(a.id) && a.autoArrange)
        .toList();
    if (promoted.isEmpty) return;
    final promotedIds = promoted.map((a) => a.id).toSet();
    _publish(
      document.copyWith(elements: [...document.elements.where((a) => !promotedIds.contains(a.id)), ...promoted]),
    );
  }

  void arrange(Iterable<String> ids, List<String>? proposedOrder) {
    final targets = ids.toSet();
    final byId = {for (final a in document.elements) a.id: a};
    if (targets.any((id) => !byId.containsKey(id))) throw ArgumentError('Unknown arrangement target');
    final order = proposedOrder ?? byId.keys.toList();
    if (order.length != byId.length ||
        order.toSet().length != byId.length ||
        order.any((id) => !byId.containsKey(id))) {
      throw ArgumentError('Expected every document ID once');
    }
    if (listEquals(order, byId.keys.toList())) return;
    _publish(
      document.copyWith(
        elements: [
          for (final id in order)
            if (targets.contains(id)) byId[id]!.copyWith(autoArrange: false) else byId[id]!,
        ],
      ),
    );
  }

  void setAutoArrange(Iterable<String> ids, {required bool value}) {
    final targets = ids.where((id) => element(id) is! FrameElementData).toSet();
    if (targets.any((id) => element(id) == null)) throw ArgumentError('Unknown arrangement target');
    final next = [
      for (final a in document.elements)
        if (targets.contains(a.id)) a.copyWith(autoArrange: value) else a,
    ];
    final promoted = value ? next.where((a) => targets.contains(a.id)).toList() : <CanvasElementData>[];
    _publish(document.copyWith(elements: value ? [...next.where((a) => !targets.contains(a.id)), ...promoted] : next));
  }

  // ---------- Publication and lifetime ----------

  void _change(Iterable<String> ids, CanvasElementData Function(CanvasElementData) change, {bool promote = false}) {
    if (!_live) return;
    final targets = ids.toSet();
    if (targets.any((id) => element(id) == null)) throw ArgumentError('Unknown element');
    var changed = false;
    final values = <CanvasElementData>[];
    for (final current in document.elements) {
      if (!targets.contains(current.id)) {
        values.add(current);
        continue;
      }
      final next = change(current);
      if (next.id != current.id || next.runtimeType != current.runtimeType) {
        throw ArgumentError('An edit must preserve identity');
      }
      next.validate();
      changed |= next != current;
      values.add(next == current ? current : next);
    }
    if (!changed) return;
    final enabled = promote
        ? values
              .where((a) => a is! FrameElementData && targets.contains(a.id) && a.autoArrange)
              .map((a) => a.id)
              .toSet()
        : <String>{};
    _publish(
      document.copyWith(
        elements: [...values.where((a) => !enabled.contains(a.id)), ...values.where((a) => enabled.contains(a.id))],
      ),
    );
  }

  void _publish(CanvasDocument next) {
    if (!_live || next == document) return;
    _setDocument(next);
    _notifyInteraction();
    _documentChanges.notifyListeners();
  }

  void _notifyInteraction() {
    _toolChanges.value = _tool;
    notifyListeners();
  }

  void _setDocument(CanvasDocument next) {
    if (!identical(next.elements, document.elements)) {
      _lifetimes = {
        for (final value in next.elements)
          value.id: _byId[value.id]?.runtimeType == value.runtimeType ? _lifetimes[value.id]! : Object(),
      };
      _byId = {for (final value in next.elements) value.id: value};
    }
    _document = next;
  }

  static void _validateDocument(CanvasDocument document) {
    try {
      validateElementRelationships(document.elements);
      document.validateOutline();
    } on FormatException catch (error) {
      throw ArgumentError(error.message);
    }
    for (final a in document.elements) {
      a.validate();
    }
  }

  void endLifetime() {
    if (!_live) return;
    _restorationGeneration++;
    _live = false;
  }

  @override
  void dispose() {
    endLifetime();
    _operationFinished.dispose();
    _documentChanges.dispose();
    _toolChanges.dispose();
    super.dispose();
  }
}
