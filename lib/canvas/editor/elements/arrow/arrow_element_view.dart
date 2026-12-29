// Renders persisted arrows, active editing points, and path-level hit testing.
// Used by the canvas element stack and active arrow editing overlay.

import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/gestures/arrow_gesture.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/selection_ring.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

// ---------- Rendering ----------

/// Renders a persisted arrow and handles its activation and movement.
/// Used by the canvas element stack.
class ArrowElementView extends StatefulWidget {
  const ArrowElementView({
    required this.data,
    required this.geometry,
    required this.selected,
    required this.onActivate,
    required this.onMove,
    required this.onChangeEnd,
    super.key,
  });

  final ArrowElementData data;
  final ArrowGeometry geometry;
  final bool selected;
  final VoidCallback onActivate;
  final ValueChanged<Offset> onMove;
  final VoidCallback onChangeEnd;

  @override
  State<ArrowElementView> createState() => _ArrowElementViewState();
}

class _ArrowElementViewState extends State<ArrowElementView> {
  Offset? _dragPosition;

  @override
  Widget build(BuildContext context) {
    final bounds = widget.geometry.bounds;
    final localGeometry = widget.geometry.shift(-bounds.topLeft);
    return SizedBox.fromSize(
      size: bounds.size,
      child: Semantics(
        container: true,
        label: 'Arrow',
        selected: widget.selected,
        child: SelectionRing(
          outline: widget.selected ? (_) => localGeometry.outlinePath : null,
          strokeWidth: widget.data.strokeWidth,
          filled: false,
          rounded: true,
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
              widget.onChangeEnd();
            },
            onPanCancel: () => _dragPosition = null,
            child: CustomPaint(
              painter: _ArrowPainter(
                geometry: localGeometry,
                color: widget.data.color,
                strokeStyle: widget.data.strokeStyle,
                strokeWidth: widget.data.strokeWidth,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws and handles every editable point of an active arrow.
class ArrowEditor extends StatelessWidget {
  const ArrowEditor({
    required this.geometry,
    required this.snapPoint,
    required this.canvasOffset,
    required this.canvasScale,
    required this.onChangeStart,
    required this.onPointChanged,
    required this.onChangeEnd,
    required this.onCancel,
    super.key,
  });

  final ArrowGeometry geometry;
  final Offset? snapPoint;
  final Offset canvasOffset;
  final double canvasScale;
  final VoidCallback onChangeStart;
  final void Function(CanvasInputTarget press, int point, Offset position, Offset globalPointer) onPointChanged;
  final ValueChanged<CanvasInputTarget> onChangeEnd;
  final ValueChanged<CanvasInputTarget> onCancel;

  Offset _toScreen(Offset point) => (point - canvasOffset) * canvasScale;

  @override
  Widget build(BuildContext context) {
    final colors = BTheme.of(context).colors;
    final canvasPoints = [geometry.start, ...geometry.controls, geometry.end];
    final points = canvasPoints.map(_toScreen).toList();
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              key: const ValueKey('arrow-bezier-guides'),
              painter: _ArrowGuidePainter(
                points: points,
                color: colors.accent.withValues(alpha: 0.55),
                snapPoint: snapPoint == null ? null : _toScreen(snapPoint!),
                snapColor: colors.accent,
              ),
            ),
          ),
        ),
        for (var point = 0; point < points.length; point++)
          Positioned(
            left: points[point].dx - _ArrowPointHandle.size / 2,
            top: points[point].dy - _ArrowPointHandle.size / 2,
            child: _ArrowPointHandle(
              key: ValueKey(
                'arrow-${point == 0
                    ? 'start'
                    : point == points.length - 1
                    ? 'end'
                    : 'control-${point - 1}'}-handle',
              ),
              label: point == 0
                  ? 'start'
                  : point == points.length - 1
                  ? 'end'
                  : 'control $point',
              isControl: point > 0 && point < points.length - 1,
              position: canvasPoints[point],
              canvasScale: canvasScale,
              onChangeStart: onChangeStart,
              onChanged: (press, position, pointer) => onPointChanged(press, point, position, pointer),
              onChangeEnd: onChangeEnd,
              onCancel: onCancel,
            ),
          ),
      ],
    );
  }
}

