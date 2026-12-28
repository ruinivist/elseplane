// Shared Code and PDF title with a cutout for the rounded body.
import 'package:elseplane/canvas/editor/elements/code/code_layout.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/glass_surface.dart';
import 'package:material_ui/material_ui.dart';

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
    required this.selected,
    required this.editing,
    this.onChanged,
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
  final bool selected;
  final ValueChanged<String>? onChanged;
  final bool editing;
  final VoidCallback? onPaste;
  final VoidCallback? onInteract;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    final style = theme.typo.body.copyWith(color: colors.textHeading);

    final borderRadius = BorderRadius.only(
      topLeft: theme.geo.radiusMedium.topLeft,
      topRight: theme.geo.radiusMedium.topRight,
    );
    return IntrinsicWidth(
      child: Stack(
        key: ValueKey(editing ? '$kind-title-input-tab' : '$kind-title-tab'),
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            bottom: -theme.geo.radiusMedium.topLeft.y,
            child: glass
                ? GlassSurface(
                    key: ValueKey(editing ? '$kind-title-input-tab-surface' : '$kind-title-tab-surface'),
                    selected: selected,
                    blurEnabled: context.dependOnInheritedWidgetOfExactType<BlockTitleBlur>()!.enabled,
                    borderRadius: borderRadius,
                    clipper: _TitleSurfaceClipper(
                      theme.geo.radiusMedium.toRRect(const Offset(0, codeTitleHeight) & size),
                    ),
                    child: const SizedBox.expand(),
                  )
                : ClipPath(
                    clipper: _TitleSurfaceClipper(
                      theme.geo.radiusMedium.toRRect(const Offset(0, codeTitleHeight) & size),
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
            constraints: BoxConstraints(minWidth: 76, maxWidth: size.width),
            height: codeTitleHeight,
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.fromLTRB(12 + border.width, border.width, 12 + border.width, 0),
            child: Semantics(
              label: editing ? null : controller.text,
              child: ExcludeSemantics(
                excluding: !editing,
                child: IgnorePointer(
                  ignoring: !editing,
                  child: Actions(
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
                      key: ValueKey(editing ? '$kind-title-input' : '$kind-title-text'),
                      contextMenuBuilder: null,
                      onTap: onInteract,
                      onChanged: onChanged,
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
                        hintText: 'Untitled',
                        hintStyle: style.copyWith(color: colors.textMuted),
                        border: InputBorder.none,
                        isCollapsed: true,
                      ),
                    ),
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
