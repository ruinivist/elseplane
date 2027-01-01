// Paints the stroke being drawn and a dot that shows the pen's width at the pointer.
// Used by the canvas overlay while the pen tool is enabled.

import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:elseplane/canvas/input/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/widgets/canvas_colors.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Repaints when [gesture] takes a sample or [pointer] moves.
/// Either is null while there is no stroke or no dot to show.
class PenPreviewPainter extends CustomPainter {
  PenPreviewPainter({
    required this.gesture,
    required this.pointer,
    required this.pointerWidth,
    required this.colors,
    required this.canvasOffset,
    required this.canvasScale,
  }) : super(repaint: Listenable.merge([gesture, pointer]));

  final PenGesture? gesture;
  final ValueListenable<Offset?>? pointer;
  final double pointerWidth;
  final BColors colors;
  final Offset canvasOffset;
  final double canvasScale;

  @override
  void paint(Canvas canvas, Size size) {
    if (gesture case PenGesture(:final points, :final defaults)) {
      canvas
        ..save()
        ..scale(canvasScale)
        ..translate(-canvasOffset.dx, -canvasOffset.dy)
        ..drawPath(
          createPenPath(points, defaults.width, defaults.streamline),
          Paint()
            ..color = defaults.color.resolve(colors)
            ..style = PaintingStyle.fill,
        )
        ..restore();
    }
    if (pointer?.value case final position?) {
      canvas.drawCircle(
        position,
        pointerWidth * canvasScale / 2,
        Paint()
          ..color = colors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(PenPreviewPainter oldDelegate) =>
      oldDelegate.gesture != gesture ||
      oldDelegate.pointer != pointer ||
      oldDelegate.pointerWidth != pointerWidth ||
      oldDelegate.colors != colors ||
      oldDelegate.canvasOffset != canvasOffset ||
      oldDelegate.canvasScale != canvasScale;
}
