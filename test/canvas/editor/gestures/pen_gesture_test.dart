// Verifies pen sampling and pressure.

import 'package:elseplane/canvas/editor/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers.dart';

void main() {
  test('pen normalizes pressure and filters nearby points', () {
    final strokes = <RawPenStroke>[];
    PenGesture(
        testSample(
          const PointerDownEvent(
            pointer: 1,
            kind: PointerDeviceKind.stylus,
            pressure: 0.5,
            pressureMin: 0.2,
            pressureMax: 0.8,
          ),
        ),
        defaults: testDrawingDefaults(),
        onStroke: strokes.add,
      )
      ..move(
        testSample(const PointerMoveEvent(pointer: 1, kind: PointerDeviceKind.stylus, position: Offset(2, 0))),
      )
      ..move(
        testSample(
          const PointerMoveEvent(
            pointer: 1,
            kind: PointerDeviceKind.stylus,
            position: Offset(3, 0),
            pressure: 0.8,
            pressureMin: 0.2,
            pressureMax: 0.8,
          ),
        ),
      )
      ..end(
        testSample(
          const PointerUpEvent(
            pointer: 1,
            kind: PointerDeviceKind.stylus,
            position: Offset(6, 0),
            pressureMin: 0,
            pressureMax: 0,
          ),
        ),
      );

    expect(strokes, hasLength(1));
    expect(
      strokes.single.points.map((point) => point.position),
      const [Offset.zero, Offset(3, 0), Offset(6, 0)],
    );
    expect(strokes.single.points.first.pressure, closeTo(0.5, 0.0001));
    expect(strokes.single.points[1].pressure, closeTo(1, 0.0001));
    expect(strokes.single.points.last.pressure, 0.5);
  });
}
