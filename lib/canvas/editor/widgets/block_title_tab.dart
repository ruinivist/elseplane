// Shared Code, PDF, and Frame title with an optional cutout surface for the rounded body.
import 'dart:math' as math;

import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/glass_surface.dart';
import 'package:material_ui/material_ui.dart';

const titleHint = 'Untitled';
const titleInset = 12.0;
const titleLockWidth = 20.0;

TextStyle blockTitleStyle(BuildContext context) {
  final theme = BTheme.of(context);
  return Theme.of(context).textTheme.bodyLarge!.merge(theme.typo.body).copyWith(color: theme.colors.textHeading);
}

/// Measures the title tab width to match [BlockTitleTab]'s intrinsic layout.
double measureBlockTitleTabWidth(
  String title, {
  required TextStyle style,
  required TextScaler scaler,
  required TextDirection direction,
  required double borderWidth,
  bool locked = false,
  String hint = titleHint,
  double inset = titleInset,
  double lockWidth = titleLockWidth,
}) {
  double measure(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textScaler: scaler,
      textDirection: direction,
    )..layout();
    try {
      return painter.maxIntrinsicWidth;
    } finally {
      painter.dispose();
    }
  }

  // RenderEditable reserves _kCaretGap (1.0) + default cursorWidth (2.0); InputDecoration keeps hint size.
  final width = math.max(measure(hint), measure(title) + 3);
  return width + (inset + borderWidth) * 2 + (locked ? lockWidth : 0);
}

/// Returns the outer edge for a titled block (Code or PDF), including its tab only when [showTitle].
Path Function(Size size) titledBlockOutline(
  BuildContext context, {
  required bool showTitle,
  required String title,
  required double borderWidth,
}) {
  final radius = BTheme.of(context).geo.radiusMedium;
  if (!showTitle) {
    return (size) => Path()
      ..addRRect(radius.toRRect(Rect.fromLTWH(0, elementTitleHeight, size.width, size.height - elementTitleHeight)));
  }
  final tabWidth = measureBlockTitleTabWidth(
    title,
    style: blockTitleStyle(context),
    scaler: MediaQuery.textScalerOf(context),
    direction: Directionality.of(context),
    borderWidth: borderWidth,
  );
  return (size) =>
      frameOutlinePath(size, Size(tabWidth.clamp(titleMinWidth, size.width), elementTitleHeight), radius.topLeft.x);
}

// ---------- Title ----------

// AnimatedSwitcher retains outgoing titles, which still need the current blur decision.
class BlockTitleBlur extends InheritedWidget {
  const BlockTitleBlur({required this.enabled, required super.child, super.key});

  final bool enabled;

  @override
  bool updateShouldNotify(BlockTitleBlur oldWidget) => enabled != oldWidget.enabled;
}

class BlockTitleTab extends StatelessWidget {
  const BlockTitleTab({
    required this.kind,
    required this.controller,
    required this.focusNode,
    required this.size,
    required this.glass,
    required this.color,
    required this.border,
    required this.editing,
    this.locked = false,
    this.showSurface = true,
    this.fieldKey,
    this.onChanged,
    this.onEditingComplete,
    this.onPaste,
    super.key,
    this.onInteract,
  });

  final String kind;
  final TextEditingController controller;
  final FocusNode focusNode;
  final Size size;
  final bool glass;
  final Color color;
  final BorderSide border;
  final bool locked;
  final bool showSurface;
  final Key? fieldKey;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onEditingComplete;
  final bool editing;
  final VoidCallback? onPaste;
  final VoidCallback? onInteract;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    final style = blockTitleStyle(context);

    final borderRadius = BorderRadius.only(
      topLeft: theme.geo.radiusMedium.topLeft,
      topRight: theme.geo.radiusMedium.topRight,
    );
    return IntrinsicWidth(
      child: Stack(
        key: ValueKey(editing ? '$kind-title-input-tab' : '$kind-title-tab'),
        clipBehavior: Clip.none,
        children: [
          if (showSurface)
            Positioned.fill(
              bottom: -theme.geo.radiusMedium.topLeft.y,
              child: glass
                  ? GlassSurface(
                      key: ValueKey(editing ? '$kind-title-input-tab-surface' : '$kind-title-tab-surface'),
                      blurEnabled: context.dependOnInheritedWidgetOfExactType<BlockTitleBlur>()!.enabled,
                      borderRadius: borderRadius,
                      clipper: _TitleSurfaceClipper(
                        theme.geo.radiusMedium.toRRect(const Offset(0, elementTitleHeight) & size),
                      ),
                      child: const SizedBox.expand(),
                    )
                  : ClipPath(
                      clipper: _TitleSurfaceClipper(
                        theme.geo.radiusMedium.toRRect(const Offset(0, elementTitleHeight) & size),
                      ),
                      child: Container(
                        key: ValueKey(editing ? '$kind-title-input-tab-surface' : '$kind-title-tab-surface'),
                        decoration: BoxDecoration(
                          color: color,
                          border: Border(top: border, left: border, right: border),
                          borderRadius: borderRadius,
                        ),
                      ),
                    ),
            ),
          Container(
            constraints: BoxConstraints(minWidth: titleMinWidth, maxWidth: size.width),
            height: elementTitleHeight,
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.fromLTRB(titleInset + border.width, border.width, titleInset + border.width, 0),
            child: Semantics(
              label: editing ? null : controller.text,
              child: ExcludeSemantics(
                excluding: !editing,
                child: IgnorePointer(
                  ignoring: !editing,
                  child: Row(
                    children: [
                      if (locked) const SizedBox(width: titleLockWidth, child: Icon(Icons.lock_outline, size: 16)),
                      Expanded(
                        child: !editing && controller.text.trim().isEmpty
                            ? Text(titleHint, maxLines: 1, style: style.copyWith(color: colors.textMuted))
                            : Actions(
                                actions: {
                                  if (onPaste != null)
                                    PasteTextIntent: CallbackAction<PasteTextIntent>(
                                      onInvoke: (_) {
                                        if (editing) onPaste!();
                                        return null;
                                      },
                                    ),
                                },
                                child: TextFormField(
                                  key: fieldKey ?? ValueKey(editing ? '$kind-title-input' : '$kind-title-text'),
                                  contextMenuBuilder: null,
                                  onTap: onInteract,
                                  onChanged: onChanged,
                                  onEditingComplete: onEditingComplete,
                                  onTapAlwaysCalled: true,
                                  controller: controller,
                                  focusNode: focusNode,
                                  style: style,
                                  cursorColor: colors.accent,
                                  readOnly: !editing,
                                  canRequestFocus: editing,
                                  showCursor: editing,
                                  enableInteractiveSelection: editing,
                                  decoration: InputDecoration(
                                    hintText: titleHint,
                                    hintStyle: style.copyWith(color: colors.textMuted),
                                    border: InputBorder.none,
                                    isCollapsed: true,
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps the extended title surface outside the body's rounded outline.
class _TitleSurfaceClipper extends CustomClipper<Path> {
  const _TitleSurfaceClipper(this.body);

  final RRect body;

  @override
  Path getClip(Size size) => Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    Path()..addRRect(body),
  );

  @override
  bool shouldReclip(_TitleSurfaceClipper oldClipper) => body != oldClipper.body;
}
