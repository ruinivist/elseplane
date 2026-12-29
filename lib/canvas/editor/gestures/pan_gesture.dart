// Pans the canvas with the secondary button, or opens a menu when it was only a click.

import 'package:elseplane/canvas/editor/canvas_input_viewport.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// A secondary-button press in Select. Other tools leave this button to the grid.
class PanGesture extends CanvasGesture {
  PanGesture(PointerDownEvent down, this._start, {required this.viewport, required this.onClick})
    : _velocity = VelocityTracker.withKind(down.kind)..addPosition(down.timeStamp, _start),
      super(down.pointer, button: kSecondaryButton);

  static const _slop = 4.0;

  final CanvasInputViewport viewport;
  final ValueChanged<Offset> onClick;
  final Offset _start;
  final VelocityTracker _velocity;
  bool _started = false;

  @override
  void move(PointerSample sample) {
    _velocity.addPosition(sample.event.timeStamp, sample.screen);
    if (_started) {
      viewport.updatePan(sample.screen, sample.event.localDelta);
      return;
    }
    final displacement = sample.screen - _start;
    if (displacement.distance <= _slop) return;
    _started = true;
    viewport
      ..startPan(_start)
      ..updatePan(sample.screen, displacement);
  }

  @override
  void end(PointerSample sample) {
    move(sample);
    if (_started) {
      viewport.endPan(_velocity.getVelocity());
    } else {
      onClick(sample.event.position);
    }
  }

  @override
  void cancel() {}
}
