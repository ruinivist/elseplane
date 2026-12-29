// Arbitrates canvas pointer sequences and groups accepted editor operations.
// Used by CanvasView and element controls through lifetime-bound input targets.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_cloning.dart';
import 'package:elseplane/canvas/editor/tools/arrow_tool.dart';
import 'package:elseplane/canvas/editor/tools/frame_tool.dart';
import 'package:elseplane/canvas/editor/tools/pen_tool.dart';
import 'package:elseplane/canvas/editor/tools/shape_tool.dart';
import 'package:elseplane/canvas/geometry/arrow_anchor_geometry.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;

bool _supportsCanvasEditing(PointerDeviceKind kind) => switch (kind) {
  PointerDeviceKind.mouse || PointerDeviceKind.stylus || PointerDeviceKind.invertedStylus => true,
  _ => false,
};

// ---------- View boundary ----------

/// Supplies measured viewport operations without giving input ownership of the grid.
/// Implemented by the document-to-grid projection.
abstract interface class CanvasInputViewport {
  double get scale;
  Offset globalToScreen(Offset globalPosition);
  void stopAnimation();
  Offset screenToCanvas(Offset screenPosition);
  Iterable<String> overlapping(Rect screenRect);
  Iterable<String> hitTest(Offset globalPosition);
  void startPan(Offset screenPosition);
  void updatePan(Offset screenPosition, Offset screenDelta);
  void endPan(Velocity velocity);
}

// ---------- Gesture states ----------

sealed class _Gesture {
  const _Gesture(this.pointer);
  final int pointer;
}

sealed class _TransformGesture extends _Gesture {
  _TransformGesture(super.pointer, this.pressedId, this.selection, {required this.duplicate});
  final String pressedId;
  String? copyId;
  String get id => copyId ?? pressedId;
  Set<String> selection;
  final bool duplicate;
  final pendingDrop = <String, Object?>{};
  bool transforming = false;
}

final class _ObjectGesture extends _TransformGesture {
  _ObjectGesture(
    super.pointer,
    super.pressedId,
    super.selection, {
    required super.duplicate,
    required this.modified,
    required this.spaceHeld,
    required this.control,
    required this.slop,
  });
  final bool modified;
  final bool spaceHeld;
  final bool control;
  final double slop;
  Offset pendingMove = Offset.zero;
}

final class _PanGesture extends _Gesture {
  _PanGesture(PointerDownEvent event, this.start, this.slop, {this.menuTarget})
    : velocity = (VelocityTracker.withKind(event.kind)..addPosition(event.timeStamp, start)),
      super(event.pointer);
  final Offset start;
  final double slop;
  final VelocityTracker velocity;
  final String? menuTarget;
  bool started = false;
}

final class _MarqueeGesture extends _Gesture {
  _MarqueeGesture(super.pointer, this.start, this.slop, this.selection, {required this.toggle});
  final Offset start;
  final double slop;
  final Set<String> selection;
  final bool toggle;
  Offset? end;
}

final class _DrawingGesture extends _Gesture {
  const _DrawingGesture(super.pointer);
}

final class _ArrowDragGesture extends _TransformGesture {
  _ArrowDragGesture(super.pointer, super.pressedId, this.start, this.slop, super.selection, {required super.duplicate});
  final Offset start;
  final double slop;
  bool moving = false;
}

final class _EraserGesture extends _Gesture {
  const _EraserGesture(super.pointer);
}

final class _QuickTextTap {
  _QuickTextTap(this.down, {this.previous});
  final PointerDownEvent down;
  _QuickTextTap? previous;
  CanvasInputTarget? labelTarget;
  bool resolved = false;
  bool empty = false;
  Duration? released;

  void resolveEmpty() {
    resolved = true;
    empty = true;
    if (previous?.empty != true) previous = null;
  }

  void resolveLabel(CanvasInputTarget target) {
    resolved = true;
    labelTarget = target;
    final earlier = previous?.labelTarget;
    if (earlier == null || earlier.id != target.id || !identical(earlier._lifetime, target._lifetime)) {
      previous = null;
    }
  }
}

