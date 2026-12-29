import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_editor_resources.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/resize_handle.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/icon_drag.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _frameTabBorder = BorderSide();

FrameGeometry frameLayout(BuildContext context, FrameElementData frame, FrameEditorResources resources, double scale) {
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
  return FrameGeometry(frame, scale, width, elementTitleHeight);
}

class FrameElementView extends StatefulWidget {
  const FrameElementView({
    required this.frame,
    required this.resources,
    required this.onActivate,
    required this.onActivateWithoutPress,
    required this.onTitlePointerDown,
    required this.onMove,
    required this.onChangeEnd,
    required this.onResize,
    required this.onControlPointerDown,
    required this.modifierPressed,
    required this.toolListenable,
    required this.scale,
    required this.active,
    required this.highlight,
    required this.finishEditing,
    super.key,
  });
  final FrameElementData frame;
  final FrameEditorResources resources;
  final VoidCallback onActivate;
  final VoidCallback onActivateWithoutPress;
  final PointerDownEventListener onTitlePointerDown;
  final ValueChanged<Offset> onMove;
  final VoidCallback onChangeEnd;
  final ValueChanged<Offset> onResize;
  final PointerDownEventListener onControlPointerDown;
  final ValueListenable<bool> modifierPressed;
  final ValueListenable<CanvasTool> toolListenable;
  final double scale;
  final bool active;
  final bool highlight;
  final VoidCallback finishEditing;

  @override
  State<FrameElementView> createState() => _FrameElementViewState();
}

class _FrameElementViewState extends State<FrameElementView> {
  late Offset _dragPosition;

