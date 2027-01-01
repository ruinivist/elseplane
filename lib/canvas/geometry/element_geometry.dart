// Moves saved elements and works out their bounds from given title and media sizes.

import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/media_geometry.dart';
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

/// Resizes [value] as if its bottom right corner had moved by [delta] canvas units from where it was at [start],
/// its unrotated body. The opposite corner stays in place, although elements rotate around their center.
CanvasElementData resizeElement(CanvasElementData value, Rect start, Offset delta) {
  final rotation = value is RotatingMemberData ? value.rotation : 0.0;
  final local = screenDeltaToLocal(delta, scale: 1, rotation: rotation);

  Size resized(Size minimum) => Size(
    math.max(minimum.width, start.width + local.dx),
    math.max(minimum.height, start.height + local.dy),
  );

  Offset position(Size size) {
    final center = (size - start.size as Offset) / 2;
    return start.topLeft + (screenDeltaToLocal(center, scale: 1, rotation: -rotation) - center);
  }

  switch (value) {
    case TextElementData():
      final size = resized(const Size(textNodeMinimumWidth, textNodeMinimumHeight));
      return value.copyWith(position: position(size), size: size);
    case CodeElementData():
      final size = resized(codeBlockMinimumSize);
      return value.copyWith(position: position(size), size: size);
    case ShapeElementData():
      final size = resized(shapeMinimumSize);
      return value.copyWith(position: position(size), size: size);
    case FrameElementData():
      return value.copyWith(size: resized(frameMinimumSize));
    case MediaElementData(pdf: final pdf?):
      final size = resized(pdfMinimumSize);
      return value.copyWith(
        position: position(size),
        width: size.width,
        pdf: (height: size.height, position: pdf.position, title: pdf.title),
      );
    case MediaElementData():
      // The current proportions, which an image only has once it is loaded.
      final inverseRatio = 1 / mediaBlockSize(value, urlPanelHeight: 0).aspectRatio;
      final widthDelta = (local.dx + local.dy * inverseRatio) / (1 + inverseRatio * inverseRatio);
      final width = math.max(_mediaResizeMinimumWidth, start.width + widthDelta);
      return value.copyWith(position: position(Size(width, width * inverseRatio)), width: width);
    case PenElementData() || ArrowElementData():
      throw ArgumentError('Element does not resize');
  }
}

ArrowElementData moveArrowPoint(ArrowElementData value, int index, Offset position) {
  RangeError.checkValueInInterval(index, 0, value.controls.length + 1, 'index');
  if (index == 0) return value.copyWith(start: minimumLengthArrowPoint(position, value.end, value.start));
  if (index == value.controls.length + 1) {
    return value.copyWith(end: minimumLengthArrowPoint(position, value.start, value.end));
  }
  return value.copyWith(controls: List.of(value.controls)..[index - 1] = position);
}