// ---------- Pointer ownership ----------

/// Owns pointer arbitration, creation drafts, and interaction cancellation.
/// The session remains the sole document writer; views supply focus and layout effects.
class CanvasInput extends ChangeNotifier {
  CanvasInput({
    required this.session,
    required this.viewport,
    required this.enabled,
    required this.panSlop,
    required this.onCloseMenu,
    required this.onOpenMenu,
    required this.onEndEditing,
    required this.onEndShapeEditing,
    required this.onFocusElement,
    required this.onPlace,
    required this.onQuickText,
    required this.isFocusedEditorAt,
    required this.onStroke,
    required this.onArrow,
    required this.resolveArrow,
    required this.onShape,
    ValueChanged<Rect>? onFrame,
    this.headerHit,
    this.onDrop,
    ArrowSnap? Function(Offset)? snapArrow,
    Offset? Function(ArrowAttachment)? resolveArrowAnchor,
    void Function(Iterable<String>)? removeElements,
  }) : _removeElements = removeElements ?? session.remove {
    pen = PenTool(session: () => session, onStroke: onStroke);
    arrow = ArrowTool(
      session: () => session,
      onArrow: onArrow,
      snapArrow: snapArrow,
      resolveAnchor: resolveArrowAnchor,
      screenToCanvas: viewport.screenToCanvas,
    );
    frame = FrameTool((rect) => onFrame?.call(rect))..addListener(notifyListeners);
    shape = ShapeTool(session: () => session, onShape: onShape);
    arrow.addListener(notifyListeners);
    shape.addListener(notifyListeners);
    modifierPressed.addListener(_modifierChanged);
    _restoration = session.restorationGeneration;
    _tool = session.tool;
    _observedDocument = session.document;
    session.addListener(_sessionChanged);
    session.operationFinished.addListener(_operationFinished);
  }

  final EditorSession session;
  final CanvasInputViewport viewport;
  final bool Function() enabled;
  final double Function(PointerDeviceKind) panSlop;
  final VoidCallback onCloseMenu;
  final void Function(String? id, Offset globalPosition) onOpenMenu;
  final void Function({bool commitMediaDraft, bool keepActive}) onEndEditing;
  final VoidCallback onEndShapeEditing;
  final void Function(String id, {bool edit}) onFocusElement;
  final ValueChanged<Offset> onPlace;
  final ValueChanged<Offset> onQuickText;
  final bool Function(Offset globalPosition) isFocusedEditorAt;
  final ValueChanged<RawPenStroke> onStroke;
  final ValueChanged<ArrowElementData> onArrow;
  final ArrowGeometry Function(ArrowElementData) resolveArrow;
  final ValueChanged<ShapeElementData> onShape;
  final void Function(Iterable<String>) _removeElements;
  late final PenTool pen;
  late final ArrowTool arrow;
  late final ShapeTool shape;
  late final FrameTool frame;
  final bool Function(String, Offset)? headerHit;
  final ValueChanged<Set<String>>? onDrop;
  Set<String> get moving => switch (_gesture) {
    _TransformGesture(:final pendingDrop) => {
      for (final e in pendingDrop.entries)
        if (identical(session.elementLifetime(e.key), e.value) && !session.isLocked(e.key)) e.key,
    },
    _ => const {},
  };

  void _releaseTransform() {
    final gesture = _gesture;
    _gesture = null;
    if (gesture is _ObjectGesture && gesture.copyId != null && session.activeId == gesture.pressedId) {
      session.setActive(null);
    }
  }

  void _finishMove({required bool commit}) {
    final ids = moving;
    _releaseTransform();
    if (commit && ids.isNotEmpty) onDrop?.call(ids);
    if (ids.isNotEmpty) notifyListeners();
  }

