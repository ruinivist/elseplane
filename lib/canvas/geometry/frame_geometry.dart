import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';

const frameHitHalfWidth = 3.5;
const frameTabMinWidth = 76.0;
const frameTabPadding = 13.0;
const frameLockWidth = 20.0;

Rect frameBody(FrameElementData frame) => frame.position & frame.size;

Rect fittedFrame(Iterable<Rect> bounds) {
  final rect = bounds.reduce((a, b) => a.expandToInclude(b)).inflate(32);
  return Rect.fromCenter(
    center: rect.center,
    width: math.max(rect.width, frameMinimumSize.width),
    height: math.max(rect.height, frameMinimumSize.height),
  );
}

Rect rotatedBounds(Rect rect, double angle) {
  final c = math.cos(angle).abs();
  final s = math.sin(angle).abs();
  return Rect.fromCenter(
    center: rect.center,
    width: c * rect.width + s * rect.height,
    height: c * rect.height + s * rect.width,
  );
}

class FrameGeometry {
  FrameGeometry(FrameElementData frame, double scale, double titleWidth, double titleHeight)
    : body = frameBody(frame),
      bounds = outerBounds(frame, scale, titleHeight),
      pad = frameHitHalfWidth / scale,
      tab = Rect.fromLTWH(
        frame.position.dx,
        frame.position.dy - titleHeight,
        titleWidth.clamp(frameTabMinWidth, frame.size.width),
        titleHeight,
      );
  static Offset bodyOffset(double scale, double titleHeight) {
    final pad = frameHitHalfWidth / scale;
    return Offset(pad, math.max(titleHeight, pad));
  }

  static Rect outerBounds(FrameElementData frame, double scale, double titleHeight) {
    final offset = bodyOffset(scale, titleHeight);
    return Rect.fromPoints(frame.position - offset, frameBody(frame).bottomRight + Offset(offset.dx, offset.dx));
  }

  final Rect body;
  final Rect tab;
  final double pad;
  final Rect bounds;
  List<Rect> get edges => [
    for (final x in [body.left, body.right]) Rect.fromLTRB(x - pad, body.top - pad, x + pad, body.bottom + pad),
    for (final y in [body.top, body.bottom]) Rect.fromLTRB(body.left - pad, y - pad, body.right + pad, y + pad),
  ];
  bool overlaps(Rect rect) => tab.overlaps(rect) || edges.any(rect.overlaps);
}
