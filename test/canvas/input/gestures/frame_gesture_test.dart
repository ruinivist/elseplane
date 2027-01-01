// Verifies frame creation bounds and minimum size.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/input/gestures/frame_gesture.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers.dart';

void main() {
  test('frame normalizes drags and rejects undersized frames', () {
    final session = testSession(CanvasLibrary.emptyDocument);
    Iterable<Rect> accepted() =>
        session.document.elements.cast<FrameElementData>().map((frame) => frame.position & frame.size);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    const start = Offset(200, 150);
    FrameGesture press() => FrameGesture(testSample(pointer.down(start)), session: session);

    final gesture = press();
    expect(gesture.preview, isNull);
    gesture.move(testSample(pointer.move(Offset.zero)));
    expect(gesture.preview, const Rect.fromLTWH(0, 0, 200, 150));
    expect(accepted(), isEmpty);
    gesture.end(testSample(pointer.up()));
    expect(accepted(), [const Rect.fromLTWH(0, 0, 200, 150)]);

    press().end(testSample(pointer.up(), const Offset(60, 0)));
    expect(accepted(), hasLength(1));
  });
}