  final ValueNotifier<bool> modifierPressed = ValueNotifier(false);
  final pointerPosition = ValueNotifier<Offset?>(null);
  final _pointers = <int, PointerDeviceKind>{};
  final _blockedPointers = <int>{};
  _Gesture? _gesture;
  _QuickTextTap? _quickTextTap;
  bool _spaceHeld = false;
  int _generation = 0;
  late int _restoration;
  late CanvasTool _tool;
  late CanvasDocument _observedDocument;
  bool _disposed = false;
  bool _promotingForActivation = false;

  void _modifierChanged() {
    if (modifierPressed.value) cancelQuickText();
  }

  bool get blocked => !enabled() || _blockedPointers.isNotEmpty;
  bool get altPressed => HardwareKeyboard.instance.isAltPressed;
  bool get spaceHeld => _spaceHeld;
  set spaceHeld(bool value) {
    if (_spaceHeld == value) return;
    _spaceHeld = value;
    if (value) cancelQuickText();
    notifyListeners();
  }

  Rect? get marquee => switch (_gesture) {
    _MarqueeGesture(:final start, end: final end?) => Rect.fromPoints(start, end),
    _ => null,
  };
  Set<String> get selectionBeforePointer => switch (_gesture) {
    _ObjectGesture(:final selection) => selection,
    _ => session.selectedIds,
  };
  bool hasPointer(int pointer) => _pointers.containsKey(pointer);
  bool get placing => switch (session.tool) {
    CanvasTool.text || CanvasTool.code || CanvasTool.media => true,
    _ => false,
  };

  CanvasInputTarget target(String id) => CanvasInputTarget._(this, id);

  CanvasInputTarget elementEntry(String id) => CanvasInputTarget._(this, id, stable: true);

  /// Captures the accepted object press for a recognizer tracking [pointer].
  /// A binding remains tied to that press even after a replacement gesture.
  CanvasInputTarget? bindObjectPress(String id, int pointer) {
    final gesture = _gesture;
    if (gesture is! _ObjectGesture || gesture.pointer != pointer || gesture.pressedId != id) return null;
    final binding = target(id).._sequence = gesture;
    return binding.current ? binding : null;
  }

  void _sessionChanged() {
    final document = session.document;
    if (!identical(document, _observedDocument)) {
      if (!_promotingForActivation || !_sameElements(_observedDocument, document)) cancelQuickText();
      _observedDocument = document;
      final gesture = _gesture;
      if (gesture is _TransformGesture &&
          (session.element(gesture.pressedId) == null || session.element(gesture.id) == null)) {
        interrupt();
      }
    }
    if (!session.isLive || _restoration != session.restorationGeneration || _tool != session.tool) {
      interrupt();
      _restoration = session.restorationGeneration;
      _tool = session.tool;
    }
  }

  bool _sameElements(CanvasDocument first, CanvasDocument second) {
    if (first.background != second.background || first.elements.length != second.elements.length) return false;
    final old = {for (final value in first.elements) value.id: value};
    return second.elements.every((value) => identical(old[value.id], value));
  }

  void chooseTool(CanvasTool tool) {
    if (!enabled()) return;
    endInteraction();
    session.chooseTool(tool);
  }

  void toggleTool(CanvasTool tool) => chooseTool(session.tool == tool ? CanvasTool.select : tool);

  void finishOperation() => session.finishOperation();

  // A session edit (including a delayed paste) can close a drag before release.
  void _operationFinished() {
    if (_gesture case _TransformGesture(transforming: true)) {
      _releaseTransform();
      _blockedPointers.addAll(_pointers.keys);
      notifyListeners();
    }
  }

  void interrupt() {
    if (_disposed) return;
    _generation++;
    cancelQuickText();
    _blockedPointers.addAll(_pointers.keys);
    _cancelGesture();
    spaceHeld = false;
  }

  void endInteraction({bool commitMediaDraft = true}) {
    onCloseMenu();
    interrupt();
    session.finishOperation();
    onEndEditing(commitMediaDraft: commitMediaDraft);
  }

  void _cancelGesture() {
    pen.cancel();
    arrow.cancel();
    frame.cancel();
    shape.cancel();
    final gesture = _gesture;
    _releaseTransform();
    if (gesture is _MarqueeGesture) session.setSelection(gesture.selection);
    if (gesture is _ObjectGesture && gesture.transforming ||
        gesture is _EraserGesture ||
        gesture is _ArrowDragGesture) {
      session.finishOperation();
    }
    notifyListeners();
  }

