import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_editor_resources.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/selection_ring.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _frameTabBorder = BorderSide();

FrameGeometry frameLayout(BuildContext context, FrameElementData frame, FrameEditorResources resources) {
  final width = resources.tabWidth(
    !resources.editing && frame.name.trim().isEmpty ? '' : frame.name,
    frame.locked,
    blockTitleStyle(context),
    MediaQuery.textScalerOf(context),
    Directionality.of(context),
    hint: titleHint,
    inset: titleInset,
    lockWidth: titleLockWidth,
    borderWidth: _frameTabBorder.width,
  );
  return FrameGeometry(frame, width, BGeo.radiusMedium.topLeft.x);
}

class FrameElementView extends StatefulWidget {
  const FrameElementView({
    required this.frame,
    required this.resources,
    required this.onActivate,
    required this.onActivateWithoutPress,
    required this.onMove,
    required this.onChangeEnd,
    required this.selected,
    required this.highlight,
    super.key,
  });
  final FrameElementData frame;
  final FrameEditorResources resources;
  final VoidCallback onActivate;
  final VoidCallback onActivateWithoutPress;
  final ValueChanged<Offset> onMove;
  final VoidCallback onChangeEnd;
  final bool selected;
  final bool highlight;

  @override
  State<FrameElementView> createState() => _FrameElementViewState();
}

class _FrameElementViewState extends State<FrameElementView> {
  late Offset _dragPosition;

  @override
  Widget build(BuildContext context) {
    final FrameElementView(:frame, :resources, :selected, :highlight) = widget;
    final theme = BTheme.of(context);
    final geometry = frameLayout(context, frame, resources);
    final color = highlight ? theme.colors.accent : frame.color.resolve(theme.colors);
    final border = BorderSide(color: color, width: highlight ? 2 : frameBorderWidth);
    final editing = resources.editing;

    final tab = BlockTitleTab(
      kind: 'frame',
      field: EditorField.frameName,
      fieldKey: ValueKey(editing ? 'frame-name' : 'frame-name-preview'),
      controller: resources.controller,
      focusNode: resources.focusNode,
      size: frame.size,
      glass: false,
      color: Colors.transparent,
      border: _frameTabBorder,
      editing: editing,
      locked: frame.locked,
      showSurface: false,
      finishEditing: resources.finishEditing,
    );
    final tabColor = theme.surfaceStyle == SurfaceStyle.glass ? theme.colors.simulatedGlass : theme.colors.surface;
    return SelectionRing(
      strokeWidth: border.width,
      outline: selected ? (_) => geometry.outline : null,
      child: CanvasBodyGesture(
        behavior: HitTestBehavior.deferToChild,
        onTap: widget.onActivate,
        onPanStart: (details) => _dragPosition = details.globalPosition,
        onPanUpdate: (details) {
          final previous = _dragPosition;
          _dragPosition = details.globalPosition;
          widget.onMove(_dragPosition - previous);
        },
        onPanEnd: (_) => widget.onChangeEnd(),
        child: SizedBox.fromSize(
          size: geometry.bounds.size,
          child: CustomPaint(
            painter: _FrameOutlinePainter(
              geometry: geometry,
              tabColor: tabColor,
              border: border,
            ),
            child: Align(
              alignment: Alignment.topLeft,
              child: editing
                  ? tab
                  : Semantics(
                      button: true,
                      label: frame.displayName,
                      onTap: widget.onActivateWithoutPress,
                      excludeSemantics: true,
                      child: Focus(
                        onKeyEvent: (_, event) {
                          if (event.logicalKey != LogicalKeyboardKey.enter &&
                              event.logicalKey != LogicalKeyboardKey.space) {
                            return KeyEventResult.ignored;
                          }
                          if (event is KeyDownEvent) widget.onActivateWithoutPress();
                          return KeyEventResult.handled;
                        },
                        child: tab,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the frame tab fill and one seamless outline without a tab-bottom seam.
class _FrameOutlinePainter extends CustomPainter {
  const _FrameOutlinePainter({
    required this.geometry,
    required this.tabColor,
    required this.border,
  });

  final FrameGeometry geometry;
  final Color tabColor;
  final BorderSide border;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: tabW, height: tabH) = geometry.tab.size;
    final tabR = math.min(geometry.radius, math.min(tabW / 2, tabH));

    final tabPath = Path()
      ..moveTo(0, tabH)
      ..lineTo(0, tabR)
      ..arcToPoint(Offset(tabR, 0), radius: Radius.circular(tabR))
      ..lineTo(tabW - tabR, 0)
      ..arcToPoint(Offset(tabW, tabR), radius: Radius.circular(tabR))
      ..lineTo(tabW, tabH)
      ..close();
    canvas
      ..drawPath(tabPath, Paint()..color = tabColor)
      ..drawPath(
        geometry.outline,
        Paint()
          ..color = border.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = border.width,
      );
  }

  @override
  bool hitTest(Offset position) =>
      (closestPoint(position, pathLines(geometry.outline)) - position).distance <= border.width / 2;

  @override
  bool shouldRepaint(_FrameOutlinePainter old) =>
      geometry.tab.size != old.geometry.tab.size ||
      geometry.radius != old.geometry.radius ||
      tabColor != old.tabColor ||
      border != old.border;
}
