// Owns the open document, interaction state, and accepted edit operations.
// Used by Workspace for durability and canvas presentation for edit requests.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/media_geometry.dart';
import 'package:elseplane/canvas/session/code_fence.dart';
import 'package:elseplane/canvas/session/editor_history.dart';
import 'package:elseplane/canvas/session/element_cloning.dart';
import 'package:elseplane/canvas/session/element_creation.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

// ---------- Context and defaults ----------

enum CanvasTool { select, text, code, media, shape, frame, pen, arrow, eraser }

enum EditorField { markdown, source, title, mediaUrl, frameName }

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
  CanvasColor color,
  double width,
  double streamline,
  ShapeKind shapeKind,
  CanvasColor shapeColor,
  CanvasColor? shapeFill,
  double shapeWidth,
  CanvasColor arrowColor,
  ArrowStrokeStyle arrowStyle,
  double arrowWidth,
});

extension DrawingDefaultsChanges on DrawingDefaults {
  DrawingDefaults copyWith({
    CanvasColor? color,
    double? width,
    double? streamline,
    ShapeKind? shapeKind,
    CanvasColor? shapeColor,
    CanvasColor? shapeFill,
    bool clearShapeFill = false,
    double? shapeWidth,
    CanvasColor? arrowColor,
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

  EditorSession(CanvasDocument document, {DrawingDefaults? defaults})
    : _defaults =
          defaults ??
          (
            color: defaultCanvasColor,
            width: normalPenWidth,
            streamline: penStreamlineDefault,
            shapeKind: ShapeKind.roundedRectangle,
            shapeColor: defaultCanvasColor,
            shapeFill: null,
            shapeWidth: normalStrokeWidth,
            arrowColor: defaultCanvasColor,
            arrowStyle: ArrowStrokeStyle.solid,
            arrowWidth: normalStrokeWidth,
          ),
      _document = document,
      _layout = CanvasLayout(document, urlPanelHeight: mediaUrlPanelMinimumHeight) {
    _validateDocument(document);
    _lifetimes = {for (final value in document.elements) value.id: Object()};
    _history = EditorHistory(_snapshot);
  }

  // ---------- State ----------

  CanvasDocument _document;
  CanvasLayout _layout;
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

  /// Where everything in the current document is. Replaced when the elements or the height of the link field change.
  CanvasLayout get layout => _layout;

  /// Sets the height of the link field, which depends on the text size. Tells no listeners, because the
  /// view measures it while building.
  void setUrlPanelHeight(double value) {
    if (value != _layout.urlPanelHeight) _layout = CanvasLayout(document, urlPanelHeight: value);
  }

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
  CanvasDocument get _snapshot =>
      document.viewport == defaultCanvasViewport ? document : document.copyWith(viewport: defaultCanvasViewport);

  CanvasElementData? element(String? id) => _layout.element(id);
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
      EditorField.markdown => target is TextElementData || target is ShapeElementData,
      EditorField.source => target is CodeElementData,
      EditorField.title => target is CodeElementData || target is MediaElementData && target.pdf != null,
      EditorField.mediaUrl => target is MediaElementData,
      EditorField.frameName => target is FrameElementData,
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

  /// Drops the unfinished edits and continues with [interaction].
  void cancelOperation(CanvasInteraction interaction) => _restore(_history.cancel(_snapshot), interaction);

  void _restore(CanvasDocument? completed, [CanvasInteraction? interaction]) {
    if (!_live) return;
    if (completed == null) return setSelection(const []);
    final restored = completed.viewport == document.viewport
        ? completed
        : completed.copyWith(viewport: document.viewport);
    final changed = document != restored;
    _restorationGeneration++;
    if (changed) _setDocument(restored);
    _interaction = switch (interaction ?? Selection()) {
      Selection(:final ids) => Selection(ids.where((id) => element(id) != null)),
      final typing => typing,
    };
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

  void _commitOutline(List<CanvasOutlineNode> outline) => _commit(document.copyWith(outline: outline));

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
  void insert(List<CanvasElementData> values, {CanvasInteraction? result}) {
    if (!_live || values.isEmpty) return;
    _commit(_withInserted(values), result: result);
  }

  /// Adds an empty Text and opens it for typing.
  void addText(
    Offset position, {
    required String fontFamily,
    BlockBackgroundKind background = BlockBackgroundKind.glass,
  }) => _addOpen(
    newText(position: position, fontFamily: fontFamily, background: background),
    position,
    EditorField.markdown,
  );

  /// Adds an empty Code block that fits a view of [viewSize] pixels at [scale], and opens it for typing.
  void addCode(Offset position, {required Size viewSize, required double scale}) =>
      _addOpen(newCode(position: position, viewSize: viewSize, scale: scale), position, EditorField.source);

  /// Adds an empty media element and opens its link field.
  void addMedia(Offset position) => _addOpen(newMedia(position: position), position, EditorField.mediaUrl);

  /// The pressed [position] decides the frame, not the center of [value].
  void _addOpen(FrameMemberData value, Offset position, EditorField field) =>
      insert([value.copyWith(frameId: frameAt(position))], result: Typing((id: value.id, field: field)));

  CanvasDocument _withInserted(List<CanvasElementData> values) {
    final next = document.copyWith(
      elements: [...values.whereType<FrameElementData>(), ...document.elements, ...values.whereType<FrameMemberData>()],
    );
    _validateDocument(next);
    return next;
  }

  /// Adds copies of [ids] and selects them. At [scale], they appear at a fixed distance on screen.
  void duplicate(Set<String> ids, {required double scale}) {
    if (!_live || ids.isEmpty) return;
    final copies = insertDragCopies(ids, const Offset(24, 24) / scale).values.toSet();
    drop(copies);
    setSelection(topLevelIds(copies.map(element).nonNulls));
    finishOperation();
  }

  /// Returns the ID of each copy by that of its original. Leaves the undo step open for the drag.
  Map<String, String> insertDragCopies(Iterable<String> ids, Offset offset) {
    final copies = cloneElements(captureElements(this, ids));
    final next = _withInserted([for (final value in copies.elements) moveElement(value, offset)]);
    finishOperation();
    _publish(next);
    return copies.ids;
  }

  /// Turns Text blocks into Code and Code into Text in [fontFamily], and selects the results.
  void convert(Set<String> ids, {required String fontFamily}) {
    final converted = {
      for (final id in ids)
        if (element(id) case final TextElementData text)
          id: codeFromText(text)
        else if (element(id) case final CodeElementData code)
          id: textFromCode(code, fontFamily: fontFamily),
    };
    if (converted.isEmpty) return;
    _commit(
      document.copyWith(
        elements: [for (final value in document.elements) converted[value.id] ?? value],
        outline: _pruneOutline(document.outline, ids),
      ),
      result: Selection(converted.keys),
    );
  }

  void delete(Iterable<String> ids) {
    final removed = ids.toSet();
    if (!_live || !removed.any((id) => element(id) != null)) return;
    finishOperation();
    _remove(removed);
    finishOperation();
  }

  /// Removes what the eraser touches, except locked elements. Leaves the undo step open for the drag.
  void erase(Iterable<String> ids) {
    final removed = ids.where((id) => element(id) != null && !isLocked(id)).toSet();
    if (removed.isNotEmpty) _remove(removed);
  }

  /// Arrows attached to a removed element stay where they are and end freely.
  void _remove(Set<String> removed, {Set<String> detach = const {}}) {
    final elements = <CanvasElementData>[];
    for (var value in document.elements) {
      if (removed.contains(value.id)) continue;
      if (value is ArrowElementData) value = _detachRemovedTargets(value, removed);
      if (value is FrameMemberData && removed.contains(value.frameId)) {
        value = value.copyWith(clearFrameId: true, autoFrame: true);
      } else if (value is FrameMemberData && detach.contains(value.id)) {
        value = value.copyWith(clearFrameId: true, autoFrame: false);
      }
      elements.add(value);
    }
    _interaction = switch (_interaction) {
      Selection(:final ids) when ids.any(removed.contains) => Selection(ids.difference(removed)),
      Typing(:final field) when removed.contains(field.id) => Selection(),
      final unaffected => unaffected,
    };
    _publish(document.copyWith(elements: elements, outline: _pruneOutline(document.outline, removed)));
  }

  ArrowElementData _detachRemovedTargets(ArrowElementData arrow, Set<String> removed) {
    final detachStart = removed.contains(arrow.startAttachment?.targetId);
    final detachEnd = removed.contains(arrow.endAttachment?.targetId);
    if (!detachStart && !detachEnd) return arrow;
    final line = layout.arrow(arrow.id);
    return arrow.copyWith(
      start: detachStart ? line.start : null,
      end: detachEnd ? line.end : null,
      clearStartAttachment: detachStart,
      clearEndAttachment: detachEnd,
    )..validate();
  }

  void setBackground(CanvasBackgroundKind value) => _commit(document.copyWith(background: value));

  bool ownerLocked(CanvasElementData? value) => value is FrameMemberData && element(value.frameId)?.locked == true;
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
    final lockable = ids.where((id) => element(id) != null && !isLocked(id)).toSet();
    if (lockable.isNotEmpty) return (lock: true, ids: lockable);
    final unlockable = ids.where((id) => element(id)?.locked == true).toSet();
    return (lock: unlockable.isEmpty, ids: unlockable);
  }

  void toggleLock(Set<String> ids) {
    final change = lockChange(ids);
    _commit(_changed(document, change.ids, (v) => v.copyWith(locked: change.lock)));
  }

  void setFrameName(String id, String name) => _change([id], (v) => (v as FrameElementData).copyWith(name: name));

  void fitFrame(String id) {
    final frame = element(id);
    if (frame is! FrameElementData || frame.locked) return;
    final contents = members(id).toList();
    if (contents.isEmpty) return;
    final rect = layout.frameAround(contents);
    _commit(_changed(document, {id}, (_) => frame.copyWith(position: rect.topLeft, size: rect.size)));
  }

  bool canTransfer(Set<String> ids) =>
      ids.isNotEmpty && ids.every((id) => element(id) is FrameMemberData && !ownerLocked(element(id)));

  void transfer(Set<String> ids, String? owner) {
    if (!canTransfer(ids) || owner != null && (element(owner) is! FrameElementData || isLocked(owner))) return;
    _commit(
      _changed(
        document,
        ids,
        (v) => (v as FrameMemberData).copyWith(frameId: owner, clearFrameId: owner == null, autoFrame: false),
      ),
    );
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

  void placeMember(FrameMemberData value, {CanvasInteraction? result}) {
    if (!_live) return;
    final owner = value.autoFrame ? resolveFrames([value])[value.id] : null;
    insert([value.copyWith(frameId: owner)], result: result);
  }

  /// The frame each of [values] belongs to by position. They don't have to be in the document.
  Map<String, String?> resolveFrames(Iterable<FrameMemberData> values, {FrameElementData? drawn}) {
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
      final target = element(id);
      return target is FrameMemberData ? target.frameId : null;
    }

    for (final v in values) {
      if (v is ArrowElementData || ownerLocked(v)) continue;
      owners[v.id] = _containingFrame(frames, layout.center(v));
    }
    for (final arrow in values.whereType<ArrowElementData>()) {
      if (ownerLocked(arrow)) continue;
      final a = owner(arrow.startAttachment?.targetId);
      final b = owner(arrow.endAttachment?.targetId);
      final g = layout.resolveArrow(arrow);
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

  /// The frame that dropping [ids] now would put each of them in.
  Map<String, String?> drops(Set<String> ids) => ids.isEmpty ? const {} : resolveFrames(dropMembers(ids).toList());

  void drop(Set<String> ids) {
    if (!_live) return;
    final owners = drops(ids);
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

  void setAutoFrame(Set<String> ids, {required bool enabled}) {
    if (!canTransfer(ids)) return;
    final owners = enabled ? resolveFrames(ids.map((id) => element(id)! as FrameMemberData)) : null;
    _commit(
      _changed(
        document,
        ids,
        (v) => (v as FrameMemberData).copyWith(
          autoFrame: enabled,
          frameId: owners?[v.id],
          clearFrameId: enabled && owners?[v.id] == null,
        ),
      ),
    );
  }

  /// Adds a frame at [rect], which takes the free elements inside it.
  void createFrame(Rect rect) {
    final frame = _newFrame(rect);
    final adopted = resolveFrames(
      document.elements.whereType<FrameMemberData>().where((v) => v.frameId == null && v.autoFrame),
      drawn: frame,
    ).entries.where((e) => e.value != null).map((e) => e.key).toSet();
    _insertFrame(frame, adopted, auto: true);
  }

  void wrapInFrame(Set<String> ids) {
    if (!canTransfer(ids)) return;
    _insertFrame(_newFrame(layout.frameAround(ids.map((id) => element(id)!))), ids, auto: false);
  }

  static FrameElementData _newFrame(Rect rect) => FrameElementData(
    id: const Uuid().v4(),
    position: rect.topLeft,
    size: rect.size,
    color: defaultCanvasColor,
  );

  void _insertFrame(FrameElementData frame, Set<String> adopted, {required bool auto}) {
    final next = document.copyWith(
      elements: [
        frame,
        for (final v in document.elements)
          if (v is FrameMemberData && adopted.contains(v.id)) v.copyWith(frameId: frame.id, autoFrame: auto) else v,
      ],
      outline: [
        ...document.outline,
        CanvasOutlineNode(elementId: frame.id),
      ],
    );
    _validateDocument(next);
    _commit(next, result: Selection([frame.id]));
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

  /// Resizes from the body [start], whose bottom right corner has moved by [delta] canvas units.
  void resize(String id, Rect start, Offset delta) =>
      _transform([id], (value) => resizeElement(value, start, delta), promote: true);

  void rotate(String id, double angle) =>
      _transform([id], (value) => (value as RotatingMemberData).copyWith(rotation: angle), promote: true);

  /// Moves the arrow's control point at [index].
  void setArrowBend(String id, int index, Offset position) => _transform([id], (value) {
    final arrow = value as ArrowElementData;
    return arrow.copyWith(controls: List.of(arrow.controls)..[index] = position);
  }, promote: true);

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

  /// Changes the text of a Text block or a shape label.
  void setMarkdown(String id, String markdown) => _change(
    [id],
    (a) => a is ShapeElementData ? a.copyWith(text: markdown) : (a as TextElementData).copyWith(markdown: markdown),
    promote: true,
  );
  void setCodeSource(String id, String source) =>
      _change([id], (a) => (a as CodeElementData).copyWith(source: source), promote: true);
  void setCodeTitle(String id, String title) =>
      _change([id], (a) => (a as CodeElementData).copyWith(title: title), promote: true);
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

  void setMediaUrl(String id, String url) =>
      _change([id], (a) => (a as MediaElementData).copyWith(url: url), promote: true);

  /// Applies an option of one element and returns whether that changed anything.
  /// A change [starts] and [ends] an undo step. Without one, the open step, such as typing, goes on.
  bool editOption<T extends CanvasElementData>(
    String id,
    T Function(T) change, {
    bool starts = true,
    bool ends = true,
  }) {
    if (!_live) return false;
    final next = _changed(document, {id}, (value) => change(value as T));
    if (identical(next, document)) return false;
    if (starts) finishOperation();
    _publish(next);
    if (ends) finishOperation();
    return true;
  }

  /// Applies something that finished loading as its own undo step, beneath the typing or drag in progress.
  void applyLoaded<T extends CanvasElementData>(String id, T Function(T) change, {bool promote = false}) {
    if (!_live) return;
    CanvasElementData apply(CanvasElementData value) => change(value as T);
    // Changes nothing here if the open operation added the element. Then only the edit below applies.
    _history.insert(_snapshot, (completed) => _changed(completed, {id}, apply, promote: promote));
    _change([id], apply, promote: promote);
  }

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

  void arrange(Set<String> ids, ArrangeAction action) {
    final order = layout.arrangedOrder(ids, action);
    if (order == null) return;
    _commit(
      document.copyWith(
        elements: [
          for (final id in order)
            if (ids.contains(id)) element(id)!.copyWith(autoArrange: false) else element(id)!,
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
    _commit(document.copyWith(elements: value ? [...next.where((a) => !targets.contains(a.id)), ...promoted] : next));
  }

  // ---------- Publication and lifetime ----------

  /// Applies [next] as its own undo step. Without a change, the open step, such as typing, goes on.
  /// With a [result], also returns to Select and applies it.
  void _commit(CanvasDocument next, {CanvasInteraction? result}) {
    if (!_live || next == document) return;
    finishOperation();
    if (result != null) {
      _tool = CanvasTool.select;
      _interaction = result;
    }
    _publish(next);
    finishOperation();
  }

  void _change(Iterable<String> ids, CanvasElementData Function(CanvasElementData) change, {bool promote = false}) {
    if (!_live) return;
    final targets = ids.toSet();
    if (targets.any((id) => element(id) == null)) throw ArgumentError('Unknown element');
    _publish(_changed(document, targets, change, promote: promote));
  }

  /// Returns [source] itself if [change] changes nothing.
  static CanvasDocument _changed(
    CanvasDocument source,
    Set<String> targets,
    CanvasElementData Function(CanvasElementData) change, {
    bool promote = false,
  }) {
    var changed = false;
    final values = <CanvasElementData>[];
    for (final current in source.elements) {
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
    if (!changed) return source;
    final enabled = promote
        ? values
              .where((a) => a is! FrameElementData && targets.contains(a.id) && a.autoArrange)
              .map((a) => a.id)
              .toSet()
        : <String>{};
    return source.copyWith(
      elements: [...values.where((a) => !enabled.contains(a.id)), ...values.where((a) => enabled.contains(a.id))],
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
          value.id: element(value.id)?.runtimeType == value.runtimeType ? _lifetimes[value.id]! : Object(),
      };
      _layout = CanvasLayout(next, urlPanelHeight: _layout.urlPanelHeight);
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
