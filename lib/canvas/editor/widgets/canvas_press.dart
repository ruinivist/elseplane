// Connects Flutter recognizers to the CanvasInput press they recognize.

import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/ui/common/icon_drag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme;

class CanvasPressScope extends InheritedWidget {
  const CanvasPressScope({required this.entry, required super.child, this.onSemanticTap, super.key});

  final CanvasInputTarget entry;
  final VoidCallback? onSemanticTap;

  static CanvasPressScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<CanvasPressScope>();

  static CanvasPressScope? read(BuildContext context) => context.getInheritedWidgetOfExactType<CanvasPressScope>();

  @override
  bool updateShouldNotify(CanvasPressScope oldWidget) =>
      entry != oldWidget.entry || onSemanticTap != oldWidget.onSemanticTap;
}

/// Reports presses inside an element's text [field], which stays open for them, and gives every field the same keys.
///
/// Text fields drop their focus when a surrounding [TapRegionSurface] reports a press outside them.
/// The field gets a surface of its own, so it never hears of those presses and the canvas alone closes it.
class CanvasFieldRegion extends StatelessWidget {
  const CanvasFieldRegion({required this.field, required this.child, this.onPaste, super.key});

  final EditorField field;

  /// Replaces the field's own paste.
  final VoidCallback? onPaste;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final macOS = Theme.of(context).platform == TargetPlatform.macOS;
    const undo = UndoTextIntent(SelectionChangedCause.keyboard);
    const redo = RedoTextIntent(SelectionChangedCause.keyboard);
    return TapRegionSurface(
      child: TextFieldTapRegion(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) => CanvasPressScope.read(context)?.entry.pointerDown(event, field: field),
          // Flutter Web's default bindings defer these keys to the browser.
          child: Shortcuts(
            shortcuts: {
              SingleActivator(LogicalKeyboardKey.keyZ, control: !macOS, meta: macOS): undo,
              SingleActivator(LogicalKeyboardKey.keyZ, control: !macOS, meta: macOS, shift: true): redo,
              const SingleActivator(LogicalKeyboardKey.keyY, control: true): redo,
            },
            child: Actions(
              actions: {
                if (onPaste case final paste?)
                  PasteTextIntent: CallbackAction<PasteTextIntent>(
                    onInvoke: (_) {
                      paste();
                      return null;
                    },
                  ),
              },
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

const Set<PointerDeviceKind> _devices = {
  PointerDeviceKind.mouse,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
};

/// Uses Flutter's tap and pan arbitration, but keeps edits on the accepted press.
class CanvasBodyGesture extends StatelessWidget {
  const CanvasBodyGesture({
    required this.child,
    this.behavior = HitTestBehavior.opaque,
    this.onTap,
    this.excludeSemanticTap = false,
    this.onTapCancel,
    this.onPanStart,
    this.onPress,
    this.onPanUpdate,
    this.onPanEnd,
    this.onPanCancel,
    super.key,
  });

  final Widget child;
  final HitTestBehavior behavior;
  final GestureTapCallback? onTap;
  final bool excludeSemanticTap;
  final GestureTapCancelCallback? onTapCancel;
  final GestureDragStartCallback? onPanStart;
  final ValueChanged<CanvasInputTarget>? onPress;
  final GestureDragUpdateCallback? onPanUpdate;
  final GestureDragEndCallback? onPanEnd;
  final GestureDragCancelCallback? onPanCancel;

  @override
  Widget build(BuildContext context) {
    final scope = CanvasPressScope.of(context);
    if (scope == null) {
      return GestureDetector(
        behavior: behavior,
        dragStartBehavior: DragStartBehavior.down,
        supportedDevices: _devices,
        onTap: onTap,
        onTapCancel: onTapCancel,
        onPanStart: onPanStart,
        onPanUpdate: onPanUpdate,
        onPanEnd: onPanEnd,
        onPanCancel: onPanCancel,
        child: child,
      );
    }
    final detector = RawGestureDetector(
      behavior: behavior,
      excludeFromSemantics: true,
      gestures: {
        if (onTap != null)
          _CanvasTap: GestureRecognizerFactoryWithHandlers<_CanvasTap>(
            _CanvasTap.new,
            (recognizer) => recognizer
              ..bind = scope.entry.bindPress
              ..onTap = onTap
              ..onTapCancel = onTapCancel,
          ),
        if (onPanStart != null || onPanUpdate != null)
          _CanvasPan: GestureRecognizerFactoryWithHandlers<_CanvasPan>(
            _CanvasPan.new,
            (recognizer) => recognizer.configure(
              scope.entry.bindPress,
              onPress,
              onPanStart,
              onPanUpdate,
              onPanEnd,
              onPanCancel,
            ),
          ),
      },
      child: child,
    );
    final semanticTap = onTap == null || excludeSemanticTap ? null : scope.onSemanticTap;
    return semanticTap == null ? detector : Semantics(onTap: semanticTap, child: detector);
  }
}

typedef _BindPress = CanvasInputTarget? Function(int);

class _CanvasTap extends TapGestureRecognizer {
  _CanvasTap() : super(supportedDevices: _devices);

  late _BindPress bind;
  CanvasInputTarget? _press;

  @override
  void handleTapDown({required PointerDownEvent down}) {
    _press = bind(down.pointer);
    super.handleTapDown(down: down);
  }

  @override
  void handleTapUp({required PointerDownEvent down, required PointerUpEvent up}) {
    final press = _press;
    _press = null;
    if (press?.current == true) {
      super.handleTapUp(down: down, up: up);
    } else {
      onTapCancel?.call();
    }
  }

  @override
  void handleTapCancel({required PointerDownEvent down, required String reason, PointerCancelEvent? cancel}) {
    _press = null;
    super.handleTapCancel(down: down, cancel: cancel, reason: reason);
  }
}

mixin _SinglePress on OneSequenceGestureRecognizer {
  int? pointer;

  @override
  bool isPointerAllowed(PointerEvent event) => pointer == null && super.isPointerAllowed(event as PointerDownEvent);

  @override
  void handleNonAllowedPointer(PointerDownEvent event) {
    if (pointer == null) super.handleNonAllowedPointer(event);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    pointer = event.pointer;
    super.addAllowedPointer(event);
  }

  @override
  void addPointerPanZoom(PointerPanZoomStartEvent event) {}

  @override
  void didStopTrackingLastPointer(int pointer) {
    try {
      super.didStopTrackingLastPointer(pointer);
    } finally {
      this.pointer = null;
    }
  }
}

class _CanvasPan extends PanGestureRecognizer with _SinglePress {
  _CanvasPan() : super(supportedDevices: _devices) {
    dragStartBehavior = DragStartBehavior.down;
  }

  CanvasInputTarget? _press;

  void configure(
    _BindPress bind,
    ValueChanged<CanvasInputTarget>? onPress,
    GestureDragStartCallback? start,
    GestureDragUpdateCallback? update,
    GestureDragEndCallback? end,
    GestureDragCancelCallback? cancel,
  ) {
    onStart = (details) {
      final press = _press = bind(pointer!);
      if (press == null) return;
      onPress?.call(press);
      start?.call(details);
    };
    onUpdate = (details) {
      if (_press?.current == true) update?.call(details);
    };
    onEnd = (details) {
      final press = _press;
      _press = null;
      if (press?.current == true) end?.call(details);
    };
    onCancel = () {
      final press = _press;
      _press = null;
      if (press?.current == true) {
        cancel?.call();
        press!.cancel();
      }
    };
  }

  /// A dragged element unmounts when it is scrolled away, and then never hears the release.
  @override
  void dispose() {
    final press = _press;
    _press = null;
    // Canceling notifies widgets, which is not allowed while the tree is being unmounted.
    if (press != null) WidgetsBinding.instance.addPostFrameCallback((_) => press.cancel());
    super.dispose();
  }
}

Map<Type, GestureRecognizerFactory> canvasDragGestures(BuildContext context, GestureMultiDragStartCallback start) {
  final scope = CanvasPressScope.of(context);
  return scope == null
      ? {ImmediateMultiDragGestureRecognizer: immediateDragGestureFactory(start)}
      : {
          _CanvasMultiDrag: GestureRecognizerFactoryWithHandlers<_CanvasMultiDrag>(
            _CanvasMultiDrag.new,
            (recognizer) {
              recognizer.onStart = (position) {
                final press = scope.entry.bindPress(recognizer.pointer!);
                final drag = press == null ? null : start(position);
                if (drag == null) {
                  recognizer.releasePointer();
                  return null;
                }
                return _BoundDrag(press!, drag);
              };
            },
          ),
        };
}

class _CanvasMultiDrag extends ImmediateMultiDragGestureRecognizer {
  _CanvasMultiDrag() : super(supportedDevices: _devices);

  int? pointer;

  @override
  bool isPointerAllowed(PointerDownEvent event) => pointer == null && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    pointer = event.pointer;
    super.addAllowedPointer(event);
    GestureBinding.instance.pointerRouter.addRoute(event.pointer, _releaseOnEnd);
  }

  @override
  void acceptGesture(int pointer) {
    if (this.pointer == pointer) super.acceptGesture(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    if (this.pointer == pointer) releasePointer();
    super.rejectGesture(pointer);
  }

  void _releaseOnEnd(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) releasePointer();
  }

  void releasePointer() {
    if (pointer case final active?) {
      pointer = null;
      GestureBinding.instance.pointerRouter.removeRoute(active, _releaseOnEnd);
    }
  }

  @override
  void dispose() {
    releasePointer();
    super.dispose();
  }
}

class _BoundDrag extends Drag {
  _BoundDrag(this.press, this.drag);

  final CanvasInputTarget press;
  final Drag drag;

  @override
  void update(DragUpdateDetails details) {
    // Flutter reports a zero delta on press, and a click must not count as a drag.
    if (press.current && details.delta != Offset.zero) drag.update(details);
  }

  @override
  void end(DragEndDetails details) {
    if (press.current) drag.end(details);
  }

  @override
  void cancel() {
    if (press.current) {
      drag.cancel();
      press.cancel();
    }
  }
}