class _ArrowPointHandle extends StatefulWidget {
  const _ArrowPointHandle({
    required this.label,
    required this.isControl,
    required this.position,
    required this.canvasScale,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onCancel,
    super.key,
  });

  static const size = 28.0;
  static const visualSize = 10.0;

  final String label;
  final bool isControl;
  final Offset position;
  final double canvasScale;
  final VoidCallback onChangeStart;
  final void Function(CanvasInputTarget press, Offset position, Offset globalPointer) onChanged;
  final ValueChanged<CanvasInputTarget> onChangeEnd;
  final ValueChanged<CanvasInputTarget> onCancel;

  @override
  State<_ArrowPointHandle> createState() => _ArrowPointHandleState();
}

class _ArrowPointHandleState extends State<_ArrowPointHandle> {
  Offset? _requestedPosition;
  CanvasInputTarget? _press;

  @override
  Widget build(BuildContext context) {
    final colors = BTheme.of(context).colors;
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: Semantics(
        button: true,
        label: 'Move arrow ${widget.label} point',
        child: CanvasBodyGesture(
          onPress: (press) => _press = press,
          onPanStart: (_) {
            _requestedPosition = widget.position;
            widget.onChangeStart();
          },
          onPanUpdate: (details) {
            final position = _requestedPosition! + details.delta / widget.canvasScale;
            _requestedPosition = position;
            if (_press case final press?) widget.onChanged(press, position, details.globalPosition);
          },
          onPanEnd: (_) {
            _requestedPosition = null;
            final press = _press;
            _press = null;
            if (press != null) widget.onChangeEnd(press);
          },
          onPanCancel: () {
            _requestedPosition = null;
            final press = _press;
            _press = null;
            if (press != null) widget.onCancel(press);
          },
          child: SizedBox.square(
            dimension: _ArrowPointHandle.size,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.isControl ? colors.accent : colors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.accent, width: 2),
                ),
                child: const SizedBox.square(dimension: _ArrowPointHandle.visualSize),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ArrowGuidePainter extends CustomPainter {
  const _ArrowGuidePainter({
    required this.points,
    required this.color,
    this.snapPoint,
    this.snapColor,
  });

  final List<Offset> points;
  final Color color;
  final Offset? snapPoint;
  final Color? snapColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var index = 1; index < points.length; index++) {
      canvas.drawLine(points[index - 1], points[index], paint);
    }
    if (snapPoint case final point?) _paintSnapRing(canvas, point, snapColor!);
  }

  @override
  bool shouldRepaint(_ArrowGuidePainter oldDelegate) =>
      !listEquals(points, oldDelegate.points) ||
      color != oldDelegate.color ||
      snapPoint != oldDelegate.snapPoint ||
      snapColor != oldDelegate.snapColor;
}

void _paintSnapRing(Canvas canvas, Offset center, Color color) {
  canvas.drawCircle(
    center,
    6,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
}

// ---------- Painter ----------

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter({
    required this.geometry,
    required this.color,
    required this.strokeStyle,
    required this.strokeWidth,
  });

  final ArrowGeometry geometry;
  final Color color;
  final ArrowStrokeStyle strokeStyle;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    paintArrow(
      canvas,
      geometry: geometry,
      color: color,
      strokeStyle: strokeStyle,
      strokeWidth: strokeWidth,
    );
  }

  @override
  bool hitTest(Offset position) {
    return geometry.hitTest(position, strokeWidth: strokeWidth);
  }

