// Recognizes two clicks on the same thing.
// Used by CanvasInput, which decides when a double-click may happen at all.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// The only place that decides what a double-click is. Never delays the first click.
class DoubleClick {
  _Press? _first;
  _Press? _press;

  /// Whatever is pressed says what a double-click on it does. Nested widgets see
  /// a press innermost first, so only the first call for a pointer counts.
  /// A press without an [action] ends any pending pair.
  void press(PointerDownEvent event, {Object? target, VoidCallback? action}) {
    if (_press?.down.pointer == event.pointer) return;
    final second = _first?.pairsWith(event, target) ?? false;
    _first = null;
    _press = _Press(event, target, action, second: second);
  }

  /// The press on [target], while it can still become a click.
  PointerDownEvent? pressOn(Object target) => switch (_press) {
    final press? when press.action != null && identical(press.target, target) => press.down,
    _ => null,
  };

  /// Dragging too far is not a click, even if the pointer comes back.
  void move(PointerMoveEvent event) => _checkDistance(event);

  /// Runs the action of a second click on the same target and returns true.
  bool release(PointerUpEvent event) {
    _checkDistance(event);
    final press = _press;
    if (press == null || press.down.pointer != event.pointer) return false;
    _press = null;
    final action = press.action;
    if (action == null) return false;
    if (press.second) {
      action();
      return true;
    }
    _first = press..released = event.timeStamp;
    return false;
  }

  /// Ends the pair. A press that is still held stays taken, so an outer widget cannot claim it.
  void cancel() {
    _first = null;
    _press?.action = null;
  }

  void _checkDistance(PointerEvent event) {
    final down = _press?.down;
    if (down == null || down.pointer != event.pointer) return;
    if ((event.position - down.position).distance > computePanSlop(event.kind, null)) cancel();
  }
}

class _Press {
  _Press(this.down, this.target, this.action, {required this.second});

  final PointerDownEvent down;
  final Object? target;
  final bool second;

  /// Null once this press can no longer be part of a double-click.
  VoidCallback? action;
  late final Duration released;

  bool pairsWith(PointerDownEvent next, Object? nextTarget) =>
      identical(target, nextTarget) &&
      next.timeStamp >= released &&
      next.timeStamp - released <= kDoubleTapTimeout &&
      next.timeStamp - down.timeStamp >= kDoubleTapMinTime &&
      (next.position - down.position).distance <= kDoubleTapSlop;
}
