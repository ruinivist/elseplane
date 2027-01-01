// Draws a freehand stroke.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:uuid/uuid.dart';

class PenGesture extends CanvasGesture with ChangeNotifier {
  PenGesture(PointerSample down, {required this.session})
    : defaults = session.defaults,
      points = [_point(down)],
      _lastScreen = down.screen,
      super(down.event.pointer);

  static const _minimumPointDistanceSquared = 4.0;

  final EditorSession session;
  final DrawingDefaults defaults;

  /// The stroke so far, on the canvas. It grows while it is drawn.
  final List<PenPointData> points;
  Offset _lastScreen;

  @override
  void move(PointerSample sample) {
    _add(sample);
    notifyListeners();
  }

  @override
  void end(PointerSample sample) {
    _add(sample);
    final position = penBounds(points, 0).topLeft;
    session.placeMember(
      PenElementData(
        id: const Uuid().v4(),
        position: position,
        points: [for (final point in points) PenPointData(point.position - position, pressure: point.pressure)],
        color: defaults.color,
        width: defaults.width,
        streamline: defaults.streamline,
      ),
    );
  }

  void _add(PointerSample sample) {
    if ((sample.screen - _lastScreen).distanceSquared <= _minimumPointDistanceSquared) return;
    _lastScreen = sample.screen;
    points.add(_point(sample));
  }

  static PenPointData _point(PointerSample sample) => PenPointData(sample.canvas, pressure: _pressure(sample.event));

  static double _pressure(PointerEvent event) {
    if (event.pressureMin == event.pressureMax) return 0.5;
    return ((event.pressure - event.pressureMin) / (event.pressureMax - event.pressureMin)).clamp(0.0, 1.0);
  }
}