  void _releasePointer(int pointer) {
    _pointers.remove(pointer);
    // The last blocked release makes the canvas available again.
    if (_blockedPointers.remove(pointer) && _blockedPointers.isEmpty) notifyListeners();
  }

  bool canHandle(PointerEvent event) {
    if (_disposed || !_supportsCanvasEditing(event.kind)) return false;
    if (blocked) return false;
    final gesture = _gesture;
    if (event is PointerDownEvent &&
        gesture != null &&
        gesture.pointer != event.pointer &&
        _pointers.containsKey(gesture.pointer)) {
      return false;
    }
    return true;
  }

  void _observeDown(PointerDownEvent event) {
    if (_disposed || !_supportsCanvasEditing(event.kind)) return;
    if (_pointers.containsKey(event.pointer)) return;
    if (_gesture case _TransformGesture(:final pointer) when !_pointers.containsKey(pointer)) {
      _cancelGesture();
    }
    _pointers[event.pointer] = event.kind;
    if (blocked) _blockedPointers.add(event.pointer);
    final previous = _quickTextTap;
    final second =
        previous?.released != null &&
        previous!.down.kind == event.kind &&
        previous.resolved &&
        event.timeStamp >= previous.released! &&
        event.timeStamp - previous.released! <= kDoubleTapTimeout &&
        event.timeStamp - previous.down.timeStamp >= kDoubleTapMinTime &&
        (event.position - previous.down.position).distance <= kDoubleTapSlop;
    if (!canHandle(event) ||
        session.tool != CanvasTool.select ||
        spaceHeld ||
        modifierPressed.value ||
        altPressed ||
        event.buttons != kPrimaryButton ||
        event.kind != PointerDeviceKind.mouse ||
        isFocusedEditorAt(event.position)) {
      cancelQuickText();
    } else {
      _quickTextTap = _QuickTextTap(event, previous: second ? previous : null);
    }
  }

  void cancelQuickText() => _quickTextTap = null;

  bool _completeQuickText(PointerUpEvent event) {
    final tap = _quickTextTap;
    if (tap == null || tap.down.pointer != event.pointer) return false;
    if ((event.position - tap.down.position).distance > panSlop(event.kind) || spaceHeld || modifierPressed.value) {
      cancelQuickText();
      return false;
    }
    if (!tap.resolved) {
      if (viewport.hitTest(tap.down.position).isNotEmpty) {
        cancelQuickText();
        return false;
      }
      tap.resolveEmpty();
    }
    final previous = tap.previous;
    if (previous == null || previous.released == null || !previous.resolved) {
      tap.released = event.timeStamp;
      return false;
    }
    cancelQuickText();
    if (tap.empty) {
      final position = viewport.screenToCanvas(viewport.globalToScreen(tap.down.position));
      endInteraction();
      session.setSelection(const []);
      onQuickText(position);
    } else {
      final target = tap.labelTarget;
      if (target == null || !target.attached) return false;
      target.activate(edit: true);
    }
    return true;
  }

