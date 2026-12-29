// Verifies frame creation bounds and minimum size.

import 'dart:ui';

import 'package:elseplane/canvas/editor/gestures/frame_gesture.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers.dart';

void main() {
  test('frame normalizes drags and rejects undersized frames', () {
    final accepted = <Rect>[];
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    const start = Offset(200, 150);
    FrameGesture press() => FrameGesture(testSample(pointer.down(start)), onFrame: accepted.add);

    final gesture = press();
    expect(gesture.preview, isNull);
    gesture.move(testSample(pointer.move(Offset.zero)));
    expect(gesture.preview, const Rect.fromLTWH(0, 0, 200, 150));
    expect(accepted, isEmpty);
    gesture.end(testSample(pointer.up()));
    expect(accepted, [const Rect.fromLTWH(0, 0, 200, 150)]);

    press().end(testSample(pointer.up(), const Offset(60, 0)));
    expect(accepted, hasLength(1));
  });
}
