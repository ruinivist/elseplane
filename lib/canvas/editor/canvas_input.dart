// Arbitrates canvas pointer sequences and groups accepted editor operations.
// Used by CanvasView and element controls through lifetime-bound input targets.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_input_viewport.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_cloning.dart';
import 'package:elseplane/canvas/editor/gestures/arrow_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/eraser_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/frame_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/pan_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/shape_gesture.dart';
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

// ---------- Double clicks ----------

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

/// Decides which gesture owns the pointer, and cancels it when something interrupts.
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
    required this.onFrame,
    this.headerHit,
    this.onDrop,
    this.snapArrow,
    this.resolveArrowAnchor,
    void Function(Iterable<String>)? removeElements,
  }) : _removeElements = removeElements ?? session.remove {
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
  final ValueChanged<Rect> onFrame;
  final ArrowSnap? Function(Offset)? snapArrow;
  final Offset? Function(ArrowAttachment)? resolveArrowAnchor;
  final void Function(Iterable<String>) _removeElements;
  final bool Function(String, Offset)? headerHit;
  final ValueChanged<Set<String>>? onDrop;
  Set<String> get moving => switch (_gesture) {
    WidgetGesture(:final pendingDrop) => {
      for (final e in pendingDrop.entries)
        if (identical(session.elementLifetime(e.key), e.value) && !session.isLocked(e.key)) e.key,
    },
    _ => const {},
  };

  void _finishMove(WidgetGesture gesture, {required bool commit}) {
    final ids = moving;
    _gesture = null;
    gesture.release();
    if (commit && ids.isNotEmpty) onDrop?.call(ids);
    if (ids.isNotEmpty) notifyListeners();
  }

  final ValueNotifier<bool> modifierPressed = ValueNotifier(false);
  final pointerPosition = ValueNotifier<Offset?>(null);
  final _pointers = <int, PointerDeviceKind>{};
  final _blockedPointers = <int>{};
  ActiveGesture? _gesture;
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

  /// Whatever owns the pointer now. Listeners hear when it starts and ends.
  /// Follow the samples in between by listening to the gesture itself.
  ActiveGesture? get gesture => _gesture;
  Set<String> get selectionBeforePointer => switch (_gesture) {
    WidgetGesture(:final selection) => selection,
    _ => session.selectedIds,
  };
  bool hasPointer(int pointer) => _pointers.containsKey(pointer);

  CanvasInputTarget target(String id) => CanvasInputTarget._(this, id);

  CanvasInputTarget elementEntry(String id) => CanvasInputTarget._(this, id, stable: true);

  /// Captures the accepted object press for a recognizer tracking [pointer].
  /// A binding remains tied to that press even after a replacement gesture.
  CanvasInputTarget? bindObjectPress(String id, int pointer) {
    final gesture = _gesture;
    if (gesture is! WidgetGesture || gesture.pointer != pointer || gesture.pressedId != id) return null;
    final binding = target(id).._sequence = gesture;
    return binding.current ? binding : null;
  }

  void _sessionChanged() {
    final document = session.document;
    if (!identical(document, _observedDocument)) {
      if (!_promotingForActivation || !_sameElements(_observedDocument, document)) cancelQuickText();
      _observedDocument = document;
      final gesture = _gesture;
      if (gesture is WidgetGesture &&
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
    if (_gesture case final WidgetGesture gesture when gesture.transforming) {
      _gesture = null;
      gesture.release();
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

  void _begin(ActiveGesture gesture) {
    _gesture = gesture;
    notifyListeners();
  }

  /// Every ending that commits a [CanvasGesture] comes through here, once.
  void _end(CanvasGesture gesture, PointerEvent event) {
    // Committing can change the tool, which interrupts input and must not find a gesture to cancel.
    _gesture = null;
    gesture.end(_sample(event));
    notifyListeners();
  }

  void _cancelGesture() {
    final gesture = _gesture;
    _gesture = null;
    gesture?.cancel();
    notifyListeners();
  }

  PointerSample _sample(PointerEvent event) => PointerSample(event, viewport.screenToCanvas(event.localPosition));

  void _releasePointer(int pointer) {
    _pointers.remove(pointer);
    // The last blocked release makes the canvas available again.
    if (_blockedPointers.remove(pointer) && _blockedPointers.isEmpty) notifyListeners();
  }

  bool canHandle(PointerEvent event) {
    if (_disposed || !_supportsCanvasEditing(event.kind)) return false;
    if (blocked) return false;
    // Another press has to wait while the pointer of the active gesture is still held.
    final gesture = _gesture;
    return event is! PointerDownEvent ||
        gesture == null ||
        gesture.pointer == event.pointer ||
        !hasPointer(gesture.pointer);
  }

  void _observeDown(PointerDownEvent event) {
    if (_disposed || !_supportsCanvasEditing(event.kind)) return;
    if (_pointers.containsKey(event.pointer)) return;
    // A widget may never report the end of its press, such as after a Ctrl-click,
    // and a release while the canvas is blocked ends nothing.
    if (_gesture case final leftover? when !hasPointer(leftover.pointer)) _cancelGesture();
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
    // An element below the pointer sees the press first and may already own it.
    final seen = hasPointer(event.pointer);
    _observeDown(event);
    pointerPosition.value = event.localPosition;
    if (seen || !canHandle(event)) return;
    // The grid pans while Space is held, so no tool may see the press.
    if (spaceHeld) return;
    if (event.kind == PointerDeviceKind.mouse && _startsPan(event)) {
      _beginPan(event, event.localPosition);
      return;
    }
    if (_startTool(_sample(event)) case final gesture?) _begin(gesture);
  }

  /// In Select a secondary click opens a menu, so the canvas pans here instead of the grid.
  bool _startsPan(PointerDownEvent event) => event.buttons == kSecondaryButton && session.tool == CanvasTool.select;

  void _beginPan(PointerDownEvent event, Offset screenPosition, {String? menuTarget}) {
    viewport.stopAnimation();
    _begin(
      PanGesture(
        event,
        screenPosition,
        viewport: viewport,
        onClick: (position) => onOpenMenu(menuTarget, position),
      ),
    );
  }

  /// The only place that decides what a tool does with a press.
  CanvasGesture? _startTool(PointerSample down) {
    final event = down.event;
    final primary = event.buttons == kPrimaryButton;
    // Pen and Eraser also work with the side button of a stylus.
    final stylus = event.kind != PointerDeviceKind.mouse;
    return switch (session.tool) {
      CanvasTool.select => primary ? _startSelecting(down) : null,
      CanvasTool.text || CanvasTool.code || CanvasTool.media => primary ? _place(down) : null,
      CanvasTool.frame => primary ? FrameGesture(down, onFrame: onFrame) : null,
      CanvasTool.shape => primary ? ShapeGesture(down, defaults: session.defaults, onShape: onShape) : null,
      CanvasTool.arrow =>
        primary
            ? ArrowGesture(
                down,
                defaults: session.defaults,
                screenToCanvas: viewport.screenToCanvas,
                onArrow: onArrow,
                snapArrow: snapArrow,
                resolveAnchor: resolveArrowAnchor,
              )
            : null,
      CanvasTool.pen =>
        stylus || event.buttons & kPrimaryButton != 0
            ? PenGesture(down, defaults: session.defaults, onStroke: onStroke)
            : null,
      // The press itself already erases what is below it.
      CanvasTool.eraser =>
        stylus || primary
            ? (EraserGesture(event.pointer, session: session, viewport: viewport, removeElements: _removeElements)
                ..move(down))
            : null,
    };
  }

  // Placing is a single click. If it ever needs more than that, give it a gesture class.
  CanvasGesture? _place(PointerSample down) {
    onPlace(down.canvas);
    return null;
  }

  CanvasGesture? _startSelecting(PointerSample down) {
    onEndEditing();
    final previous = session.selectedIds;
    final toggle = modifierPressed.value;
    if (!toggle) session.setSelection(const []);
    if (down.event.kind != PointerDeviceKind.mouse) return null;
    return MarqueeGesture(
      down,
      session: session,
      viewport: viewport,
      slop: panSlop(down.event.kind),
      previous: previous,
      toggle: toggle,
      onStart: onEndEditing,
    );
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
    if (_gesture case final CanvasGesture gesture when gesture.pointer == event.pointer) {
      // Releasing one of several held mouse buttons arrives as a move, not as a release.
      if (event.kind == PointerDeviceKind.mouse && event.buttons & gesture.button == 0) {
        _end(gesture, event);
      } else {
        gesture.move(_sample(event));
      }
    }
  }

  void pointerUp(PointerUpEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    final allowed = canHandle(event);
    _releasePointer(event.pointer);
    if (!allowed) return;
    if (_completeQuickText(event)) return;
    // A WidgetGesture stays until its recognizer reports the end, which is usually after this.
    if (_gesture case final CanvasGesture gesture when gesture.pointer == event.pointer) _end(gesture, event);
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
  }

  void exit(PointerExitEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    pointerPosition.value = null;
    if (blocked) return;
    // The one gesture that ends by leaving the canvas: a stroke must not continue over the toolbar.
    if (_gesture case final PenGesture stroke when stroke.pointer == event.pointer) _end(stroke, event);
  }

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

  void _beginTransform(WidgetGesture gesture) {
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

  void _move(WidgetGesture gesture, Offset screenDelta) {
    if (blocked || session.tool != CanvasTool.select || modifierPressed.value || screenDelta == Offset.zero) return;
    if (session.element(gesture.id) == null) return;
    if (gesture.duplicate && !gesture.transforming) {
      if (session.isLocked(gesture.id)) return;
      final targets = gesture.selection.contains(gesture.id) ? gesture.selection : {gesture.id};
      final movable = targets.where((id) => !session.isLocked(id));
      // A Move handle must stay mounted until its recognizer releases the press.
      onEndEditing(keepActive: gesture.control);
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
  ActiveGesture? _sequence;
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
    if (input._gesture case WidgetGesture(:final pointer, id: final target)
        when pointer == event.pointer && target == id) {
      _sequence = input._gesture;
      return;
    }
    if (input._startsPan(event)) {
      input._beginPan(event, input.viewport.globalToScreen(event.position), menuTarget: id);
      _sequence = input._gesture;
      return;
    }
    if (event.buttons != kPrimaryButton || input.session.tool != CanvasTool.select) return;
    final session = input.session;
    final value = session.element(id);
    if (value == null) return;
    final selection = session.selectedIds;
    input._begin(
      _sequence = WidgetGesture(
        event.pointer,
        id,
        session: session,
        selection: selection,
        duplicate: input.altPressed,
        modified: input.modifierPressed.value,
        control: control,
        slop: input.panSlop(event.kind),
        spaceHeld: input.spaceHeld,
      ),
    );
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
  }

  void activate({bool edit = false, VoidCallback? afterActivate, bool fromPointer = false}) {
    if (!attached || input.blocked || input.modifierPressed.value) return;
    final sequence = _sequence;
    if (sequence is WidgetGesture &&
        (sequence.modified || sequence.spaceHeld || sequence.control || sequence.copyId != null)) {
      return;
    }
    if (afterActivate != null) {
      if (input.session.tool != CanvasTool.select || input.spaceHeld || sequence != null && !current) {
        return;
      }
      if (fromPointer && (sequence is! WidgetGesture || sequence.id != id || sequence.transforming || !current)) {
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
    if (_sequence case final WidgetGesture gesture when current && !gesture.modified) {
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
        gesture is! WidgetGesture ||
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
    final gesture = _sequence;
    if (!current || gesture is! WidgetGesture) return;
    input
      .._finishMove(gesture, commit: commit)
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
    if (input._gesture case WidgetGesture(transforming: false) when current && input.session.editing == null) {
      finish();
    }
  }
}