  void pointerDown(PointerDownEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    final seen = _pointers.containsKey(event.pointer);
    _observeDown(event);
    pointerPosition.value = event.localPosition;
    if (seen || !canHandle(event)) return;
    // The grid pans while Space is held, so no tool may see the press.
    if (spaceHeld) return;
    if (session.tool == CanvasTool.eraser) {
      if (event.kind != PointerDeviceKind.mouse || event.buttons == kPrimaryButton) {
        _gesture = _EraserGesture(event.pointer);
        _erase(event.position);
      }
      return;
    }
    if (session.tool == CanvasTool.pen) {
      _gesture = _DrawingGesture(event.pointer);
      pen.onPointerDown(event);
      return;
    }
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons == kSecondaryButton &&
        session.tool == CanvasTool.select) {
      viewport.stopAnimation();
      _gesture = _PanGesture(event, event.localPosition, 4);
      return;
    }
    if (event.buttons != kPrimaryButton) return;
    final position = viewport.screenToCanvas(event.localPosition);
    if (placing) {
      onPlace(position);
      return;
    }
    if (session.tool == CanvasTool.frame || session.tool == CanvasTool.arrow || session.tool == CanvasTool.shape) {
      _gesture = _DrawingGesture(event.pointer);
      if (session.tool == CanvasTool.arrow) arrow.onPointerDown(event, position);
      if (session.tool == CanvasTool.shape) shape.onPointerDown(event, position);
      if (session.tool == CanvasTool.frame) frame.onPointerDown(event, position);
      return;
    }
    onEndEditing();
    final previous = session.selectedIds;
    final toggle = modifierPressed.value;
    if (!toggle) session.setSelection(const []);
    if (event.kind != PointerDeviceKind.mouse) return;
    _gesture = _MarqueeGesture(event.pointer, event.localPosition, panSlop(event.kind), previous, toggle: toggle);
    notifyListeners();
  }

  void pointerMove(PointerMoveEvent event) {
    if (!canHandle(event)) return;
    pointerPosition.value = event.localPosition;
    final tap = _quickTextTap;
    if (tap != null &&
        tap.down.pointer == event.pointer &&
        ((event.position - tap.down.position).distance > panSlop(event.kind) ||
            (event.position - tap.down.position).distance > kDoubleTapTouchSlop)) {
      cancelQuickText();
    }
    switch (_gesture) {
      case final _PanGesture pan when pan.pointer == event.pointer:
        pan.velocity.addPosition(event.timeStamp, event.localPosition);
        final displacement = event.localPosition - pan.start;
        if (!pan.started && displacement.distance <= pan.slop) return;
        if (!pan.started) viewport.startPan(pan.start);
        viewport.updatePan(event.localPosition, pan.started ? event.localDelta : displacement);
        pan.started = true;
      case final _DrawingGesture drawing when drawing.pointer == event.pointer:
        if (session.tool == CanvasTool.pen) pen.onPointerUpdate(event);
        if (session.tool == CanvasTool.arrow) arrow.onPointerMove(event, viewport.screenToCanvas(event.localPosition));
        if (session.tool == CanvasTool.shape) shape.onPointerMove(event, viewport.screenToCanvas(event.localPosition));
        if (session.tool == CanvasTool.frame) frame.onPointerMove(event, viewport.screenToCanvas(event.localPosition));
      case final _EraserGesture eraser when eraser.pointer == event.pointer:
        _erase(event.position);
      case final _ArrowDragGesture arrow when arrow.pointer == event.pointer:
        final displacement = event.position - arrow.start;
        if (!arrow.moving && displacement.distance <= arrow.slop) return;
        _move(arrow, arrow.moving ? event.delta : displacement);
        arrow.moving = true;
      case final _MarqueeGesture marquee when marquee.pointer == event.pointer:
        _updateMarquee(marquee, event.localPosition);
      default:
        if (session.tool == CanvasTool.pen) pen.onPointerUpdate(event);
    }
  }

  void pointerUp(PointerUpEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    final allowed = canHandle(event);
    _releasePointer(event.pointer);
    if (!allowed) return;
    if (_completeQuickText(event)) return;
    final gesture = _gesture;
    if (gesture?.pointer != event.pointer) return;
    switch (gesture) {
      case _ObjectGesture():
        // Tap and drag recognizers apply their final edits after raw release.
        // Their lifetime-bound targets finish the operation after those edits.
        return;
      case final _PanGesture pan:
        _gesture = null;
        if (pan.started) {
          pan.velocity.addPosition(event.timeStamp, event.localPosition);
          viewport.endPan(pan.velocity.getVelocity());
        } else if ((event.localPosition - pan.start).distance <= pan.slop) {
          onOpenMenu(pan.menuTarget, event.position);
        }
      case _DrawingGesture():
        _gesture = null;
        if (session.tool == CanvasTool.pen) pen.onPointerUp(event);
        if (session.tool == CanvasTool.arrow) arrow.onPointerUp(event, viewport.screenToCanvas(event.localPosition));
        if (session.tool == CanvasTool.shape) shape.onPointerUp(event, viewport.screenToCanvas(event.localPosition));
        if (session.tool == CanvasTool.frame) frame.onPointerUp(event, viewport.screenToCanvas(event.localPosition));
      case final _ArrowDragGesture arrow:
        _finishMove(commit: true);
        if (!arrow.moving) {
          session.setSelection(const []);
          _activate(arrow.id);
        }
        session.finishOperation();
      case final _MarqueeGesture marquee:
        _updateMarquee(marquee, event.localPosition);
        _gesture = null;
      case _EraserGesture():
        _gesture = null;
        session.finishOperation();
      case null:
        break;
    }
    notifyListeners();
  }

  void pointerCancel(PointerCancelEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    cancelQuickText();
    _releasePointer(event.pointer);
    if (_gesture?.pointer == event.pointer) {
      _generation++;
      _cancelGesture();
    }
  }

  void hover(PointerHoverEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    pointerPosition.value = event.localPosition;
    if (session.tool == CanvasTool.pen && !spaceHeld && !blocked) pen.onPointerHover(event);
  }

  void exit(PointerExitEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    pointerPosition.value = null;
    if (session.tool == CanvasTool.pen && !blocked) pen.onPointerExit(event);
  }

  void _updateMarquee(_MarqueeGesture gesture, Offset end) {
    if (gesture.end == null && (end - gesture.start).distance <= gesture.slop) return;
    if (gesture.end == null) onEndEditing();
    gesture.end = end;
    final overlaps = viewport.overlapping(Rect.fromPoints(gesture.start, end)).toSet();
    session.setSelection(
      gesture.toggle
          ? {...gesture.selection.difference(overlaps), ...overlaps.difference(gesture.selection)}
          : overlaps,
    );
    notifyListeners();
  }

  void _erase(Offset globalPosition) =>
      _removeElements(viewport.hitTest(globalPosition).where((id) => !session.isLocked(id)));

  void _resolveQuickTextTarget(CanvasInputTarget target, PointerDownEvent event, {required bool control}) {
    if (control) {
      cancelQuickText();
      if (session.editing == (id: target.id, field: EditorField.frameName)) session.editField(null);
      if (session.editing == (id: target.id, field: EditorField.shapeText)) onEndShapeEditing();
      return;
    }
    final tap = _quickTextTap;
    if (tap == null || tap.down.pointer != event.pointer) return;
    if (!target.attached ||
        (session.element(target.id) is! ShapeElementData && headerHit?.call(target.id, event.position) != true) ||
        event.kind != PointerDeviceKind.mouse) {
      cancelQuickText();
      return;
    }
    tap.resolveLabel(target);
  }

  void _activate(String id, {bool edit = false}) {
    if (blocked || session.element(id) == null) return;
    if (session.editing != null && session.editing?.id != id) session.editField(null);
    _promotingForActivation = true;
    try {
      session.promoteAuto([id]);
    } finally {
      _promotingForActivation = false;
    }
    session.setActive(id);
    onFocusElement(id, edit: edit);
  }

  void _beginTransform(_TransformGesture gesture) {
    if (gesture.transforming) return;
    session.finishOperation();
    gesture.transforming = true;
  }

  bool duplicate() {
    final targets = session.selectionOrActive;
    if (targets.isEmpty) return false;
    endInteraction();
    final copies = cloneElements(captureElements(session, targets, resolveArrow));
    final offset = const Offset(24, 24) / viewport.scale;
    session
      ..insert([for (final value in copies.elements) moveElement(value, offset)])
      ..setSelection(copies.ids.values);
    return true;
  }

  void _move(_TransformGesture gesture, Offset screenDelta) {
    if (blocked || session.tool != CanvasTool.select || modifierPressed.value || screenDelta == Offset.zero) return;
    if (session.element(gesture.id) == null) return;
    if (gesture.duplicate && !gesture.transforming) {
      if (session.isLocked(gesture.id)) return;
      final targets = gesture.selection.contains(gesture.id) ? gesture.selection : {gesture.id};
      final movable = targets.where((id) => !session.isLocked(id));
      // A Move handle must stay mounted until its recognizer releases the press.
      onEndEditing(keepActive: gesture is _ObjectGesture && gesture.control);
      final copies = cloneElements(captureElements(session, movable, resolveArrow));
      final copyId = copies.ids[gesture.pressedId];
      if (copyId == null) return;
      session.insert(copies.elements, finish: false);
      gesture
        ..copyId = copyId
        ..selection = copies.ids.values.toSet()
        ..transforming = true;
    }
    final id = gesture.id;
    var selected = session.isSelected(id);
    if (gesture.selection.contains(id)) {
      session.setSelection(gesture.selection.where((id) => session.element(id) != null));
      selected = true;
    }
    if (!selected) session.setSelection(const []);
    final ids = selected ? session.selectedIds : {id};
    _beginTransform(gesture);
    for (final member in session.dropMembers(ids)) {
      gesture.pendingDrop[member.id] = session.elementLifetime(member.id);
    }
    session.move(ids, screenDelta / viewport.scale, promote: !gesture.duplicate);
  }

  void undo() {
    endInteraction(commitMediaDraft: false);
    session.undo();
  }

  void redo() {
    endInteraction(commitMediaDraft: false);
    session.redo();
  }

  @override
  void dispose() {
    cancelQuickText();
    _disposed = true;
    _generation++;
    session.operationFinished.removeListener(_operationFinished);
    session.removeListener(_sessionChanged);
    arrow.removeListener(notifyListeners);
    shape.removeListener(notifyListeners);
    pen.dispose();
    arrow.dispose();
    frame.dispose();
    shape.dispose();
    modifierPressed.dispose();
    pointerPosition.dispose();
    super.dispose();
  }
}

