// Draws one shared accent ring outside an element's visible edge.
// Used by element views without affecting layout or hit testing.

import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

const selectionRingWidth = 2.0;

/// Paints an accent ring around [outline], or nothing when it is null.
class SelectionRing extends StatelessWidget {
  const SelectionRing({
    required this.outline,
    required this.child,
    this.strokeWidth = 0,
    this.filled = true,
    this.rounded = false,
    super.key,
  });

  final Path Function(Size size)? outline;
  final double strokeWidth;
  final bool filled;
  final bool rounded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final outline = this.outline;
    // Keep CustomPaint mounted so toggling selection never remounts child editors.
    return CustomPaint(
      foregroundPainter: outline == null
          ? null
          : _SelectionRingPainter(
              color: BTheme.of(context).colors.accent,
              outline: outline,
              strokeWidth: strokeWidth,
              filled: filled,
              rounded: rounded,
            ),
      child: child,
    );
  }
}

class _SelectionRingPainter extends CustomPainter {
  const _SelectionRingPainter({
    required this.color,
    required this.outline,
    required this.strokeWidth,
    required this.filled,
    required this.rounded,
  });

  final Color color;
  final Path Function(Size size) outline;
  final double strokeWidth;
  final bool filled;
  final bool rounded;

  @override
  void paint(Canvas canvas, Size size) {
    final path = outline(size);
    final bounds = path.getBounds();
    if (!bounds.isFinite) return;
    final outerWidth = strokeWidth + selectionRingWidth * 2;
    final cap = rounded ? StrokeCap.round : StrokeCap.butt;
    final join = rounded ? StrokeJoin.round : StrokeJoin.miter;
    // Miter joins can project up to miterLimit (4) times the half-stroke width.
    final outset = rounded ? outerWidth / 2 : outerWidth * 2;
    // Stroke inside a layer and clear the object's area so translucent fills, strokes and dash gaps stay untouched.
    canvas
      ..saveLayer(bounds.inflate(outset + 1), Paint())
      ..drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = outerWidth
          ..strokeCap = cap
          ..strokeJoin = join,
      );
    if (filled) {
      canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.fill,
      );
    }
    if (strokeWidth > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = cap
          ..strokeJoin = join,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SelectionRingPainter oldDelegate) => true;
}
