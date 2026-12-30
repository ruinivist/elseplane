// Shows unfinished drawings, the drag selection and tool cursors above the canvas content.
// Used by CanvasView. Each layer waits for its own gesture, then listens to that gesture for samples.

import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_preview.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_preview.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_preview.dart';
import 'package:elseplane/canvas/editor/gestures/arrow_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/frame_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/shape_gesture.dart';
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

/// The active gesture if it is a [T]. Rebuilds [context] only when one starts or ends.
T? _selectGesture<T extends CanvasGesture>(BuildContext context) => context.select<CanvasInput, T?>(
  (input) => switch (input.gesture) {
    final T gesture => gesture,
    _ => null,
  },
);

// ---------- Drawings ----------

class _ArrowDraft extends StatelessWidget {
  const _ArrowDraft();

  @override
  Widget build(BuildContext context) {
    final gesture = _selectGesture<ArrowGesture>(context);
    if (gesture == null) return const SizedBox.shrink();
    final controller = context.read<LazyCanvasController>();
    final guideColor = BTheme.of(context).colors.accent;
    return Positioned.fill(
      // The preview's snap point also moves with its target, which updates the controller.
      child: ListenableBuilder(
        listenable: Listenable.merge([gesture, controller]),
        builder: (context, _) => CustomPaint(
          key: const ValueKey('arrow-preview'),
          painter: ArrowPreviewPainter(
            preview: gesture.preview,
            guideColor: guideColor,
            canvasOffset: controller.offset,
            canvasScale: controller.scale,
          ),
        ),
      ),
    );
  }
}

class _FrameDraft extends StatelessWidget {
  const _FrameDraft();

  @override
  Widget build(BuildContext context) {
    final gesture = _selectGesture<FrameGesture>(context);
    if (gesture == null) return const SizedBox.shrink();
    final controller = context.read<LazyCanvasController>();
    return ListenableBuilder(
      listenable: Listenable.merge([gesture, controller]),
      builder: (context, _) => switch (gesture.preview) {
        final body? => FramePreview(body, (offset: controller.offset, scale: controller.scale)),
        null => const SizedBox.shrink(),
      },
    );
  }
}

class _ShapeDraft extends StatelessWidget {
  const _ShapeDraft();

  @override
  Widget build(BuildContext context) {
    final gesture = _selectGesture<ShapeGesture>(context);
    if (gesture == null) return const SizedBox.shrink();
    final controller = context.read<LazyCanvasController>();
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: Listenable.merge([gesture, controller]),
        builder: (context, _) => CustomPaint(
          key: const ValueKey('shape-preview'),
          painter: ShapePreviewPainter(
            preview: gesture.preview,
            canvasOffset: controller.offset,
            canvasScale: controller.scale,
          ),
        ),
      ),
    );
  }
}

/// Repaints from the gesture and pointer themselves, so only panning and zooming rebuild it.
class _PenLayer extends StatelessWidget {
  const _PenLayer();

  @override
  Widget build(BuildContext context) {
    final width = context.select<EditorSession, double?>(
      (session) => session.tool == CanvasTool.pen ? session.defaults.width : null,
    );
    final gesture = _selectGesture<PenGesture>(context);
    final pointer = _selectToolPointer(context);
    if (width == null) return const SizedBox.shrink();
    final controller = context.read<LazyCanvasController>();
    final pointerColor = BTheme.of(context).colors.accent;
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => CustomPaint(
          key: const ValueKey('pen-preview'),
          painter: PenPreviewPainter(
            gesture: gesture,
            pointer: pointer,
            pointerWidth: width,
            pointerColor: pointerColor,
            canvasOffset: controller.offset,
            canvasScale: controller.scale,
          ),
        ),
      ),
    );
  }
}

// ---------- Cursor and drag selection ----------

/// The pointer position for a tool that draws its own cursor, or null while Space pans instead.
ValueListenable<Offset?>? _selectToolPointer(BuildContext context) =>
    context.select<CanvasInput, ValueListenable<Offset?>?>(
      (input) => input.spacePans ? null : input.pointerPosition,
    );

class _EraserCursor extends StatelessWidget {
  const _EraserCursor();

  @override
  Widget build(BuildContext context) {
    final erasing = context.select<EditorSession, bool>((session) => session.tool == CanvasTool.eraser);
    final position = _selectToolPointer(context);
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
    final gesture = _selectGesture<MarqueeGesture>(context);
    if (gesture == null) return const SizedBox.shrink();
    final colors = BTheme.of(context).colors;
    return ListenableBuilder(
      listenable: gesture,
      builder: (context, child) => switch (gesture.rect) {
        final rect? => Positioned.fromRect(
          key: const ValueKey('drag-selection-marquee'),
          rect: rect,
          child: child!,
        ),
        null => const SizedBox.shrink(),
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          // ignore: theme_lints/faded_role, the marquee stays lighter than a drop target
          color: colors.selection.withValues(alpha: 0.45),
          border: Border.all(color: colors.accent),
        ),
      ),
    );
  }
}