  @override
  bool shouldRepaint(_ArrowPainter oldDelegate) {
    return oldDelegate.geometry.start != geometry.start ||
        !listEquals(oldDelegate.geometry.controls, geometry.controls) ||
        oldDelegate.geometry.end != geometry.end ||
        oldDelegate.color != color ||
        oldDelegate.strokeStyle != strokeStyle ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

// ---------- ArrowElementView painting ----------

const _arrowDashLength = 8.0;
const _arrowDashGap = 6.0;

void paintArrow(
  Canvas canvas, {
  required ArrowGeometry geometry,
  required Color color,
  required ArrowStrokeStyle strokeStyle,
  required double strokeWidth,
  double dashScale = 1,
}) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = strokeWidth;
  canvas
    ..drawPath(
      strokeStyle == ArrowStrokeStyle.dashed
          ? _dashedPath(
              geometry.shaftPath,
              dashLength: _arrowDashLength * dashScale,
              gapLength: _arrowDashGap * dashScale,
            )
          : geometry.shaftPath,
      paint,
    )
    ..drawPath(geometry.arrowheadPath, paint);
}

Path _dashedPath(
  Path source, {
  required double dashLength,
  required double gapLength,
}) {
  final result = Path();
  for (final metric in source.computeMetrics()) {
    for (var distance = 0.0; distance < metric.length; distance += dashLength + gapLength) {
      result.addPath(
        metric.extractPath(distance, math.min(distance + dashLength, metric.length)),
        Offset.zero,
      );
    }
  }
  return result;
}

// ---------- Painters ----------

/// Paints an in-progress arrow in screen coordinates.
/// Used by the canvas overlay while an [ArrowGesture] is active.
class ArrowPreviewPainter extends CustomPainter {
  const ArrowPreviewPainter({
    required this.preview,
    required this.guideColor,
    required this.canvasOffset,
    required this.canvasScale,
  });

  final ArrowPreview preview;
  final Color guideColor;
  final Offset canvasOffset;
  final double canvasScale;

  @override
  void paint(Canvas canvas, Size size) {
    final screenGeometry = ArrowGeometry(
      start: _toScreen(preview.geometry.start),
      controls: preview.geometry.controls.map(_toScreen).toList(),
      end: _toScreen(preview.geometry.end),
    );
    if (preview.showControls) {
      _ArrowGuidePainter(
        points: [screenGeometry.start, ...screenGeometry.controls, screenGeometry.end],
        color: guideColor.withValues(alpha: 0.55),
      ).paint(canvas, size);
      final paint = Paint()..color = guideColor;
      for (final control in screenGeometry.controls) {
        canvas.drawCircle(control, _ArrowPointHandle.visualSize / 2, paint);
      }
    }
    paintArrow(
      canvas,
      geometry: screenGeometry,
      color: preview.color,
      strokeStyle: preview.strokeStyle,
      strokeWidth: preview.strokeWidth * canvasScale,
      dashScale: canvasScale,
    );
    for (final point in preview.snapPoints) {
      _paintSnapRing(canvas, _toScreen(point), guideColor);
    }
  }

  Offset _toScreen(Offset point) => (point - canvasOffset) * canvasScale;

  @override
  bool shouldRepaint(ArrowPreviewPainter oldDelegate) {
    return oldDelegate.preview.geometry.start != preview.geometry.start ||
        !listEquals(oldDelegate.preview.geometry.controls, preview.geometry.controls) ||
        oldDelegate.preview.geometry.end != preview.geometry.end ||
        oldDelegate.canvasOffset != canvasOffset ||
        oldDelegate.canvasScale != canvasScale ||
        oldDelegate.preview.color != preview.color ||
        oldDelegate.preview.strokeStyle != preview.strokeStyle ||
        oldDelegate.preview.strokeWidth != preview.strokeWidth ||
        oldDelegate.preview.showControls != preview.showControls ||
        !listEquals(oldDelegate.preview.snapPoints, preview.snapPoints) ||
        oldDelegate.guideColor != guideColor;
  }
}
