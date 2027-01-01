// Verifies pen sampling and pressure.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/input/gestures/pen_gesture.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers.dart';

void main() {
  test('pen normalizes pressure and filters nearby points', () {
    final session = testSession(CanvasLibrary.emptyDocument);
    Iterable<PenElementData> strokes() => session.document.elements.cast();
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
        session: session,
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

    expect(strokes(), hasLength(1));
    expect(
      strokes().single.points.map((point) => point.position),
      const [Offset.zero, Offset(3, 0), Offset(6, 0)],
    );
    expect(strokes().single.points.first.pressure, closeTo(0.5, 0.0001));
    expect(strokes().single.points[1].pressure, closeTo(1, 0.0001));
    expect(strokes().single.points.last.pressure, 0.5);
  });

  test('pen collects canvas points and filters them by their distance on screen', () {
    final session = testSession(CanvasLibrary.emptyDocument);
    Iterable<PenElementData> strokes() => session.document.elements.cast();
    const origin = Offset(-100, 50);
    for (final scale in [0.25, 2.0]) {
      PointerSample sample(PointerEvent event) => testSample(event, event.position / scale + origin);
      PenGesture(
          sample(const PointerDownEvent(position: Offset(10, 20))),
          session: session,
        )
        ..move(sample(const PointerMoveEvent(position: Offset(12, 20))))
        ..move(sample(const PointerMoveEvent(position: Offset(13, 20))))
        ..end(sample(const PointerUpEvent(position: Offset(4, 28))));
      final stroke = strokes().last;
      expect(stroke.position, const Offset(4, 20) / scale + origin);
      expect(
        [for (final point in stroke.points) point.position * scale],
        const [Offset(6, 0), Offset(9, 0), Offset(0, 8)],
      );
      expect(stroke.width, 8);
    }
  });
}
