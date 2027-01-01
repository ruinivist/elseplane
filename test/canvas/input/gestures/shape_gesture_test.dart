// Verifies shape creation bounds and minimum size.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/input/gestures/shape_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shape normalizes drags and rejects undersized shapes', () {
    final session = testSession(CanvasLibrary.emptyDocument);
    session.setDrawingDefaults(
      session.defaults.copyWith(
        shapeKind: ShapeKind.hexagon,
        shapeColor: const ExactColor(0xffdc3f3f),
        shapeFill: const ExactColor(0xff2f6fde),
        shapeWidth: 3,
      ),
    );
    Iterable<ShapeElementData> shapes() => session.document.elements.cast();
    ShapeGesture press(PointerDownEvent down) => ShapeGesture(testSample(down), session: session);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);

    final gesture = press(pointer.down(const Offset(180, 140)))..move(testSample(pointer.move(const Offset(40, 20))));
    expect(gesture.preview.rect, const Rect.fromLTRB(40, 20, 180, 140));
    expect(shapes(), isEmpty);
    gesture.end(testSample(pointer.up()));

    expect(shapes(), hasLength(1));
    expect(shapes().single.kind, ShapeKind.hexagon);
    expect(shapes().single.position, const Offset(40, 20));
    expect(shapes().single.size, const Size(140, 120));
    expect(shapes().single.strokeColor, const ExactColor(0xffdc3f3f));
    expect(shapes().single.fillColor, const ExactColor(0xff2f6fde));
    expect(shapes().single.strokeWidth, 3);

    final tiny = TestPointer(2, PointerDeviceKind.mouse);
    press(tiny.down(const Offset(200, 200))).end(testSample(tiny.up(), const Offset(220, 220)));
    expect(shapes(), hasLength(1));
  });
}
