// Provides elseplane's themed surface container.
// Used by canvas editors, floating controls, menus, dialogs, and tool option panels.

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/glass_surface.dart';
import 'package:material_ui/material_ui.dart';

class Surface extends StatelessWidget {
  const Surface({required this.child, this.blurEnabled = true, this.menu = false, super.key});

  final Widget child;
  final bool blurEnabled;

  /// Gives a menu its smaller corners.
  final bool menu;

  @override
  Widget build(BuildContext context) => GlassSurface(
    borderRadius: menu ? BGeo.radiusMedium : BGeo.radiusLarge,
    blurEnabled: blurEnabled,
    child: child,
  );
}
