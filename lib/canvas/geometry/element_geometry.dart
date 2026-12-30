// Calculates saved element translation and bounds from supplied layout measurements.
// Used by editor movement and clipboard placement without constructing views.

import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:elseplane/canvas/geometry/transforms.dart';

// ---------- Transforms ----------

CanvasElementData moveElement(CanvasElementData value, Offset delta, {bool keepAttachedEndpoints = false}) =>
    switch (value) {
      final TextElementData a => a.copyWith(position: a.position + delta),
      final CodeElementData a => a.copyWith(position: a.position + delta),
      final MediaElementData a => a.copyWith(position: a.position + delta),
      final FrameElementData a => a.copyWith(position: a.position + delta),
      final ShapeElementData a => a.copyWith(position: a.position + delta),
      final PenElementData a => a.copyWith(position: a.position + delta),
      final ArrowElementData a => a.copyWith(
        start: keepAttachedEndpoints && a.startAttachment != null ? a.start : a.start + delta,
        controls: [for (final point in a.controls) point + delta],
        end: keepAttachedEndpoints && a.endAttachment != null ? a.end : a.end + delta,
      ),
    };

Rect elementBounds(CanvasElementData value, {required double codeTitleHeight, required Size mediaSize}) =>
    switch (value) {
      final TextElementData a => a.position & a.size,
      CodeElementData(:final position, :final rotation, :final size) => _titledBounds(
        position,
        rotation,
        size,
        codeTitleHeight,
      ),
      MediaElementData(:final position, :final rotation, :final width, pdf: final pdf?) => _titledBounds(
        position,
        rotation,
        Size(width, pdf.height),
        codeTitleHeight,
      ),
      final MediaElementData a => a.position & mediaSize,
      final FrameElementData a => a.position & a.size,
      final ShapeElementData a => a.position & a.size,
      final PenElementData a => penBounds(a.points, a.width).shift(a.position),
      final ArrowElementData a => a.bounds,
    };

Rect _titledBounds(Offset position, double rotation, Size size, double codeTitleHeight) =>
    (position +
        Offset(
          math.sin(rotation) * codeTitleHeight / 2,
          -codeTitleHeight / 2 - math.cos(rotation) * codeTitleHeight / 2,
        )) &
    Size(size.width, size.height + codeTitleHeight);

// ---------- Resizing and arrow editing ----------

const _mediaResizeMinimumWidth = 200.0;

/// Resizes from the bottom right corner. The [apply] shift keeps the opposite corner in place, because
/// elements rotate around their center.
T _resized<T>(
  double rotation,
  Size size,
  Offset delta,
  Size minimum,
  T Function(Size size, Offset shift) apply,
) {
  final next = Size(
    math.max(minimum.width, size.width + delta.dx),
    math.max(minimum.height, size.height + delta.dy),
  );
  final center = (next - size as Offset) / 2;
  return apply(next, screenDeltaToLocal(center, scale: 1, rotation: -rotation) - center);
}

CanvasElementData resizeElement(CanvasElementData value, Offset delta) => switch (value) {
  final TextElementData a => _resized(
    a.rotation,
    a.size,
    delta,
    const Size(textNodeMinimumWidth, textNodeMinimumHeight),
    (size, shift) => a.copyWith(position: a.position + shift, size: size),
  ),
  final CodeElementData a => _resized(
    a.rotation,
    a.size,
    delta,
    codeBlockMinimumSize,
    (size, shift) => a.copyWith(position: a.position + shift, size: size),
  ),
  final ShapeElementData a => _resized(
    a.rotation,
    a.size,
    delta,
    shapeMinimumSize,
    (size, shift) => a.copyWith(position: a.position + shift, size: size),
  ),
  _ => throw ArgumentError('Element does not resize freely'),
};

MediaElementData resizeMediaElement(MediaElementData value, Offset delta, double aspectRatio) {
  if (value.pdf case final pdf?) {
    return _resized(
      value.rotation,
      Size(value.width, pdf.height),
      delta,
      pdfMinimumSize,
      (size, shift) => value.copyWith(
        position: value.position + shift,
        width: size.width,
        pdf: (height: size.height, position: pdf.position, title: pdf.title),
      ),
    );
  }
  final inverseRatio = 1 / aspectRatio;
  final widthDelta = (delta.dx + delta.dy * inverseRatio) / (1 + inverseRatio * inverseRatio);
  return _resized(
    value.rotation,
    Size(value.width, value.width * inverseRatio),
    Offset(widthDelta, widthDelta * inverseRatio),
    Size(_mediaResizeMinimumWidth, _mediaResizeMinimumWidth * inverseRatio),
    (size, shift) => value.copyWith(position: value.position + shift, width: size.width),
  );
}

ArrowElementData moveArrowPoint(ArrowElementData value, int index, Offset position) {
  RangeError.checkValueInInterval(index, 0, value.controls.length + 1, 'index');
  if (index == 0) return value.copyWith(start: minimumLengthArrowPoint(position, value.end, value.start));
  if (index == value.controls.length + 1) {
    return value.copyWith(end: minimumLengthArrowPoint(position, value.start, value.end));
  }
  return value.copyWith(controls: List.of(value.controls)..[index - 1] = position);
}
