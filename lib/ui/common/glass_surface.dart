// Owns the themed glass fill, blur, outline, clipping, and shadow.
// Used by app surfaces and independently styled canvas blocks.

import 'dart:ui' as ui;

import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Glass surface ----------

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    this.blurEnabled = true,
    this.borderRadius,
    this.clipper,
    super.key,
  });

  final Widget child;
  final bool blurEnabled;
  final BorderRadius? borderRadius;
  final CustomClipper<Path>? clipper;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final radius = borderRadius ?? BGeo.radiusLarge;
    // One clip cuts the blur and fill, and the edge is painted over it. Clipping a curve twice fades its corners.
    final surface = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: theme.colors.glassEdge),
      ),
      child: ClipRRect(
        borderRadius: radius,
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
        borderRadius: radius,
        boxShadow: const [BGeo.glassShadow],
      ),
      child: clipper == null ? surface : ClipPath(clipper: clipper, child: surface),
    );
  }
}
