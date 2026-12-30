// Provides elseplane's compact labeled switch button.
// Used by app-wide settings, preference surfaces, and menu toggles.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';

// ---------- Geometry ----------

const _switchSize = Size(34, 20);
const _thumbSize = 16.0;
const _highlightInset = 8.0;

// ---------- Widgets ----------

/// Renders a compact settings row with a trailing binary switch.
/// Used by preference surfaces that toggle a labeled boolean value.
class LabeledSwitch extends StatelessWidget {
  // ---------- Construction ----------

  const LabeledSwitch({
    required this.label,
    required this.value,
    required this.onChanged,
    this.focusNode,
    super.key,
  }) : _menuItem = false,
       closeOnActivate = true;

  const LabeledSwitch.menu({
    required this.label,
    required this.value,
    required this.onChanged,
    this.focusNode,
    super.key,
    this.closeOnActivate = true,
  }) : _menuItem = true;

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final FocusNode? focusNode;
  final bool _menuItem;
  final bool closeOnActivate;

  /// The switch and the gap before it.
  static final double switchSpace = BSpacing.related + _switchSize.width;

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    final toggle = onChanged == null ? null : () => onChanged!(!value);

    final on = value && toggle != null;
    final edge = Border.all(color: toggle == null ? colors.divider : colors.controlBorder);
    final content = Row(
      children: [
        Expanded(
          child: Text(label, style: _menuItem || toggle == null ? null : TextStyle(color: colors.strong)),
        ),
        const SizedBox(width: BSpacing.related),
        SizedBox.fromSize(
          size: _switchSize,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: on ? colors.accent : colors.inset,
              border: on ? null : edge,
              borderRadius: BorderRadius.circular(_switchSize.height / 2),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: AnimatedAlign(
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : BMotion.quick,
                curve: Curves.easeOutCubic,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: toggle == null ? colors.disabled : colors.raised,
                    shape: BoxShape.circle,
                    border: on ? null : edge,
                    boxShadow: [
                      BoxShadow(
                        color: colors.shadow,
                        blurRadius: 2,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: const SizedBox.square(dimension: _thumbSize),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return Semantics(
      toggled: value,
      child: _menuItem
          ? MenuItemButton(
              focusNode: focusNode,
              onPressed: toggle,
              closeOnActivate: closeOnActivate,
              child: content,
            )
          // The highlight reaches past the label, which stays in line with the labels around it.
          : LayoutBuilder(
              builder: (context, constraints) => OverflowBox(
                fit: OverflowBoxFit.deferToChild,
                maxWidth: constraints.maxWidth + 2 * _highlightInset,
                child: TextButton(
                  focusNode: focusNode,
                  onPressed: toggle,
                  style: rowStyle(theme, padding: const EdgeInsets.symmetric(horizontal: _highlightInset)).copyWith(
                    textStyle: WidgetStatePropertyAll(theme.typo.label),
                  ),
                  child: content,
                ),
              ),
            ),
    );
  }
}