  @override
  Widget build(BuildContext context) {
    final FrameElementView(:frame, :resources, :scale, :active, :highlight, :finishEditing) = widget;
    final theme = BTheme.of(context);
    final geometry = frameLayout(context, frame, resources, scale);
    final origin = geometry.bounds.topLeft;
    final color = active || highlight ? theme.colors.accent : frame.color;
    final border = BorderSide(color: color, width: highlight ? 2 : 1);
    final editing = resources.editing;
    void activate() {
      if (widget.toolListenable.value == CanvasTool.select) widget.onActivateWithoutPress();
    }

    final tab = BlockTitleTab(
      kind: 'frame',
      fieldKey: ValueKey(editing ? 'frame-name' : 'frame-name-preview'),
      controller: resources.controller,
      focusNode: resources.focusNode,
      size: frame.size,
      glass: false,
      color: Colors.transparent,
      border: _frameTabBorder,
      selected: false,
      editing: editing,
      locked: frame.locked,
      showSurface: false,
      onEditingComplete: finishEditing,
    );
    final tabColor = theme.surfaceStyle == SurfaceStyle.glass ? theme.colors.simulatedGlass : theme.colors.surface;
    return SizedBox.fromSize(
      size: geometry.bounds.size,
      child: Stack(
        children: [
          Positioned.fromRect(
            rect: geometry.body.expandToInclude(geometry.tab).shift(-origin),
            child: IgnorePointer(
              child: CustomPaint(
                painter: _FrameOutlinePainter(
                  tabSize: geometry.tab.size,
                  radius: theme.geo.radiusMedium.topLeft.x,
                  tabColor: tabColor,
                  border: border,
                ),
              ),
            ),
          ),
          // The canvas owns drags in every other tool, so a frame may not claim them.
          ValueListenableBuilder(
            valueListenable: widget.toolListenable,
            builder: (context, tool, child) {
              final selecting = tool == CanvasTool.select;
              return CanvasBodyGesture(
                behavior: HitTestBehavior.deferToChild,
                onTap: widget.onActivate,
                onPanStart: selecting ? (details) => _dragPosition = details.globalPosition : null,
                onPanUpdate: selecting
                    ? (details) {
                        final previous = _dragPosition;
                        _dragPosition = details.globalPosition;
                        widget.onMove(_dragPosition - previous);
                      }
                    : null,
                onPanEnd: (_) => widget.onChangeEnd(),
                child: child!,
              );
            },
            child: SizedBox.fromSize(
              size: geometry.bounds.size,
              child: Stack(
                children: [
                  for (final edge in geometry.edges)
                    Positioned.fromRect(
                      rect: edge.shift(-origin),
                      child: const Listener(behavior: HitTestBehavior.opaque),
                    ),
                  Positioned(
                    left: geometry.tab.left - origin.dx,
                    top: geometry.tab.top - origin.dy,
                    child: editing
                        ? Focus(
                            onKeyEvent: (_, event) {
                              if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.enter) {
                                return KeyEventResult.ignored;
                              }
                              final composing = resources.controller.value.composing;
                              if (composing.isValid && !composing.isCollapsed) return KeyEventResult.ignored;
                              finishEditing();
                              return KeyEventResult.handled;
                            },
                            child: CanvasFieldRegion(field: EditorField.frameName, child: tab),
                          )
                        : Semantics(
                            button: true,
                            label: frame.displayName,
                            onTap: activate,
                            excludeSemantics: true,
                            child: Focus(
                              onKeyEvent: (_, event) {
                                if (event.logicalKey != LogicalKeyboardKey.enter &&
                                    event.logicalKey != LogicalKeyboardKey.space) {
                                  return KeyEventResult.ignored;
                                }
                                if (event is KeyDownEvent) activate();
                                return KeyEventResult.handled;
                              },
                              child: Listener(
                                behavior: HitTestBehavior.opaque,
                                onPointerDown: (event) {
                                  // The canvas owns presses in every other tool.
                                  if (widget.toolListenable.value == CanvasTool.select) {
                                    widget.onTitlePointerDown(event);
                                  }
                                },
                                child: tab,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
          if (active && !frame.locked)
            Positioned(
              right: geometry.pad,
              bottom: geometry.pad,
              child: ListenableBuilder(
                listenable: Listenable.merge([widget.toolListenable, widget.modifierPressed]),
                builder: (context, child) => AbsorbPointer(
                  absorbing: widget.toolListenable.value != CanvasTool.select || widget.modifierPressed.value,
                  child: child,
                ),
                child: ResizeHandle(
                  key: const ValueKey('frame-resize-handle'),
                  semanticLabel: 'Resize frame',
                  onPointerDown: widget.onControlPointerDown,
                  gestures: canvasDragGestures(
                    context,
                    (_) => CallbackDrag(widget.onResize, onEnd: widget.onChangeEnd),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Paints the frame tab fill and one seamless outline without a tab-bottom seam.
class _FrameOutlinePainter extends CustomPainter {
  const _FrameOutlinePainter({
    required this.tabSize,
    required this.radius,
    required this.tabColor,
    required this.border,
  });

  final Size tabSize;
  final double radius;
  final Color tabColor;
  final BorderSide border;

  @override
  void paint(Canvas canvas, Size size) {
    final tabW = tabSize.width;
    final tabH = tabSize.height;
    final bodyH = size.height - tabH;
    final bodyR = math.min(radius, math.min(size.width / 2, bodyH / 2));
    final tabR = math.min(radius, math.min(tabW / 2, tabH));
    final topRightR = math.min(bodyR, math.max<double>(0, size.width - tabW));

    final tabPath = Path()
      ..moveTo(0, tabH)
      ..lineTo(0, tabR)
      ..arcToPoint(Offset(tabR, 0), radius: Radius.circular(tabR))
      ..lineTo(tabW - tabR, 0)
      ..arcToPoint(Offset(tabW, tabR), radius: Radius.circular(tabR))
      ..lineTo(tabW, tabH)
      ..close();
    canvas.drawPath(tabPath, Paint()..color = tabColor);

    final outline = Path()
      ..moveTo(0, size.height - bodyR)
      ..lineTo(0, tabR)
      ..arcToPoint(Offset(tabR, 0), radius: Radius.circular(tabR))
      ..lineTo(tabW - tabR, 0)
      ..arcToPoint(Offset(tabW, tabR), radius: Radius.circular(tabR));
    if (topRightR > 0) {
      outline
        ..lineTo(tabW, tabH)
        ..lineTo(size.width - topRightR, tabH)
        ..arcToPoint(Offset(size.width, tabH + topRightR), radius: Radius.circular(topRightR));
    } else {
      outline.lineTo(size.width, tabH);
    }
    outline
      ..lineTo(size.width, size.height - bodyR)
      ..arcToPoint(Offset(size.width - bodyR, size.height), radius: Radius.circular(bodyR))
      ..lineTo(bodyR, size.height)
      ..arcToPoint(Offset(0, size.height - bodyR), radius: Radius.circular(bodyR))
      ..close();
    canvas.drawPath(
      outline,
      Paint()
        ..color = border.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = border.width,
    );
  }

  @override
  bool shouldRepaint(_FrameOutlinePainter old) =>
      tabSize != old.tabSize || radius != old.radius || tabColor != old.tabColor || border != old.border;
}
