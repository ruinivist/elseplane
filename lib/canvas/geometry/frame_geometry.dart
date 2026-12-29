import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';

const frameHitHalfWidth = 3.5;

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

/// Builds the closed outer silhouette of a body with a flush top-left tab.
/// Shared by frame rendering and selection rings around titled blocks.
Path frameOutlinePath(Size size, Size tabSize, double radius) {
  final tabW = tabSize.width;
  final tabH = tabSize.height;
  final bodyH = size.height - tabH;
  final bodyR = math.min(radius, math.min(size.width / 2, bodyH / 2));
  final tabR = math.min(radius, math.min(tabW / 2, tabH));
  final topRightR = math.min(bodyR, math.max<double>(0, size.width - tabW));

  final outline = Path()
    ..moveTo(0, size.height - bodyR)
    ..lineTo(0, tabR)
    ..arcToPoint(Offset(tabR, 0), radius: Radius.circular(tabR))
    ..lineTo(tabW - tabR, 0)
    ..arcToPoint(Offset(tabW, tabR), radius: Radius.circular(tabR));
  if (topRightR > 0) {
    outline
      ..lineTo(tabW, tabH)
      ..lineTo(size.width - topRightR, tabH)
      ..arcToPoint(Offset(size.width, tabH + topRightR), radius: Radius.circular(topRightR));
  } else {
    outline.lineTo(size.width, tabH);
  }
  return outline
    ..lineTo(size.width, size.height - bodyR)
    ..arcToPoint(Offset(size.width - bodyR, size.height), radius: Radius.circular(bodyR))
    ..lineTo(bodyR, size.height)
    ..arcToPoint(Offset(0, size.height - bodyR), radius: Radius.circular(bodyR))
    ..close();
}

class FrameGeometry {
  FrameGeometry(FrameElementData frame, double scale, double titleWidth, double titleHeight)
    : body = frameBody(frame),
      bounds = outerBounds(frame, scale, titleHeight),
      pad = frameHitHalfWidth / scale,
      tab = Rect.fromLTWH(
        frame.position.dx,
        frame.position.dy - titleHeight,
        titleWidth.clamp(titleMinWidth, frame.size.width),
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
