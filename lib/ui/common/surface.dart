// Provides elseplane's themed surface container.
// Used by canvas editors, floating controls, and tool option panels.

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/glass_surface.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Widgets ----------

enum SurfaceKind { panel, menu, dialog }

class Surface extends StatelessWidget {
  // ---------- Construction ----------

  const Surface({
    required this.child,
    this.raised = true,
    this.blurEnabled = true,
    this.kind = SurfaceKind.panel,
    super.key,
  });

  final Widget child;
  final bool raised;
  final bool blurEnabled;
  final SurfaceKind kind;

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    final radius = kind == SurfaceKind.menu ? BGeo.radiusMedium : BGeo.radiusLarge;
    if (theme.surfaceStyle == SurfaceStyle.glass) {
      return GlassSurface(borderRadius: radius, blurEnabled: blurEnabled, child: child);
    }
    return Material(
      // Material would fade its edge and shadow into a new theme.
      animationDuration: Duration.zero,
      color: raised ? colors.raised : colors.surface,
      elevation: kind == SurfaceKind.panel ? BGeo.elevationLow : BGeo.elevationMedium,
      shadowColor: colors.shadow,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
