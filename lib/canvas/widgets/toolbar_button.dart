// Provides the canvas toolbar's button styles and sizing.
// Used by toolbar actions and tool option buttons.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Widgets ----------

class ToolbarButton extends StatelessWidget {
  // ---------- Construction ----------

  const ToolbarButton({
    required this.onPressed,
    required this.child,
    required this.selected,
    this.compact = true,
    super.key,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool selected;
  final bool compact;

  // ---------- Geometry ----------

  static const regularSize = Size(80, BSizes.controlLarge);

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onPressed,
        style: controlStyle(theme, current: selected, marker: ControlMarker.line).copyWith(
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          fixedSize: WidgetStatePropertyAll(compact ? const Size.square(BSizes.controlLarge) : regularSize),
          iconColor: selected ? WidgetStatePropertyAll(theme.colors.indicator) : null,
          iconSize: const WidgetStatePropertyAll(BSizes.iconMedium),
        ),
        child: child,
      ),
    );
  }
}
