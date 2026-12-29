// Adds an element to the selection or removes it with a Ctrl or Cmd click.

import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Followed by the canvas, because elements ignore the pointer while the modifier is held.
class ToggleGesture extends CanvasGesture {
  ToggleGesture(PointerDownEvent down, {required this.slop, required this.onToggle})
    : _start = down.position,
      super(down.pointer);

  final double slop;
  final VoidCallback onToggle;
  final Offset _start;
  bool _click = true;

  @override
  void move(PointerSample sample) => _click &= (sample.event.position - _start).distance <= slop;

  @override
  void end(PointerSample sample) {
    move(sample);
    if (_click) onToggle();
  }

  @override
  void cancel() {}
}
