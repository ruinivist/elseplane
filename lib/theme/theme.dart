// Defines the color roles and text styles that widgets read through BTheme.
// Built from a ThemeDefinition and used by every themed widget.

import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:material_ui/material_ui.dart';

export 'package:elseplane/theme/sizes.dart';

enum SurfaceStyle { solid, glass }

// ---------- Color roles ----------

/// Colors named by purpose. docs/arch/theme.md says when to use each one.
@immutable
class BColors {
  BColors(this._theme, this._surfaceStyle);

  final ThemeDefinition _theme;
  final SurfaceStyle _surfaceStyle;

  bool get _dark => _theme.brightness == Brightness.dark;

  // ---------- Backgrounds ----------

  late final Color canvas = _theme.canvas;
  late final Color grid = _theme.grid ?? _mix(canvas, text, 0.12);
  late final Color surface = _theme.surface;
  late final Color raised = _theme.raised ?? _mix(surface, text, 0.04);
  late final Color inset = _theme.inset ?? _mix(surface, canvas, 0.5);
  late final Color backdrop = _theme.backdrop ?? (_dark ? Colors.black.withAlpha(128) : text.withAlpha(82));

  // ---------- Text and lines ----------

  late final Color text = _theme.text;
  late final Color strong = _theme.strong ?? text;
  late final Color secondary = _theme.secondary;
  late final Color disabled = _theme.disabled ?? text.withValues(alpha: 0.6);
  late final Color divider = _theme.divider ?? _mix(surface, text, 0.16);

  // ---------- Canvas drawings ----------

  late final CanvasPalette canvasPalette = _theme.canvasPalette ?? (_dark ? CanvasPalette.dark : CanvasPalette.light);

  // ---------- Emphasis ----------

  late final Color accent = _theme.accent;
  late final Color indicator = _theme.indicator ?? accent;
  late final Color action = _theme.action ?? accent;
  late final Color onAction = _theme.onAction ?? readableOn(action);
  late final Color danger = _theme.danger;
  late final Color dangerFill = _theme.dangerFill ?? danger;
  late final Color onDanger = _theme.onDanger ?? readableOn(dangerFill);

  // ---------- Controls ----------

  // See-through, so a button stands out from whatever it sits on.
  late final Color control = text.withValues(alpha: _dark ? 0.10 : 0.06);
  late final Color controlHover = text.withValues(alpha: _dark ? 0.18 : 0.115);
  late final Color controlPressed = text.withValues(alpha: _dark ? 0.26 : 0.17);
  late final Color field = _mix(canvas, surface, 0.2);

  // ---------- States ----------

  // See-through, so a state looks right on every background. Paint each one once.
  late final Color hover = _onGlass(_theme.hover) ?? _hoverMix;
  late final Color pressed = _onGlass(_theme.pressed) ?? accent.withValues(alpha: _dark ? 0.24 : 0.16);
  late final Color current = _onGlass(_theme.current) ?? hover;
  late final Color currentHover = _onGlass(_theme.currentHover) ?? pressed;
  late final Color selection = _theme.selection ?? accent.withValues(alpha: 0.22);
  late final Color dropTarget = _theme.dropTarget ?? _hoverMix;

  Color get _hoverMix => accent.withValues(alpha: _dark ? 0.16 : 0.1);

  Color? _onGlass(Color? override) => _surfaceStyle == SurfaceStyle.glass ? override : null;

  // ---------- Surface ----------

  late final Color glassTint = _theme.glassTint ?? surface.withAlpha(_dark ? 153 : 122);
  late final Color glassEdge = _theme.glassEdge ?? (_dark ? strong.withAlpha(41) : Colors.white.withAlpha(184));
  late final Color shadow = _theme.shadow ?? Colors.black.withAlpha(_dark ? 128 : 31);

  /// Opaque fill matching [glassTint] over [canvas] for surfaces that skip live blur.
  late final Color simulatedGlass = Color.alphaBlend(glassTint, canvas);

  Color glassFill({required bool blurEnabled}) => blurEnabled ? glassTint : simulatedGlass;
}

/// Black or white, whichever reads better on an opaque [fill].
Color readableOn(Color fill) =>
    contrastRatio(Colors.black, fill) > contrastRatio(Colors.white, fill) ? Colors.black : Colors.white;

/// WCAG contrast of two opaque colors, from 1 to 21.
double contrastRatio(Color a, Color b) {
  final first = a.computeLuminance() + 0.05;
  final second = b.computeLuminance() + 0.05;
  return first > second ? first / second : second / first;
}

Color _mix(Color base, Color added, double strength) => Color(Color.lerp(base, added, strength)!.toARGB32());

// ---------- Text styles ----------

/// Text styles for the app itself. Text on the canvas uses the font the user chose.
@immutable
class BTypo {
  BTypo(BColors colors)
    : caption = _style(12, 16, FontWeight.w400, colors.text),
      body = _style(13, 18, FontWeight.w400, colors.text),
      label = _style(13, 18, FontWeight.w600, colors.strong),
      heading = _style(20, 26, FontWeight.w600, colors.strong),
      code = _style(14, 19.6, FontWeight.w400, colors.text);

  static TextStyle _style(double size, double line, FontWeight weight, Color color) => TextStyle(
    fontFamily: defaultFontFamily,
    fontSize: size,
    height: line / size,
    fontWeight: weight,
    color: color,
  );

  final TextStyle caption;
  final TextStyle body;
  final TextStyle label;
  final TextStyle heading;
  final TextStyle code;
}

// ---------- Theme ----------

/// Carries the roles and text styles in Material's theme. Create one with buildThemeData.
@immutable
class BTheme extends ThemeExtension<BTheme> {
  BTheme(ThemeDefinition theme, this.surfaceStyle)
    : colors = BColors(theme, surfaceStyle),
      syntaxTheme = theme.syntax.styles;

  final BColors colors;
  late final BTypo typo = BTypo(colors);
  final Map<String, TextStyle> syntaxTheme;
  final SurfaceStyle surfaceStyle;

  static BTheme of(BuildContext context) {
    final theme = Theme.of(context).extension<BTheme>();
    if (theme == null) {
      throw FlutterError(
        'BTheme.of() called without a BTheme extension in the nearest Theme.',
      );
    }
    return theme;
  }

  // Flutter requires both methods. Themes are never edited in place, and they switch instantly.
  @override
  BTheme copyWith() => this;

  @override
  BTheme lerp(covariant BTheme? other, double t) => t < 0.5 ? this : other ?? this;
}
