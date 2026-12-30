// Provides elseplane's themed context menu and action model.
// Used by interactive surfaces that expose grouped pointer actions.

import 'dart:math' as math;

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:elseplane/ui/common/menu_surface.dart';
import 'package:elseplane/ui/common/text_width.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// ---------- Models ----------

class ContextMenuAction {
  const ContextMenuAction({
    required this.label,
    required this.icon,
    this.onPressed,
    this.shortcut,
    this.destructive = false,
    this.groups = const [],
    this.focusNode,
    this.closeOnActivate = true,
  }) : toggleValue = null;

  const ContextMenuAction.toggle({
    required this.label,
    required bool value,
    required this.onPressed,
    this.focusNode,
    this.closeOnActivate = true,
  }) : toggleValue = value,
       icon = null,
       shortcut = null,
       destructive = false,
       groups = const [];

  final String label;
  final IconData? icon;
  final bool? toggleValue;
  final VoidCallback? onPressed;
  final SingleActivator? shortcut;
  final bool destructive;
  final List<List<ContextMenuAction>> groups;
  final FocusNode? focusNode;
  final bool closeOnActivate;
}

// ---------- Widgets ----------

/// Renders a context menu around a pointer-interactive child.
/// Used by canvas elements and other surfaces with grouped actions.
class ContextMenu extends StatefulWidget {
  const ContextMenu({
    required this.groups,
    required this.child,
    this.semanticLabel,
    this.title,
    this.controller,
    this.onClose,
    this.consumeOutsideTap = true,
    super.key,
  });

  final List<List<ContextMenuAction>> groups;
  final Widget child;
  final String? semanticLabel;
  final String? title;
  final MenuController? controller;
  final VoidCallback? onClose;
  final bool consumeOutsideTap;

  /// The width of a menu with these actions, for placing it beside something.
  static double widthOf(BuildContext context, List<List<ContextMenuAction>> groups) =>
      _rowWidth(context, groups) + 2 * BSpacing.tight;

  @override
  State<ContextMenu> createState() => _ContextMenuState();
}

class _ContextMenuState extends State<ContextMenu> {
  final _firstItemFocus = FocusNode(debugLabel: 'Context menu first action');

  ContextMenuAction? get _firstAction => widget.groups
      .expand((group) => group)
      .where((action) => action.onPressed != null || action.groups.isNotEmpty)
      .firstOrNull;

  @override
  void dispose() {
    _firstItemFocus.dispose();
    super.dispose();
  }

