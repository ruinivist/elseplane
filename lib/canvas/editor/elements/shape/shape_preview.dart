// Paints a shape while it is being drawn.
// Used by the canvas preview overlay.

import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/gestures/shape_gesture.dart';
import 'package:elseplane/canvas/geometry/shape_geometry.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/widgets.dart';

// ---------- Painters ----------

/// Paints an in-progress shape in screen coordinates.
/// Used by the canvas overlay while a [ShapeGesture] is active.
class ShapePreviewPainter extends CustomPainter {
  const ShapePreviewPainter({
    required this.preview,
    required this.colors,
    required this.canvasOffset,
    required this.canvasScale,
  });

  final ShapePreview preview;
  final BColors colors;
  final Offset canvasOffset;
  final double canvasScale;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromPoints(
      (preview.rect.topLeft - canvasOffset) * canvasScale,
      (preview.rect.bottomRight - canvasOffset) * canvasScale,
    );
    final path = shapePath(preview.kind, rect);
    paintShape(
      canvas,
      path: path,
      color: preview.strokeColor.resolve(colors),
      fillColor: preview.fillColor?.resolve(colors),
      strokeWidth: preview.strokeWidth * canvasScale,
    );
  }

  @override
  bool shouldRepaint(ShapePreviewPainter oldDelegate) =>
      oldDelegate.preview.kind != preview.kind ||
      oldDelegate.preview.rect != preview.rect ||
      oldDelegate.colors != colors ||
      oldDelegate.canvasOffset != canvasOffset ||
      oldDelegate.canvasScale != canvasScale ||
      oldDelegate.preview.strokeColor != preview.strokeColor ||
      oldDelegate.preview.fillColor != preview.fillColor ||
      oldDelegate.preview.strokeWidth != preview.strokeWidth;
}
