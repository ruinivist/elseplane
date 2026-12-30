// Defines the spacing, sizes, Delete icon, corners, depth and motion shared by every theme.
// Used by the app theme and by widgets that lay out or animate themselves.

import 'package:material_ui/material_ui.dart';

// ---------- Spacing ----------

abstract final class BSpacing {
  static const tight = 4.0; // Inside a group.
  static const related = 8.0; // Between related items.
  static const panel = 12.0; // Around the content of a panel.
  static const group = 16.0; // Between groups.
  static const dialog = 24.0; // At the top and sides of a dialog.
}

// ---------- Controls and icons ----------

abstract final class BSizes {
  /// Minimum control heights. Controls grow with large text.
  static const controlSmall = 32.0;
  static const controlMedium = 36.0;
  static const controlLarge = 40.0;

  static const iconSmall = 16.0;
  static const iconMedium = 18.0;

  static const compactIconButtonStyle = ButtonStyle(
    fixedSize: WidgetStatePropertyAll(Size.square(controlSmall)),
    minimumSize: WidgetStatePropertyAll(Size.zero),
  );
}

/// Every other icon comes from Lucide.
abstract final class BIcons {
  static const IconData delete = Icons.delete_outline;
}

// ---------- Corners and depth ----------

abstract final class BGeo {
  static const radiusSmall = BorderRadius.all(Radius.circular(4));
  static const radiusMedium = BorderRadius.all(Radius.circular(8));
  static const radiusLarge = BorderRadius.all(Radius.circular(10));

  static const elevationLow = 4.0;
  static const elevationMedium = 8.0;
  static const glassBlurSigma = 16.0;
  static const glassShadow = BoxShadow(color: Color(0x1f000000), blurRadius: 24, blurStyle: BlurStyle.outer);
}

// ---------- Motion ----------

abstract final class BMotion {
  static const quick = Duration(milliseconds: 150); // Small controls.
  static const reveal = Duration(milliseconds: 260); // Larger parts opening.
  static const dismiss = Duration(milliseconds: 180); // Larger parts closing.
}