  void _focusFirstAction() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final action = _firstAction;
      if (action != null) (action.focusNode ?? _firstItemFocus).requestFocus();
    });
  }

  // ---------- Composition ----------

  Widget _item(BuildContext context, ContextMenuAction action, double width) {
    final focusNode = action.focusNode ?? (identical(action, _firstAction) ? _firstItemFocus : null);
    if (action.toggleValue case final value?) {
      return SizedBox(
        width: width,
        child: LabeledSwitch.menu(
          label: action.label,
          value: value,
          focusNode: focusNode,
          onChanged: action.onPressed == null ? null : (_) => action.onPressed!(),
          closeOnActivate: action.closeOnActivate,
        ),
      );
    }
    final theme = BTheme.of(context);
    final style = rowStyle(theme, danger: action.destructive);
    // Flutter draws the shortcut in the row's own color, so that color is quiet and the label gets the usual one.
    final itemStyle = style.copyWith(
      foregroundColor: controlStyle(theme, quiet: true).foregroundColor,
      foregroundBuilder: (_, states, child) =>
          Provider<Color?>.value(value: style.foregroundColor?.resolve(states), child: child),
    );
    final icon = Icon(action.icon, size: BSizes.iconSmall);
    final label = Builder(
      builder: (context) => Text(action.label, style: TextStyle(color: context.watch<Color?>())),
    );
    final item = action.groups.isNotEmpty
        ? SubmenuButton(
            focusNode: focusNode,
            style: itemStyle,
            menuStyle: menuShellStyle(),
            submenuIcon: const WidgetStatePropertyAll(Icon(LucideIcons.chevronRight, size: BSizes.iconSmall)),
            leadingIcon: icon,
            menuChildren: [MenuSurface(children: _items(context, action.groups))],
            child: label,
          )
        : MenuItemButton(
            focusNode: focusNode,
            onPressed: action.onPressed,
            closeOnActivate: action.closeOnActivate,
            style: itemStyle,
            trailingIcon: switch (action.shortcut) {
              final shortcut? => Text(_shortcutLabel(context, shortcut)),
              null => null,
            },
            leadingIcon: icon,
            child: label,
          );
    return SizedBox(width: width, child: item);
  }

  List<Widget> _items(BuildContext context, List<List<ContextMenuAction>> groups) {
    final width = _rowWidth(context, groups);
    return [
      for (final (index, group) in groups.indexed) ...[
        if (index > 0) SizedBox(width: width, child: const Divider(height: 8)),
        for (final action in group) _item(context, action, width),
      ],
    ];
  }

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return MenuAnchor(
      consumeOutsideTap: widget.consumeOutsideTap,
      style: menuShellStyle(),
      controller: widget.controller,
      onOpen: widget.controller == null ? _focusFirstAction : null,
      onClose: widget.onClose,
      menuChildren: [
        MenuSurface(
          children: [
            if (widget.title case final title?)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Text(title, style: theme.typo.label.copyWith(color: theme.colors.secondary)),
              ),
            ..._items(context, widget.groups),
          ],
        ),
      ],
      builder: (context, menuController, child) => widget.controller != null
          ? child!
          : Semantics(
              label: widget.semanticLabel,
              button: true,
              child: InkWell(
                mouseCursor: SystemMouseCursors.contextMenu,
                onTap: menuController.open,
                onSecondaryTapDown: (details) => menuController.open(position: details.localPosition),
                // The child draws its own states, so only the keyboard outline is drawn here.
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                child: Builder(
                  builder: (context) => CustomPaint(
                    foregroundPainter: ControlPainter(
                      theme.colors.indicator,
                      BGeo.radiusSmall,
                      focused: Focus.of(context).hasPrimaryFocus,
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
      // MenuAnchor's traversal shortcuts must yield to editing inside its content.
      child: DefaultTextEditingShortcuts(child: widget.child),
    );
  }
}

// ---------- Row width ----------

/// Fits the longest row, so its label and shortcut stay on one line.
double _rowWidth(BuildContext context, List<List<ContextMenuAction>> groups) {
  final style = BTheme.of(context).typo.body;
  var width = 160.0;
  for (final action in groups.expand((group) => group)) {
    final trailing = action.toggleValue != null
        ? LabeledSwitch.switchSpace
        : action.groups.isNotEmpty
        ? _itemGap + BSizes.iconSmall
        : action.shortcut != null
        ? _itemGap + textWidth(context, _shortcutLabel(context, action.shortcut!), style)
        : 0;
    final leading = action.icon == null ? 0 : BSizes.iconSmall + _itemGap;
    width = math.max(width, 2 * BSpacing.panel + leading + textWidth(context, action.label, style) + trailing);
  }
  // One more for rounding.
  return math.min(width.ceilToDouble() + 1, MediaQuery.textScalerOf(context).scale(_maxRowWidth));
}

/// A longer row, such as a long frame name, wraps. Grows with the text size.
const _maxRowWidth = 320.0;

/// The space Flutter puts between the parts of a menu row.
const _itemGap = 12.0;

/// Flutter's own label for a menu shortcut cannot be measured.
String _shortcutLabel(BuildContext context, SingleActivator shortcut) {
  final names = MaterialLocalizations.of(context);
  final mac = Theme.of(context).platform == TargetPlatform.macOS;
  return [
    if (shortcut.control) names.keyboardKeyControl,
    if (shortcut.shift)
      if (mac) '⇧' else names.keyboardKeyShift,
    if (shortcut.meta) '⌘',
    switch (shortcut.trigger) {
      LogicalKeyboardKey.delete => names.keyboardKeyDelete,
      LogicalKeyboardKey.backspace => names.keyboardKeyBackspace,
      final key => key.keyLabel,
    },
  ].join(mac ? ' ' : '+');
}
