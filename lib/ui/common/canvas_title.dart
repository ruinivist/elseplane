// Provides the canvas name, breadcrumb path, and optional title action.
// Used by the page chrome. It knows only the texts and callbacks it is given.

import 'dart:math' as math;

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/text_width.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Canvas title ----------

class CanvasTitle extends StatefulWidget {
  // ---------- Construction ----------

  const CanvasTitle({
    required this.path,
    this.onPressed,
    this.indicator,
    this.indicatorLabel,
    this.actionLabel,
    this.onAction,
    this.showActionWithoutHover = false,
    super.key,
  });

  final List<String> path;
  final VoidCallback? onPressed;
  final String? indicator;
  final String? indicatorLabel;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool showActionWithoutHover;

  // ---------- Sizing ----------

  /// Measures the title used to place it beside the toolbar.
  double collapsedWidthOf(BuildContext context) {
    final style = BTheme.of(context).typo.body;
    return textWidth(context, path.last, style) +
        BSpacing.panel * 2 +
        (indicator == null ? 0 : textWidth(context, indicator!, style));
  }

  @override
  State<CanvasTitle> createState() => _CanvasTitleState();
}

class _CanvasTitleState extends State<CanvasTitle> {
  // ---------- State ----------

  var _hovered = false;
  var _focused = false;

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);

    if (widget.indicator != null) return _titleWithAction(theme);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TextButton(
        onPressed: widget.onPressed,
        style: _titleStyle(theme),
        child: Semantics(
          label: widget.path.join(' / '),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.path.length > 1)
                  TweenAnimationBuilder<double>(
                    duration: BMotion.quick,
                    curve: Curves.easeOutCubic,
                    tween: Tween(begin: 0, end: _hovered ? 1 : 0),
                    child: Text(
                      '${widget.path.take(widget.path.length - 1).join(' / ')} / ',
                    ),
                    builder: (context, value, child) => ClipRect(
                      child: Align(
                        alignment: Alignment.centerRight,
                        widthFactor: value,
                        child: Opacity(opacity: value, child: child),
                      ),
                    ),
                  ),
                Text(widget.path.last),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _titleWithAction(BTheme theme) {
    final showAction = _hovered || _focused || (widget.showActionWithoutHover && widget.onAction != null);
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        hitTestBehavior: HitTestBehavior.translucent,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final controls = Wrap(
              children: [
                _markedTitle(theme, constraints.maxWidth),
                if (showAction && widget.actionLabel != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: BSizes.controlLarge),
                    child: TextButton(
                      key: const ValueKey('canvas-title-action'),
                      style: constraints.maxWidth < 80
                          ? TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6))
                          : null,
                      onPressed: widget.onAction,
                      child: Text(widget.actionLabel!),
                    ),
                  ),
              ],
            );
            if (widget.collapsedWidthOf(context) <= constraints.maxWidth) return controls;
            return Tooltip(
              message: widget.path.join(' / '),
              excludeFromSemantics: true,
              positionDelegate: (position) => positionDependentBox(
                size: position.overlaySize,
                childSize: position.tooltipSize,
                target: position.target,
                preferBelow: true,
                verticalOffset: position.targetSize.height / 2 + 4,
              ),
              child: controls,
            );
          },
        ),
      ),
    );
  }

  Widget _markedTitle(BTheme theme, double maxWidth) {
    final path = widget.path.join(' / ');
    final indicatorLabel = widget.indicatorLabel;
    return TextButton(
      onPressed: widget.onPressed,
      style: _titleStyle(theme),
      child: Semantics(
        label: indicatorLabel == null ? path : '$path, $indicatorLabel',
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.path.last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              LimitedBox(
                maxWidth: math.max(0, maxWidth - BSpacing.panel * 2),
                child: Text(widget.indicator!),
              ),
            ],
          ),
        ),
      ),
    );
  }

  ButtonStyle _titleStyle(BTheme theme) => rowStyle(theme, radius: BGeo.radiusMedium, height: BSizes.controlLarge);
}
