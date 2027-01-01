// Defines arrow paths, bounds, and endpoint constraints.
// Used by arrow models, creation previews, rendering, and hit testing.

// Immutable values stay independent of Flutter metadata.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';

// ---------- Geometry ----------

const _arrowHeadLength = 12.0;
const _arrowHeadHalfWidth = 5.0;

/// Calculates the curve, arrowhead, and painted bounds of an arrow.
/// Used by arrow models, painters, and previews.
class ArrowGeometry {
  ArrowGeometry({
    required this.start,
    required List<Offset> controls,
    required this.end,
  }) : assert(controls.isNotEmpty, 'An arrow needs at least one control'),
       controls = List.unmodifiable(controls);

  final Offset start;
  final List<Offset> controls;
  final Offset end;

  Offset get endTangent {
    for (final point in [...controls.reversed, start]) {
      final tangent = end - point;
      if (tangent != Offset.zero) return tangent / tangent.distance;
    }
    return const Offset(1, 0);
  }

  Offset get arrowheadBase => end - endTangent * _arrowHeadLength;

  Offset get arrowheadLeft {
    final tangent = endTangent;
    return arrowheadBase + Offset(-tangent.dy, tangent.dx) * _arrowHeadHalfWidth;
  }

  Offset get arrowheadRight {
    final tangent = endTangent;
    return arrowheadBase - Offset(-tangent.dy, tangent.dx) * _arrowHeadHalfWidth;
  }

  Path get shaftPath {
    final path = Path()..moveTo(start.dx, start.dy);
    for (var index = 0; index < controls.length; index++) {
      final control = controls[index];
      final join = index == controls.length - 1 ? end : (control + controls[index + 1]) / 2;
      path.quadraticBezierTo(control.dx, control.dy, join.dx, join.dy);
    }
    return path;
  }

  Path get arrowheadPath {
    return Path()
      ..moveTo(arrowheadLeft.dx, arrowheadLeft.dy)
      ..lineTo(end.dx, end.dy)
      ..lineTo(arrowheadRight.dx, arrowheadRight.dy);
  }

  /// Combines the un-dashed shaft and arrowhead for outer ring painting and hit testing.
  Path get outlinePath => Path()
    ..addPath(shaftPath, Offset.zero)
    ..addPath(arrowheadPath, Offset.zero);

  Rect bounds(double strokeWidth) =>
      shaftPath.getBounds().expandToInclude(arrowheadPath.getBounds()).inflate(strokeWidth / 2);

  ArrowGeometry shift(Offset offset) => ArrowGeometry(
    start: start + offset,
    controls: [for (final control in controls) control + offset],
    end: end + offset,
  );

  @override
  bool operator ==(Object other) =>
      other is ArrowGeometry &&
      start == other.start &&
      end == other.end &&
      controls.length == other.controls.length &&
      controls.indexed.every((entry) => entry.$2 == other.controls[entry.$1]);

  @override
  int get hashCode => Object.hash(start, end, Object.hashAll(controls));
}

Offset minimumLengthArrowPoint(Offset requested, Offset fixed, Offset current) {
  final vector = requested - fixed;
  if (vector.distance >= arrowMinimumLength) return requested;
  final delta = vector == Offset.zero ? current - fixed : vector;
  final direction = delta == Offset.zero ? const Offset(1, 0) : delta / delta.distance;
  return fixed + direction * (arrowMinimumLength + 1e-6);
}

// ---------- Saved arrow access ----------

extension ArrowElementGeometry on ArrowElementData {
  ArrowGeometry get geometry => ArrowGeometry(start: start, controls: controls, end: end);
  Rect get bounds => geometry.bounds(strokeWidth);
  ArrowGeometry get localGeometry => geometry.shift(-bounds.topLeft);
  int get pointCount => controls.length + 2;
  Offset point(int index) {
    RangeError.checkValidIndex(index, this, 'index', pointCount);
    return index == 0
        ? start
        : index == pointCount - 1
        ? end
        : controls[index - 1];
  }
}
