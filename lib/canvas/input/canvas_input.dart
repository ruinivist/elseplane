// Arbitrates canvas pointer sequences and groups accepted editor operations.
// Used by CanvasView and element controls through lifetime-bound input targets.

import 'dart:async';
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input_viewport.dart';
import 'package:elseplane/canvas/input/gestures/arrow_end_drag.dart';
import 'package:elseplane/canvas/input/gestures/arrow_gesture.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/input/gestures/double_click.dart';
import 'package:elseplane/canvas/input/gestures/eraser_gesture.dart';
import 'package:elseplane/canvas/input/gestures/frame_gesture.dart';
import 'package:elseplane/canvas/input/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/input/gestures/pan_gesture.dart';
import 'package:elseplane/canvas/input/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/input/gestures/shape_gesture.dart';
import 'package:elseplane/canvas/input/gestures/toggle_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/session/element_cloning.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;

bool _supportsCanvasEditing(PointerDeviceKind kind) => switch (kind) {
  PointerDeviceKind.mouse || PointerDeviceKind.stylus || PointerDeviceKind.invertedStylus => true,
  _ => false,
};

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
    required this.onPlace,
    required this.onAddText,
    required this.isOpenFieldAt,
    required this.onStroke,
    required this.onArrow,
    required this.onShape,
    required this.onFrame,
    required this.onMarquee,
    required this.onArrowEnd,
  }) {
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
  final ValueChanged<Offset> onPlace;
  final ValueChanged<Offset> onAddText;
  final bool Function(Offset globalPosition) isOpenFieldAt;
  final ValueChanged<PenElementData> onStroke;
  final ValueChanged<ArrowElementData> onArrow;
  final ValueChanged<ShapeElementData> onShape;
  final ValueChanged<Rect> onFrame;

  /// Runs when a marquee changes which elements it would select.
  final VoidCallback onMarquee;

  /// Runs when a dragged arrow end moves, before the document has it.
  final VoidCallback onArrowEnd;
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
    if (commit) session.drop(ids);
    if (commit && gesture.copies.isNotEmpty) {
      session.setSelection(topLevelIds(gesture.copies.values.map(session.element).nonNulls));
    }
    notifyListeners();
  }

  final ValueNotifier<bool> modifierPressed = ValueNotifier(false);
  final pointerPosition = ValueNotifier<Offset?>(null);
  final _pointers = <int, PointerDeviceKind>{};
  final _blockedPointers = <int>{};
  ActiveGesture? _gesture;
  late CanvasInteraction _beforeGesture;
  final _doubleClick = DoubleClick();
  final _emptyCanvas = Object();
  bool _spaceHeld = false;
  int _generation = 0;
  late int _restoration;
  late CanvasTool _tool;
  late CanvasDocument _observedDocument;
  bool _disposed = false;
  bool _promotingForActivation = false;

  void _modifierChanged() {
    if (modifierPressed.value) cancelDoubleClick();
  }

  bool get blocked => !enabled() || _blockedPointers.isNotEmpty;
  bool get altPressed => HardwareKeyboard.instance.isAltPressed;

  /// Whether Space is held for the canvas, whichever tool is chosen meanwhile.
  bool get spaceHeld => _spaceHeld;
  set spaceHeld(bool value) {
    if (_spaceHeld == value) return;
    _spaceHeld = value;
    notifyListeners();
  }

  /// Space hands dragging to the canvas in every tool except Select.
  bool get spacePans => _spaceHeld && session.tool != CanvasTool.select;

  /// Whatever owns the pointer now. Listeners hear when it starts and ends.
  /// Follow the samples in between by listening to the gesture itself.
  ActiveGesture? get gesture => _gesture;

  /// Whether a press that has a gesture is still held.
  bool get pressing => switch (_gesture) {
    ActiveGesture(:final pointer) => hasPointer(pointer),
    null => false,
  };

  /// Whether a command may run now: the canvas is live, and no press is held or still ending.
  bool get canRunCommand => !blocked && !pressing;

  /// Closes the context menu, then runs [command] if one may run now.
  void runCommand(VoidCallback command) {
    onCloseMenu();
    if (canRunCommand) command();
  }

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
      if (!_promotingForActivation || !_sameElements(_observedDocument, document)) cancelDoubleClick();
      _observedDocument = document;
      final gesture = _gesture;
      if (gesture is WidgetGesture &&
          (session.element(gesture.pressedId) == null || session.element(gesture.id) == null)) {
        interrupt();
      }
      // The view hears about this edit itself, once input is done.
      if (_gesture case WidgetGesture(:final arrowEnd?)) arrowEnd.update();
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

  /// The view panned or zoomed.
  void viewportChanged() {
    cancelDoubleClick();
    if (_gesture case final WidgetGesture gesture when gesture.arrowEnd != null) {
      gesture.arrowEnd!.update();
      gesture.arrowEndMoved();
    }
  }

  void chooseTool(CanvasTool tool) {
    if (!enabled()) return;
    endInteraction();
    session.chooseTool(tool);
  }

  void toggleTool(CanvasTool tool) => chooseTool(session.tool == tool ? CanvasTool.select : tool);

  // A session edit (including a delayed paste) can close a drag before release.
  // Known and accepted: a slow paste landing mid-drag ends the drag. It is rare, so don't
  // add waiting or cancellation for it. See "slow paste ends a drag" in docs/backlog.md.
  void _operationFinished() {
    if (_gesture case WidgetGesture(transforming: true) || OptionsGesture(changed: true)) {
      _gesture = null;
      _blockedPointers.addAll(_pointers.keys);
      notifyListeners();
    }
  }

  void interrupt() {
    if (_disposed) return;
    _generation++;
    cancelDoubleClick();
    _blockedPointers.addAll(_pointers.keys);
    _dropGesture();
  }

  /// Drops the gesture with everything it changed, and ignores its pointer until the release.
  void cancelGesture() {
    final canceled = _gesture;
    // Without a gesture, interrupting leaves the operation open for the session to drop.
    _gesture = null;
    interrupt();
    if (canceled is OptionsGesture) {
      // Without a change, the open operation is typing from before the press.
      if (canceled.changed) session.cancelOperation(session.interaction);
      session.setDrawingDefaults(canceled.defaults);
      // Ends the widget's own drag, so a color field drops the color it was dragged to.
      GestureBinding.instance.cancelPointer(canceled.pointer);
    } else if (session.editing == null) {
      // A drag ends typing before it edits, so while a field is open there is only text, which stays.
      session.cancelOperation(switch (_beforeGesture) {
        Typing(:final field) => Selection([field.id]),
        final selection => selection,
      });
    }
  }

  void endInteraction() {
    onCloseMenu();
    interrupt();
    session
      ..finishOperation()
      ..endTyping();
  }

  void _begin(ActiveGesture gesture) {
    _beforeGesture = session.interaction;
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

  /// Drops the gesture and its preview. What it already changed stays and becomes one undo step.
  void _dropGesture() {
    final dropped = _gesture;
    _gesture = null;
    final finish = switch (dropped) {
      null => false,
      OptionsGesture(:final changed) => changed,
      // While a field is still open, the gesture changed nothing and the typing goes on.
      _ => session.editing == null,
    };
    if (finish) session.finishOperation();
    notifyListeners();
  }

  PointerSample _sample(PointerEvent event) => PointerSample(event, viewport.screenToCanvas(event.localPosition));

  void _releasePointer(int pointer) {
    _pointers.remove(pointer);
    // Buttons hear of this release after the canvas, and one whose press was interrupted must not act on it.
    if (_blockedPointers.contains(pointer)) scheduleMicrotask(_unblock);
  }

  /// Makes the canvas available again once no blocked pointer is held.
  void _unblock() {
    if (_disposed || _blockedPointers.isEmpty) return;
    _blockedPointers.removeWhere((pointer) => !hasPointer(pointer));
    if (_blockedPointers.isEmpty) notifyListeners();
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
    // Flutter can deliver a release and the next press together.
    _unblock();
    // A widget may never report the end of its press, and a release while the canvas is blocked ends nothing.
    if (_gesture case final leftover? when !hasPointer(leftover.pointer)) _dropGesture();
    // Canceling this press must not drop an edit that landed before it, such as a slow link paste.
    if (_gesture == null && session.editing == null) session.finishOperation();
    _pointers[event.pointer] = event.kind;
    if (blocked) _blockedPointers.add(event.pointer);
  }

  /// The only place that decides when a double-click may happen at all.
  void _pressForDoubleClick(PointerDownEvent event, {required Object? target, VoidCallback? action}) {
    final allowed =
        canHandle(event) &&
        event.kind == PointerDeviceKind.mouse &&
        event.buttons == kPrimaryButton &&
        session.tool == CanvasTool.select &&
        !modifierPressed.value &&
        !altPressed &&
        // Native word selection keeps working inside the open field.
        !isOpenFieldAt(event.position);
    _doubleClick.press(event, target: target, action: allowed ? action : null);
  }

  void cancelDoubleClick() => _doubleClick.cancel();

  void _addText(PointerDownEvent press) {
    final position = viewport.screenToCanvas(viewport.globalToScreen(press.position));
    endInteraction();
    onAddText(position);
  }

  void pointerDown(PointerDownEvent event) {
    if (!_supportsCanvasEditing(event.kind)) return;
    // An element below the pointer sees the press first and may already own it.
    final seen = hasPointer(event.pointer);
    _observeDown(event);
    _pressForDoubleClick(event, target: _emptyCanvas, action: () => _addText(event));
    pointerPosition.value = event.localPosition;
    if (seen || !canHandle(event)) return;
    if (_startsPan(event)) {
      _beginPan(event, event.localPosition);
      return;
    }
    if (_startTool(_sample(event)) case final gesture?) _begin(gesture);
  }

  /// Decided on press, before any tool or element can use it. The grid pans only with the middle button.
  bool _startsPan(PointerDownEvent event) =>
      event.kind == PointerDeviceKind.mouse && event.buttons == kSecondaryButton ||
      spacePans && event.buttons & kPrimaryButton != 0;

  void _beginPan(PointerDownEvent event, Offset screenPosition, {String? menuTarget}) {
    viewport.stopAnimation();
    final opensMenu = event.buttons == kSecondaryButton && session.tool == CanvasTool.select;
    _begin(
      PanGesture(
        event,
        screenPosition,
        viewport: viewport,
        onClick: opensMenu ? (position) => onOpenMenu(menuTarget, position) : null,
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
      CanvasTool.select =>
        primary
            ? (MarqueeGesture(
                down,
                session: session,
                viewport: viewport,
                slop: panSlop(event.kind),
                toggle: modifierPressed.value,
              )..addListener(onMarquee))
            : null,
      CanvasTool.text || CanvasTool.code || CanvasTool.media => primary ? _place(down) : null,
      CanvasTool.frame => primary ? FrameGesture(down, onFrame: onFrame) : null,
      CanvasTool.shape => primary ? ShapeGesture(down, defaults: session.defaults, onShape: onShape) : null,
      CanvasTool.arrow => primary ? ArrowGesture(down, session: session, viewport: viewport, onArrow: onArrow) : null,
      CanvasTool.pen =>
        stylus || event.buttons & kPrimaryButton != 0
            ? PenGesture(down, defaults: session.defaults, onStroke: onStroke)
            : null,
      // The press itself already erases what is below it.
      CanvasTool.eraser =>
        stylus || primary ? (EraserGesture(event.pointer, session: session, viewport: viewport)..move(down)) : null,
    };
  }

  // Placing is a single click. If it ever needs more than that, give it a gesture class.
  CanvasGesture? _place(PointerSample down) {
    onPlace(down.canvas);
    return null;
  }

  void pointerMove(PointerMoveEvent event) {
    if (!canHandle(event)) return;
    pointerPosition.value = event.localPosition;
    _doubleClick.move(event);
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
    // An element that did not report the press may still lie below it.
    if (_doubleClick.pressOn(_emptyCanvas) case final press? when viewport.hitTest(press.position).isNotEmpty) {
      cancelDoubleClick();
    }
    if (_doubleClick.release(event)) {
      // The action took the press, so its widget must not also report a click.
      _dropGesture();
      return;
    }
    switch (_gesture) {
      case final CanvasGesture gesture when gesture.pointer == event.pointer:
        _end(gesture, event);
      // A WidgetGesture stays until its recognizer reports the end, which is usually after this.
      // A plain button never reports one, so every control ends typing here.
      case WidgetGesture(control: true, :final pointer) when pointer == event.pointer:
        session.endTyping();
      case OptionsGesture(:final pointer) when pointer == event.pointer:
        _dropGesture();
      default:
    }
  }

  void pointerCancel(PointerCancelEvent event) {
    // Flutter reports a pointer it cancels itself as touch, so the kind says nothing here.
    if (!hasPointer(event.pointer)) return;
    cancelDoubleClick();
    _releasePointer(event.pointer);
    if (_gesture?.pointer == event.pointer) {
      _generation++;
      _dropGesture();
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

  // ---------- Options panel ----------

  /// Reports a press on the options panel. Its release and cancel come through [pointerUp] and [pointerCancel].
  void optionsPointerDown(PointerDownEvent event) {
    cancelDoubleClick();
    _observeDown(event);
    if (canHandle(event)) _begin(OptionsGesture(event.pointer, session.defaults));
  }

  /// Applies an option edit. All edits of one press are one undo step, and any other edit is its own.
  /// The panel is outside the grid, so its sliders keep reporting edits after an interruption.
  void editOption<T extends CanvasElementData>(String id, T Function(T) change) {
    if (_blockedPointers.isNotEmpty) return;
    if (_gesture case final OptionsGesture press) {
      if (session.editOption(id, change, starts: !press.changed, ends: false)) press.changed = true;
    } else {
      session.editOption(id, change);
    }
  }

  // ---------- Element presses ----------

  void _activate(String id, {EditorField? edit}) {
    session.finishOperation();
    _promotingForActivation = true;
    try {
      session.promoteAuto([id]);
    } finally {
      _promotingForActivation = false;
    }
    edit == null ? session.setSelection([id]) : session.editField((id: id, field: edit));
  }

  /// Adds [id] to the selection or removes it. While typing, the object being typed in counts as selected.
  void _toggle(String id) {
    final removing = session.isSelected(id);
    final selected = {...session.selectedIds, ?session.editing?.id};
    session
      ..finishOperation()
      ..setSelection(removing ? selected.difference({id}) : {...selected, id});
    if (!removing) session.promoteAuto([id]);
    session.finishOperation();
  }

  /// Ends typing before [gesture] edits anything, and returns whether it may go on.
  bool _endTyping(WidgetGesture gesture) {
    final pressed = session.element(gesture.pressedId);
    session.endTyping();
    // Leaving a media field applies its link, which can replace the pressed handle with another view.
    if (identical(pressed, session.element(gesture.pressedId))) return true;
    interrupt();
    return false;
  }

  bool _beginTransform(WidgetGesture gesture) {
    if (gesture.transforming) return true;
    if (!_endTyping(gesture)) return false;
    session.finishOperation();
    return gesture.transforming = true;
  }

  void _move(WidgetGesture gesture, Offset screenDelta) {
    if (blocked || session.tool != CanvasTool.select || modifierPressed.value || screenDelta == Offset.zero) return;
    if (session.element(gesture.id) == null) return;
    if (gesture.duplicate) {
      // The originals keep the selection and their handles until the copies are dropped.
      if (!gesture.transforming) {
        if (session.isLocked(gesture.id) || !_endTyping(gesture)) return;
        final targets = session.isSelected(gesture.id) ? session.selectedIds : {gesture.id};
        final movable = targets.where((id) => !session.isLocked(id));
        gesture
          ..copies = session.insertDragCopies(movable, Offset.zero)
          ..transforming = true;
      }
    } else {
      if (!_beginTransform(gesture)) return;
      if (!session.isSelected(gesture.id)) session.setSelection([gesture.id]);
    }
    final ids = gesture.duplicate ? gesture.copies.values.toSet() : session.selectedIds;
    for (final member in session.dropMembers(ids)) {
      gesture.pendingDrop[member.id] = session.elementLifetime(member.id);
    }
    session.move(ids, screenDelta / viewport.scale, promote: !gesture.duplicate);
  }

  void undo() {
    onCloseMenu();
    interrupt();
    session.undo();
  }

  void redo() {
    onCloseMenu();
    interrupt();
    session.redo();
  }

  @override
  void dispose() {
    cancelDoubleClick();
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

  void activateWithoutPress({EditorField? edit, VoidCallback? onReselect}) {
    if (attached) input.target(id).activate(edit: edit, onReselect: onReselect);
  }

  /// Reports a press on this element, inside [field] if it landed on a text field.
  /// [onDoubleClick] runs if the press completes a double-click here.
  /// Nested widgets see a press innermost first, so only the first report of a pointer counts.
  void pointerDown(PointerDownEvent event, {bool control = false, EditorField? field, VoidCallback? onDoubleClick}) {
    if (!attached || !_supportsCanvasEditing(event.kind) || input.hasPointer(event.pointer)) return;
    input
      .._observeDown(event)
      .._pressForDoubleClick(event, target: _lifetime, action: onDoubleClick);
    if (!input.canHandle(event)) return;
    if (input._startsPan(event)) {
      input._beginPan(event, input.viewport.globalToScreen(event.position), menuTarget: id);
      _sequence = input._gesture;
      return;
    }
    final session = input.session;
    if (event.buttons != kPrimaryButton || session.tool != CanvasTool.select) return;
    final slop = input.panSlop(event.kind);
    if (input.modifierPressed.value) {
      input._begin(
        ToggleGesture(
          event,
          slop: slop,
          onToggle: () {
            if (attached) input._toggle(id);
          },
        ),
      );
      return;
    }
    // The open field handles its own clicks and drags.
    if (field != null && session.editing == (id: id, field: field)) return;
    input._begin(
      _sequence = WidgetGesture(
        event.pointer,
        id,
        position: event.position,
        duplicate: input.altPressed,
        control: control,
        slop: slop,
      )..addListener(input.onArrowEnd),
    );
  }

  /// Applies a click on this element, which selects it or opens its [edit] field.
  /// [onReselect] runs if it already was the only selected element.
  void activate({EditorField? edit, VoidCallback? onReselect}) {
    if (!attached || input.blocked || input.modifierPressed.value || input.session.tool != CanvasTool.select) return;
    final press = _sequence;
    if (press != null && (!current || press is! WidgetGesture || press.control || press.transforming)) return;
    final before = input.session.selectedIds;
    input._activate(id, edit: edit);
    _finish(commit: true);
    if (before.singleOrNull == id) onReselect?.call();
  }

  /// Moves the object with the pointer.
  void moveTo(Offset globalPosition) {
    if (_sequence case final WidgetGesture gesture when current) {
      final delta = globalPosition - gesture.position;
      gesture.position = globalPosition;
      move(delta);
    }
  }

  void move(Offset delta) {
    if (_sequence case final WidgetGesture gesture when current) {
      // A copy appears only once the pointer is clearly away from the press. Move handles
      // report the first pixel, and object bodies count travel even if the pointer returns.
      if (gesture.duplicate && !gesture.transforming) {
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
        gesture.id != id ||
        input.modifierPressed.value ||
        input.session.isLocked(id)) {
      return;
    }
    if (input._beginTransform(gesture)) edit();
  }

  /// Moves the bottom right corner with the pointer, also if the canvas zooms during the drag.
  void resize(Offset screenDelta) => transform(() {
    final gesture = _sequence! as WidgetGesture;
    final session = input.session;
    final start = gesture.resizeStart ??= session.layout.body(session.element(id)!);
    session.resize(id, start, gesture.resizeDelta += screenDelta / input.viewport.scale);
  });

  /// Drags a point of an arrow with the pointer. A bend moves at once, an end moves in the document on [finish].
  void dragArrowPoint(int point, Offset globalPosition) => transform(() {
    final gesture = _sequence! as WidgetGesture;
    final CanvasInput(:session, :viewport) = input;
    final arrow = session.element(id)! as ArrowElementData;
    if (point > 0 && point < arrow.pointCount - 1) {
      final delta = (globalPosition - gesture.position) / viewport.scale;
      gesture.position = globalPosition;
      session.setArrowPoint(id, point, arrow.point(point) + delta);
      return;
    }
    gesture.arrowEnd ??= ArrowEndDrag(
      id,
      start: point == 0,
      pointer: viewport.globalToScreen(gesture.position),
      session: session,
      viewport: viewport,
    );
    gesture.arrowEnd!.moveTo(viewport.globalToScreen(globalPosition));
    gesture.arrowEndMoved();
  });

  void cancel() => _finish(commit: false);

  void finish() {
    if (_sequence case WidgetGesture(:final arrowEnd?)) transform(arrowEnd.commit);
    _finish(commit: true);
  }

  void _finish({required bool commit}) {
    final gesture = _sequence;
    if (!current || gesture is! WidgetGesture) return;
    input
      .._finishMove(gesture, commit: commit)
      ..session.finishOperation();
    _sequence = null;
  }

  /// Raises the element for a click inside its open field, without splitting the typing into two undo steps.
  void interact() {
    if (attached && !input.blocked) input.session.promoteAuto([id]);
  }
}
