import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const frame = FrameElementData(id: 'f', position: Offset.zero, size: frameMinimumSize, color: ExactColor(0xff000000));
  test('a rectangle overlaps a frame at its border and title tab, not inside it', () {
    final g = FrameGeometry(frame, 30, 8);
    expect(g.tab.width, 76);
    for (final (rect, overlaps) in const [
      (Rect.fromLTWH(79, 59, 2, 2), false),
      (Rect.fromLTWH(1, 1, 158, 118), false),
      (Rect.fromLTWH(-1, 50, 2, 2), true),
      (Rect.fromLTWH(159, 50, 2, 2), true),
      (Rect.fromLTWH(50, 119, 2, 2), true),
      (Rect.fromLTWH(-3, 50, 2, 2), false),
      (Rect.fromLTWH(-10, -50, 200, 200), true),
      (Rect.fromLTWH(80, -25, 10, 10), false),
      (Rect.fromLTWH(25, -25, 10, 10), true),
    ]) {
      expect(g.overlaps(rect), overlaps, reason: '$rect');
    }
  });
  test('fit adds symmetric padding and respects minimum dimensions', () {
    expect(fittedFrame([Rect.zero]), Rect.fromCenter(center: Offset.zero, width: 160, height: 120));
    expect(fittedFrame([const Rect.fromLTWH(0, 0, 200, 300)]), const Rect.fromLTWH(-32, -32, 264, 364));
  });
}
