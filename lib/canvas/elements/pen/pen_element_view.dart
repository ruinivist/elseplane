// Renders persisted pen strokes and performs stroke-level hit testing.
// Used by the canvas element stack for saved freehand drawings.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/pen/pen_resources.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/canvas/widgets/canvas_colors.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:elseplane/canvas/widgets/selection_ring.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/widgets.dart';

// ---------- Rendering ----------

/// Renders and handles movement for a persisted freehand stroke.
/// Used by the canvas element stack.
class PenElementView extends StatelessWidget {
  const PenElementView({
    required this.resources,
    required this.data,
    required this.selected,
    this.onTap,
    super.key,
  });

  final PenResources resources;
  final PenElementData data;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: resources.bounds.size,
      child: ListenableBuilder(
        listenable: resources,
        builder: (context, _) => Semantics(
          container: true,
          label: 'Drawing stroke',
          selected: selected,
          child: SelectionRing(
            outline: selected ? (_) => resources.path : null,
            rounded: true,
            child: CanvasBodyGesture(
              behavior: HitTestBehavior.deferToChild,
              onTap: onTap,
              child: CustomPaint(
                painter: _PenStrokePainter(
                  path: resources.path,
                  edge: () => resources.edge,
                  color: data.color.resolve(BTheme.of(context).colors),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------- Painter and hit testing ----------

class _PenStrokePainter extends CustomPainter {
  const _PenStrokePainter({
    required this.path,
    required this.edge,
    required this.color,
  });

  final Path path;
  final List<List<Offset>> Function() edge;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool hitTest(Offset position) =>
      // The click margin presses a point on the edge, which rounding can put just outside the path.
      path.contains(position) || (closestPoint(position, edge()) - position).distance <= 0.001;

  @override
  bool shouldRepaint(_PenStrokePainter oldDelegate) => oldDelegate.path != path || oldDelegate.color != color;
}
