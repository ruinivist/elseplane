// Renders persisted shapes with movement, resizing, and hit testing.
// Used by the canvas element stack for saved shape models.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_kind.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_editor.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_preview.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/selection_ring.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/canvas/geometry/shape_geometry.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Rendering ----------

/// Renders and handles movement and resizing for a persisted shape.
/// Used by the canvas element stack.
class ShapeElementView extends StatefulWidget {
  const ShapeElementView({
    required this.data,
    required this.resources,
    required this.selected,
    required this.onActivate,
    required this.onMove,
    this.onChangeEnd,
    super.key,
  });

  final ShapeElementData data;
  final ShapeEditorResources resources;
  final bool selected;
  final VoidCallback onActivate;
  final ValueChanged<Offset> onMove;
  final VoidCallback? onChangeEnd;

  @override
  State<ShapeElementView> createState() => _ShapeElementViewState();
}

class _ShapeElementViewState extends State<ShapeElementView> {
  Offset? _dragPosition;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.resources,
      builder: (context, _) {
        final data = widget.resources.data;
        final path = shapePath(data.kind, Offset.zero & data.size);
        final textBounds = shapeTextBounds(data.kind, data.size, data.strokeWidth);
        final labelSize = data.labelFontSize ?? defaultShapeLabelFontSize;
        final colors = BTheme.of(context).colors;
        final labelColor = shapeLabelColor(
          colors,
          label: data.labelColor,
          outline: data.strokeColor,
          fill: data.fillColor,
        ).resolve(colors);
        return SizedBox.fromSize(
          size: data.size,
          child: Semantics(
            container: true,
            label: data.kind.label,
            selected: widget.selected,
            child: SelectionRing(
              outline: widget.selected ? (_) => path : null,
              strokeWidth: data.strokeWidth,
              child: CanvasBodyGesture(
                behavior: HitTestBehavior.deferToChild,
                onTap: widget.onActivate,
                onPanStart: (details) => _dragPosition = details.globalPosition,
                onPanUpdate: (details) {
                  final previous = _dragPosition!;
                  _dragPosition = details.globalPosition;
                  widget.onMove(details.globalPosition - previous);
                },
                onPanEnd: (_) {
                  _dragPosition = null;
                  widget.onChangeEnd?.call();
                },
                onPanCancel: () => _dragPosition = null,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _ShapePainter(
                          path: path,
                          color: data.strokeColor.resolve(colors),
                          fillColor: data.fillColor?.resolve(colors),
                          strokeWidth: data.strokeWidth,
                        ),
                      ),
                    ),
                    if (widget.resources.editing)
                      Positioned.fromRect(
                        rect: textBounds,
                        child: TextMarkdownEditor(
                          field: widget.resources.field,
                          fontSize: labelSize,
                          color: labelColor,
                          centered: true,
                        ),
                      )
                    else if (!textBounds.isEmpty && data.text.trim().isNotEmpty)
                      Positioned.fromRect(
                        rect: textBounds,
                        child: ScrollConfiguration(
                          // Also stops wide code and tables, so the wheel always reaches the canvas.
                          behavior: const MaterialScrollBehavior().copyWith(
                            physics: const NeverScrollableScrollPhysics(),
                            scrollbars: false,
                          ),
                          // Wide code brings its own scrollbar, which must leave drags to the shape.
                          child: ScrollbarTheme(
                            data: ScrollbarTheme.of(context).copyWith(interactive: false),
                            child: Align(
                              child: SingleChildScrollView(
                                child: TextMarkdownPreview(
                                  source: data.text,
                                  images: widget.resources.field.images,
                                  fontFamily: data.labelFontFamily ?? defaultFontFamily,
                                  fontSize: labelSize,
                                  color: labelColor,
                                  centered: true,
                                  onActivate: widget.onActivate,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------- Painter ----------

class _ShapePainter extends CustomPainter {
  const _ShapePainter({
    required this.path,
    required this.color,
    required this.fillColor,
    required this.strokeWidth,
  });

  final Path path;
  final Color color;
  final Color? fillColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    paintShape(
      canvas,
      path: path,
      color: color,
      fillColor: fillColor,
      strokeWidth: strokeWidth,
    );
  }

  @override
  bool hitTest(Offset position) =>
      path.contains(position) || (closestPoint(position, pathLines(path)) - position).distance <= strokeWidth / 2;

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) =>
      oldDelegate.path != path ||
      oldDelegate.color != color ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

// ---------- ShapeElementView painting ----------

void paintShape(
  Canvas canvas, {
  required Path path,
  required Color color,
  required Color? fillColor,
  required double strokeWidth,
}) {
  if (fillColor case final fillColor?) {
    canvas.drawPath(path, Paint()..color = fillColor);
  }
  canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth,
  );
}
