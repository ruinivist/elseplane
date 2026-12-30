// Turns a theme and a surface style into Flutter's ThemeData.
// Used by the app shell and previews. Shared control styles live here.

import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Theme data ----------

ThemeData buildThemeData(ThemeDefinition definition, SurfaceStyle surfaceStyle) {
  final theme = BTheme(definition, surfaceStyle);
  final BTheme(:colors, :typo) = theme;
  final actionStyle = _actionButtonStyle(theme);
  final textActionStyle = actionStyle.copyWith(
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 6)),
  );
  const emphasizedMinimumSize = WidgetStatePropertyAll(Size(0, BSizes.controlMedium));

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
      titleLarge: typo.label.copyWith(fontSize: 14),
      titleMedium: typo.label,
      titleSmall: typo.label,
      bodyLarge: typo.body.copyWith(fontSize: 14),
      bodyMedium: typo.body,
      bodySmall: typo.caption,
      labelLarge: typo.label,
      labelMedium: typo.label,
      labelSmall: typo.label,
    ),
    iconTheme: IconThemeData(color: colors.secondary, size: BSizes.iconMedium),
    textButtonTheme: TextButtonThemeData(style: textActionStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: textActionStyle.copyWith(
        minimumSize: emphasizedMinimumSize,
        side: WidgetStatePropertyAll(BorderSide(color: colors.controlBorder)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: textActionStyle.copyWith(
        minimumSize: emphasizedMinimumSize,
        elevation: const WidgetStatePropertyAll(0),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? colors.disabled : colors.onAction,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? colors.inset : colors.action,
        ),
        overlayColor: FilledButton.styleFrom(foregroundColor: colors.onAction).overlayColor,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: actionStyle.copyWith(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? colors.secondary.withValues(alpha: 0.38) : colors.secondary,
        ),
        iconSize: const WidgetStatePropertyAll(BSizes.iconMedium),
        minimumSize: const WidgetStatePropertyAll(Size.square(BSizes.controlLarge)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      ),
    ),
    dividerTheme: DividerThemeData(color: colors.divider, thickness: 1),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: colors.accent,
      selectionColor: colors.selection,
      selectionHandleColor: colors.accent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: TextStyle(color: colors.disabled),
    ),
    focusColor: colors.indicator,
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

// Covers Material widgets that no component theme styles. Markdown quotes use the highest container.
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
  errorContainer: colors.dangerFill,
  onErrorContainer: colors.onDanger,
  surface: colors.surface,
  onSurface: colors.text,
  surfaceContainer: colors.inset,
  surfaceContainerHigh: colors.raised,
  surfaceContainerHighest: colors.pressed,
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

// ---------- Buttons ----------

// Shared action states; feature widgets only add their own layout or selection.
ButtonStyle _actionButtonStyle(BTheme theme) => ButtonStyle(
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled) ? theme.colors.disabled : theme.colors.text,
  ),
  backgroundColor: WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.disabled)) return Colors.transparent;
    if (states.contains(WidgetState.pressed)) return theme.colors.pressed;
    if (states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)) {
      return theme.colors.hover;
    }
    return Colors.transparent;
  }),
  overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BGeo.radiusMedium)),
  textStyle: WidgetStatePropertyAll(theme.typo.body),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);
