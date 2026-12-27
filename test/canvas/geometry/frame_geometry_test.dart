import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const frame = FrameElementData(id: 'f', position: Offset.zero, size: frameMinimumSize, color: Color(0xff000000));
  test('seven screen pixel strips leave the minimum body hollow at every zoom', () {
    for (final scale in [canvasMinScale, 1.0, canvasMaxScale]) {
      final g = FrameGeometry(frame, scale, 30, 34);
      expect(g.tab.width, 76);
      expect(g.overlaps(const Rect.fromLTWH(79, 59, 2, 2)), isFalse);
      expect(g.overlaps(Rect.fromLTWH(-3 / scale, 50, 1, 1)), isTrue);
      expect(g.overlaps(Rect.fromLTWH(4 / scale, 50, 1, 1)), isFalse);
      expect(g.overlaps(g.bounds), isTrue);
    }
    final g = FrameGeometry(frame, 1, 30, 34);
    expect(g.overlaps(const Rect.fromLTWH(80, -25, 10, 10)), isFalse);
    expect(g.overlaps(const Rect.fromLTWH(25, -25, 10, 10)), isTrue);
  });
  test('fit adds symmetric padding and respects minimum dimensions', () {
    expect(fittedFrame([Rect.zero]), Rect.fromCenter(center: Offset.zero, width: 160, height: 120));
    expect(fittedFrame([const Rect.fromLTWH(0, 0, 200, 300)]), const Rect.fromLTWH(-32, -32, 264, 364));
  });
}
