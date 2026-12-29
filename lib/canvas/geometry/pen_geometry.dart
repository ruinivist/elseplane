// Defines smoothed pen paths, bounds and hit testing.
// Used by the stroke preview, saved strokes and element bounds.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:perfect_freehand/perfect_freehand.dart' as pf;

// ---------- Geometry ----------

const _strokeHitSlop = 6.0;

/// The area a stroke can paint, in the coordinates of its [points].
Rect penBounds(List<PenPointData> points, double width) => points
    .map((point) => point.position & Size.zero)
    .reduce((a, b) => a.expandToInclude(b))
    // Full pressure makes a line 1.5 times as thick as its width.
    .inflate(0.75 * width);

/// Builds the filled freehand outline for sampled pen points.
/// Used by live previews and persisted stroke rendering.
Path createPenPath(List<PenPointData> points, double width, double streamline) {
  if (points.length == 1) {
    return Path()..addOval(Rect.fromCircle(center: points.single.position, radius: width / 2));
  }
  final simulatePressure = points.every((point) => point.pressure == points.first.pressure);
  final outline = pf.getStroke(
    [
      for (final point in points)
        pf.PointVector(
          point.position.dx,
          point.position.dy,
          point.pressure,
        ),
    ],
    options: pf.StrokeOptions(
      size: width,
      streamline: streamline,
      simulatePressure: simulatePressure,
    ),
  );
  final path = Path()..moveTo(outline.first.dx, outline.first.dy);
  for (var index = 1; index < outline.length - 1; index++) {
    final point = outline[index];
    final next = outline[index + 1];
    path.quadraticBezierTo(
      point.dx,
      point.dy,
      (point.dx + next.dx) / 2,
      (point.dy + next.dy) / 2,
    );
  }
  return path..close();
}

// ---------- Hit testing ----------

bool hitTestPenStroke(
  Offset position, {
  required List<PenPointData> points,
  required double width,
}) {
  final radius = width / 2 + _strokeHitSlop;
  final radiusSquared = radius * radius;
  if (points.length == 1) {
    return (position - points.single.position).distanceSquared <= radiusSquared;
  }
  for (var index = 1; index < points.length; index++) {
    if (distanceToSegmentSquared(
          position,
          points[index - 1].position,
          points[index].position,
        ) <=
        radiusSquared) {
      return true;
    }
  }
  return false;
}