// ---------- Element and control bindings ----------

/// Identifies a live element for input. A recognizer's bound target also
/// captures the specific press, so it cannot mutate a later interaction.
class CanvasInputTarget {
  CanvasInputTarget._(this.input, this.id, {bool stable = false})
    : _lifetime = input.session.elementLifetime(id),
      _contextGeneration = stable ? null : input._generation;
  final CanvasInput input;
  final String id;
  final Object? _lifetime;
  _Gesture? _sequence;
  final int? _contextGeneration;
  bool get attached =>
      _lifetime != null &&
      !input._disposed &&
      (_contextGeneration == null || _contextGeneration == input._generation) &&
      identical(_lifetime, input.session.elementLifetime(id));
  bool get current => attached && !input.blocked && _sequence != null && identical(_sequence, input._gesture);

  CanvasInputTarget? bindPress(int pointer) => attached ? input.bindObjectPress(id, pointer) : null;
  Object? get pressIdentity => current ? _sequence : null;

  void activateWithoutPress({bool edit = false, VoidCallback? afterActivate}) {
    if (attached) input.target(id).activate(edit: edit, afterActivate: afterActivate);
  }

  void interactWithoutPress() {
    if (attached) input.target(id).interact();
  }

  void pointerDown(PointerDownEvent event, {bool control = false}) {
    if (!attached || !_supportsCanvasEditing(event.kind)) return;
    input
      .._observeDown(event)
      .._resolveQuickTextTarget(this, event, control: control);
    if (!input.canHandle(event) || !attached) return;
    if (input._gesture case _ObjectGesture(:final pointer, id: final target)
        when pointer == event.pointer && target == id) {
      _sequence = input._gesture;
      return;
    }
    if (event.buttons == kSecondaryButton && input.session.tool == CanvasTool.select) {
      input.viewport.stopAnimation();
      input._gesture = _PanGesture(
        event,
        input.viewport.globalToScreen(event.position),
        4,
        menuTarget: id,
      );
      _sequence = input._gesture;
      return;
    }
    if (event.buttons != kPrimaryButton || input.session.tool != CanvasTool.select) return;
    final session = input.session;
    final value = session.element(id);
    if (value == null) return;
    final selection = session.selectedIds;
    input._gesture = _ObjectGesture(
      event.pointer,
      id,
      selection,
      duplicate: input.altPressed,
      modified: input.modifierPressed.value,
      control: control,
      slop: input.panSlop(event.kind),
      spaceHeld: input.spaceHeld,
    );
    _sequence = input._gesture;
    if (control) {
      if (!input.modifierPressed.value) session.setSelection(const []);
      return;
    }
    if (input.modifierPressed.value) {
      session
        ..finishOperation()
        ..setSelection(selection.contains(id) ? selection.difference({id}) : {...selection, id})
        ..promoteAuto([id])
        ..finishOperation();
      return;
    }
    if (session.activeId != id && session.editing?.id != id) {
      session.setActive(null);
      input.onEndEditing();
    }
    if (session.editing?.field == EditorField.frameName && input.headerHit?.call(id, event.position) != true) {
      session.editField(null);
    }
    if (session.editing?.field == EditorField.markdown && (value is! TextElementData || session.editing?.id != id)) {
      session.editField(null);
    }
    if (session.editing?.field == EditorField.shapeText && (value is! ShapeElementData || session.editing?.id != id)) {
      session.editField(null);
    }
    session.setSelection(const []);
    if (value is ArrowElementData) {
      input._gesture = _ArrowDragGesture(
        event.pointer,
        id,
        event.position,
        input.panSlop(event.kind),
        selection,
        duplicate: input.altPressed,
      );
      _sequence = input._gesture;
    }
  }

