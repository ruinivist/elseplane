// Owns the themed Glass fill, blur, edge, clipping and shadow.
// Used by floating controls, panels, menus, dialogs and canvas blocks.

import 'dart:ui' as ui;

import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class Surface extends StatelessWidget {
  const Surface({
    required this.child,
    this.blurEnabled = true,
    this.borderRadius = BGeo.radiusLarge,
    this.clipper,
    super.key,
  });

  final Widget child;
  final bool blurEnabled;
  final BorderRadius borderRadius;
  final CustomClipper<Path>? clipper;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    // One clip cuts the blur and fill, and the edge is painted over it. Clipping a curve twice fades its corners.
    final surface = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: theme.colors.glassEdge),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          enabled: blurEnabled && theme.colors.glassTint.a < 1,
          filter: ui.ImageFilter.blur(sigmaX: BGeo.glassBlurSigma, sigmaY: BGeo.glassBlurSigma),
          child: Material(
            // Material would fade its fill into a new theme.
            animationDuration: Duration.zero,
            color: theme.colors.glassFill(blurEnabled: blurEnabled),
            child: child,
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: const [BGeo.glassShadow],
      ),
      child: clipper == null ? surface : ClipPath(clipper: clipper, child: surface),
    );
  }
}
