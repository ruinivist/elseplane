// Draws a freehand stroke in screen coordinates.
// CanvasView positions the finished stroke on the canvas.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

class PenGesture extends CanvasGesture with ChangeNotifier {
  PenGesture(PointerSample down, {required DrawingDefaults defaults, required this.onStroke})
    : stroke = (
        points: [_point(down.event)],
        color: defaults.color,
        width: defaults.width,
        streamline: defaults.streamline,
      ),
      super(down.event.pointer);

  static const _minimumPointDistanceSquared = 4.0;

  /// The stroke so far. Its points grow while it is drawn.
  final RawPenStroke stroke;
  final ValueChanged<RawPenStroke> onStroke;

  @override
  void move(PointerSample sample) {
    _add(sample);
    notifyListeners();
  }

  @override
  void end(PointerSample sample) {
    _add(sample);
    onStroke(stroke);
  }

  @override
  void cancel() {}

  void _add(PointerSample sample) {
    final distance = (sample.screen - stroke.points.last.position).distanceSquared;
    if (distance > _minimumPointDistanceSquared) stroke.points.add(_point(sample.event));
  }

  static PenPointData _point(PointerEvent event) => PenPointData(event.localPosition, pressure: _pressure(event));

  static double _pressure(PointerEvent event) {
    if (event.pressureMin == event.pressureMax) return 0.5;
    return ((event.pressure - event.pressureMin) / (event.pressureMax - event.pressureMin)).clamp(0.0, 1.0);
  }
}