  void activate({bool edit = false, VoidCallback? afterActivate, bool fromPointer = false}) {
    if (!attached || input.blocked || input.modifierPressed.value) return;
    final sequence = _sequence;
    if (sequence is _ObjectGesture &&
        (sequence.modified || sequence.spaceHeld || sequence.control || sequence.copyId != null)) {
      return;
    }
    if (afterActivate != null) {
      if (input.session.tool != CanvasTool.select || input.spaceHeld || sequence != null && !current) {
        return;
      }
      if (fromPointer && (sequence is! _ObjectGesture || sequence.id != id || sequence.transforming || !current)) {
        return;
      }
    }
    final generation = input._generation;
    input._activate(id, edit: edit);
    _finishClick();
    if (afterActivate != null &&
        attached &&
        !input.blocked &&
        !input.modifierPressed.value &&
        input.session.tool == CanvasTool.select &&
        !input.spaceHeld &&
        generation == input._generation &&
        input.session.activeId == id) {
      afterActivate();
    }
  }

  void move(Offset delta) {
    if (_sequence case final _ObjectGesture gesture when current && !gesture.modified) {
      // Move handles use an immediate drag recognizer, unlike object bodies.
      if (gesture.control && gesture.duplicate && !gesture.transforming) {
        gesture.pendingMove += delta;
        if (gesture.pendingMove.distance > gesture.slop) input._move(gesture, gesture.pendingMove);
      } else {
        input._move(gesture, delta);
      }
    }
  }

  void transform(VoidCallback edit) {
    final gesture = _sequence;
    if (!current ||
        gesture is! _ObjectGesture ||
        gesture.modified ||
        gesture.id != id ||
        input.modifierPressed.value ||
        input.session.isLocked(id)) {
      return;
    }
    input._beginTransform(gesture);
    edit();
  }

  void cancel() => _finish(commit: false);

  void finish() => _finish(commit: true);

  void _finish({required bool commit}) {
    if (!current) return;
    input
      .._finishMove(commit: commit)
      ..finishOperation();
    _sequence = null;
  }

  void interact() {
    if (!attached || input.blocked) return;
    input.session.promoteAuto([id]);
    _finishClick();
  }

  void _finishClick() {
    // Focused content editors retain their logical typing operation. A callback
    // from another pointer sequence cannot finish the current gesture's edits.
    if (input._gesture case _ObjectGesture(transforming: false) when current && input.session.editing == null) {
      finish();
    }
  }
}
