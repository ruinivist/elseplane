// Turns a theme and a surface style into Flutter's ThemeData.
// Used by the app shell and previews. control_style.dart draws the states of controls.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Theme data ----------

ThemeData buildThemeData(ThemeDefinition definition, SurfaceStyle surfaceStyle) {
  final theme = BTheme(definition, surfaceStyle);
  final BTheme(:colors, :typo) = theme;
  ButtonStyle button(ButtonStyle style) => style.copyWith(
    textStyle: WidgetStatePropertyAll(typo.label),
    minimumSize: const WidgetStatePropertyAll(Size(0, BSizes.controlMedium)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 6)),
    elevation: const WidgetStatePropertyAll(0),
  );

  return ThemeData(
    fontFamily: defaultFontFamily,
    colorScheme: _colorScheme(colors, definition.brightness),
    scaffoldBackgroundColor: colors.canvas,
    extensions: [theme],
    textTheme: TextTheme(
      displayLarge: typo.heading,
      displayMedium: typo.heading,
      displaySmall: typo.heading,
      headlineLarge: typo.heading,
      headlineMedium: typo.heading,
      headlineSmall: typo.heading,
      titleLarge: typo.label,
      titleMedium: typo.label,
      titleSmall: typo.label,
      bodyLarge: typo.body,
      bodyMedium: typo.body,
      bodySmall: typo.caption,
      labelLarge: typo.label,
      labelMedium: typo.label,
      labelSmall: typo.label,
    ),
    iconTheme: IconThemeData(color: colors.secondary, size: BSizes.iconMedium),
    // Desktop would otherwise shrink every control.
    visualDensity: VisualDensity.standard,
    textButtonTheme: TextButtonThemeData(style: button(controlStyle(theme))),
    menuButtonTheme: MenuButtonThemeData(style: rowStyle(theme)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button(controlStyle(theme)).copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(color: states.contains(WidgetState.disabled) ? colors.divider : colors.controlBorder),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: button(filledStyle(theme))),
    iconButtonTheme: IconButtonThemeData(
      style: controlStyle(theme).copyWith(
        iconSize: const WidgetStatePropertyAll(BSizes.iconMedium),
        minimumSize: const WidgetStatePropertyAll(Size.square(BSizes.controlLarge)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      ),
    ),
    dividerColor: colors.divider,
    // Material draws the thumb much fainter in light themes than in dark ones.
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        final active = states.contains(WidgetState.hovered) || states.contains(WidgetState.dragged);
        return colors.text.withValues(alpha: active ? 0.65 : 0.3);
      }),
    ),
    dividerTheme: DividerThemeData(color: colors.divider, thickness: 1),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: colors.accent,
      selectionColor: colors.selection,
      selectionHandleColor: colors.accent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: colors.surface,
      hoverColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(horizontal: BSpacing.panel, vertical: 9),
      hintStyle: WidgetStateTextStyle.resolveWith(
        (states) =>
            typo.body.copyWith(color: states.contains(WidgetState.disabled) ? colors.disabled : colors.secondary),
      ),
      errorStyle: typo.body.copyWith(color: colors.danger),
      border: WidgetStateInputBorder.resolveWith((states) {
        final focused = states.contains(WidgetState.focused);
        final color = states.contains(WidgetState.error)
            ? colors.danger
            : focused
            ? colors.indicator
            : states.contains(WidgetState.disabled)
            ? colors.divider
            : states.contains(WidgetState.hovered)
            ? colors.secondary
            : colors.controlBorder;
        return OutlineInputBorder(
          borderRadius: BGeo.radiusMedium,
          gapPadding: 0, // Otherwise it widens the padding.
          borderSide: BorderSide(color: color, width: focused ? 2 : 1),
        );
      }),
    ),
    focusColor: Colors.transparent,
    hoverColor: colors.hover,
    splashColor: colors.pressed,
    splashFactory: NoSplash.splashFactory,
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: colors.text, borderRadius: BGeo.radiusSmall),
      textStyle: typo.caption.copyWith(color: colors.surface),
    ),
  );
}

// ---------- Material colors ----------

// Covers Material widgets that no component theme styles.
ColorScheme _colorScheme(BColors colors, Brightness brightness) => ColorScheme(
  brightness: brightness,
  primary: colors.accent,
  onPrimary: readableOn(colors.accent),
  secondary: colors.accent,
  onSecondary: readableOn(colors.accent),
  secondaryContainer: colors.current,
  onSecondaryContainer: colors.text,
  error: colors.danger,
  onError: readableOn(colors.danger),
  errorContainer: colors.surface,
  onErrorContainer: colors.danger,
  surface: colors.surface,
  onSurface: colors.text,
  surfaceContainer: colors.inset,
  surfaceContainerHigh: colors.raised,
  surfaceContainerHighest: colors.inset,
  onSurfaceVariant: colors.secondary,
  outline: colors.controlBorder,
  outlineVariant: colors.divider,
  shadow: colors.shadow,
  scrim: colors.backdrop,
  inverseSurface: colors.text,
  onInverseSurface: colors.surface,
  inversePrimary: colors.indicator,
  surfaceTint: Colors.transparent,
);
