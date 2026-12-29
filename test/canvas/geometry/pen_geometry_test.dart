// Verifies the thickness and bounds of pen strokes.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Tests ----------

void main() {
  test('a stroke is as thick as its width at normal pressure, and its bounds fit full pressure', () {
    for (final (pressure, thickness) in [(0.5, 8.0), (1.0, 12.0)]) {
      final points = [
        // A different pressure at the start keeps the rest from being simulated.
        const PenPointData(Offset(10, 20), pressure: 0.4),
        for (final x in [40.0, 70.0, 100.0]) PenPointData(Offset(x, 20), pressure: pressure),
      ];
      final ink = createPenPath(points, 8, 0).getBounds();
      expect(ink.height, closeTo(thickness, 0.3), reason: 'pressure $pressure');
      final bounds = penBounds(points, 8);
      expect(bounds, const Rect.fromLTRB(4, 14, 106, 26));
      expect(bounds.expandToInclude(ink), bounds);
    }
  });

  test('a single point is a circle as wide as the pen', () {
    for (final pressure in [0.1, 0.5, 1.0]) {
      final dot = createPenPath([PenPointData(const Offset(10, 20), pressure: pressure)], 8, 0.5);
      expect(dot.getBounds(), Rect.fromCircle(center: const Offset(10, 20), radius: 4));
      expect(dot.contains(const Offset(13, 23)), isFalse);
    }
  });
}
