// Paints the stroke being drawn and a dot that shows the pen's width at the pointer.
// Used by the canvas overlay while the pen tool is enabled.

import 'package:elseplane/canvas/editor/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Repaints when [gesture] takes a sample or [pointer] moves.
/// Either is null while there is no stroke or no dot to show.
class PenPreviewPainter extends CustomPainter {
  PenPreviewPainter({
    required this.gesture,
    required this.pointer,
    required this.pointerWidth,
    required this.pointerColor,
  }) : super(repaint: Listenable.merge([gesture, pointer]));

  final PenGesture? gesture;
  final ValueListenable<Offset?>? pointer;
  final double pointerWidth;
  final Color pointerColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (gesture?.stroke case final stroke?) {
      canvas.drawPath(
        createPenPath(stroke.points, stroke.width, stroke.streamline),
        Paint()
          ..color = stroke.color
          ..style = PaintingStyle.fill,
      );
    }
    if (pointer?.value case final position?) {
      canvas.drawCircle(
        position,
        pointerWidth / 2,
        Paint()
          ..color = pointerColor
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
      oldDelegate.pointerColor != pointerColor;
}
