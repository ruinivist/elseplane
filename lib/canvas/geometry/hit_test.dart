// Finds the closest point of an element's visible line.
// Shared by the elements' own hit tests and the click margin around them.

import 'dart:ui';

// ---------- Hit testing ----------

/// The point of [lines] closest to [position].
Offset closestPoint(Offset position, List<List<Offset>> lines) {
  var best = lines.first.first;
  for (final line in lines) {
    for (var index = 1; index < line.length; index++) {
      final start = line[index - 1];
      final segment = line[index] - start;
      final offset = position - start;
      final ratio = segment == Offset.zero
          ? 0.0
          : ((offset.dx * segment.dx + offset.dy * segment.dy) / segment.distanceSquared).clamp(0.0, 1.0);
      final point = start + segment * ratio;
      if ((position - point).distanceSquared < (position - best).distanceSquared) best = point;
    }
  }
  return best;
}

/// Straight lines that stay within about 0.1 of [path].
List<List<Offset>> pathLines(Path path) {
  final lines = <List<Offset>>[];
  for (final metric in path.computeMetrics()) {
    Offset at(double distance) => metric.getTangentForOffset(distance)!.position;
    final line = [at(0)];
    void follow(double from, double to) {
      final start = line.last;
      final end = at(to);
      final length = to - from;
      final middle = (from + to) / 2;
      // A curve strays at most half of √(length² - chord²) from its chord.
      // The middle is checked too, because Flutter measures slight bends as straight.
      if (length * length - (end - start).distanceSquared <= 0.04 && (at(middle) - (start + end) / 2).distance <= 0.1) {
        line.add(end);
      } else {
        follow(from, middle);
        follow(middle, to);
      }
    }

    follow(0, metric.length);
    lines.add(line);
  }
  return lines;
}
