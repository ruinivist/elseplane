// Shows unfinished drawings, the drag selection and tool cursors above the canvas content.
// Used by CanvasView; each layer follows only the input state it draws.

import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_preview.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_preview.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_preview.dart';
import 'package:elseplane/canvas/editor/tools/arrow_tool.dart';
import 'package:elseplane/canvas/editor/tools/pen_tool.dart';
import 'package:elseplane/canvas/editor/tools/shape_tool.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Fills the viewport without taking pointers.
/// Drafts in canvas coordinates also follow the provided controller as it pans and zooms.
class CanvasDraftLayers extends StatelessWidget {
  const CanvasDraftLayers({super.key});

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: Stack(
      children: [
        _ArrowDraft(),
        _FrameDraft(),
        _ShapeDraft(),
        _PenLayer(),
        _EraserCursor(),
        _Marquee(),
      ],
    ),
  );
}

// ---------- Drawings ----------

class _ArrowDraft extends StatelessWidget {
  const _ArrowDraft();

  @override
  Widget build(BuildContext context) {
    final tool = context.select<CanvasInput, ArrowTool?>((input) => input.arrow.isDrawing ? input.arrow : null);
    if (tool == null) return const SizedBox.shrink();
    final controller = context.read<LazyCanvasController>();
    final guideColor = BTheme.of(context).colors.accent;
    return Positioned.fill(
      // The preview's snap point also moves with its target, which updates the controller.
      child: ListenableBuilder(
        listenable: Listenable.merge([tool, controller]),
        builder: (context, _) => switch (tool.preview) {
          final preview? => CustomPaint(
            key: const ValueKey('arrow-preview'),
            painter: ArrowPreviewPainter(
              preview: preview,
              guideColor: guideColor,
              canvasOffset: controller.offset,
              canvasScale: controller.scale,
            ),
          ),
          null => const SizedBox.shrink(),
        },
      ),
    );
  }
}

class _FrameDraft extends StatelessWidget {
  const _FrameDraft();

  @override
  Widget build(BuildContext context) {
    final body = context.select<CanvasInput, Rect?>((input) => input.frame.preview);
    if (body == null) return const SizedBox.shrink();
    final controller = context.read<LazyCanvasController>();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FramePreview(body, (offset: controller.offset, scale: controller.scale)),
    );
  }
}

class _ShapeDraft extends StatelessWidget {
  const _ShapeDraft();

  @override
  Widget build(BuildContext context) {
    final preview = context.select<CanvasInput, ShapePreview?>((input) => input.shape.preview);
    if (preview == null) return const SizedBox.shrink();
    final controller = context.read<LazyCanvasController>();
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => CustomPaint(
          key: const ValueKey('shape-preview'),
          painter: ShapePreviewPainter(
            preview: preview,
            canvasOffset: controller.offset,
            canvasScale: controller.scale,
          ),
        ),
      ),
    );
  }
}

/// Repaints from the tool itself, so samples and hovering rebuild nothing.
class _PenLayer extends StatelessWidget {
  const _PenLayer();

  @override
  Widget build(BuildContext context) {
    final tool = context.select<CanvasInput, PenTool>((input) => input.pen);
    final enabled = context.select<EditorSession, bool>((session) => session.tool == CanvasTool.pen);
    if (!enabled) return const SizedBox.shrink();
    return Positioned.fill(
      child: CustomPaint(
        key: const ValueKey('pen-preview'),
        painter: PenPreviewPainter(tool: tool, color: BTheme.of(context).colors.accent),
      ),
    );
  }
}

// ---------- Cursor and drag selection ----------

class _EraserCursor extends StatelessWidget {
  const _EraserCursor();

  @override
  Widget build(BuildContext context) {
    final erasing = context.select<EditorSession, bool>((session) => session.tool == CanvasTool.eraser);
    final position = context.select<CanvasInput, ValueListenable<Offset?>?>(
      (input) => input.spaceHeld ? null : input.pointerPosition,
    );
    if (!erasing || position == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: position,
      builder: (context, pointer, child) => pointer == null
          ? const SizedBox.shrink()
          : Positioned(
              key: const ValueKey('eraser-cursor'),
              left: pointer.dx - 4,
              top: pointer.dy - 9,
              child: child!,
            ),
      child: Icon(LucideIcons.eraser, color: BTheme.of(context).colors.accent, size: 20),
    );
  }
}

class _Marquee extends StatelessWidget {
  const _Marquee();

  @override
  Widget build(BuildContext context) {
    final rect = context.select<CanvasInput, Rect?>((input) => input.marquee);
    if (rect == null) return const SizedBox.shrink();
    final colors = BTheme.of(context).colors;
    return Positioned.fromRect(
      key: const ValueKey('drag-selection-marquee'),
      rect: rect,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.accentSubtle.withValues(alpha: 0.45),
          border: Border.all(color: colors.accent),
        ),
      ),
    );
  }
}
