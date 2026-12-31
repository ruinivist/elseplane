// Defines what a theme file sets: its main colors, optional overrides, syntax and canvas colors.
// Used by concrete themes, and by BColors, which calculates everything left out.

import 'package:material_ui/material_ui.dart';

// ---------- Theme ----------

/// Overrides are optional, because BColors calculates a default for each one.
@immutable
class ThemeDefinition {
  const ThemeDefinition({
    required this.id,
    required this.name,
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.text,
    required this.secondary,
    required this.accent,
    required this.danger,
    required this.glassOpacity,
    required this.syntax,
    this.canvasPalette,
    this.grid,
    this.raised,
    this.inset,
    this.backdrop,
    this.strong,
    this.disabled,
    this.divider,
    this.indicator,
    this.action,
    this.onAction,
    this.dangerFill,
    this.onDanger,
    this.selection,
    this.dropTarget,
    this.glassEdge,
    this.shadow,
    this.hover,
    this.pressed,
    this.current,
    this.currentHover,
    this.logoAsset = 'assets/brand/elseplane-logo.svg',
  });

  /// Saved as the chosen theme and matched by the web loader, so it never changes.
  final String id;

  /// Shown in Settings.
  final String name;

  /// Picks the strength of calculated colors. Widgets never read it.
  final Brightness brightness;

  // ---------- Main colors ----------

  final Color canvas;
  final Color surface;
  final Color text;
  final Color secondary;
  final Color accent;
  final Color danger;

  /// How solid Glass is, from 0 to 1. At 1 nothing behind it shows, and it skips the blur.
  final double glassOpacity;

  final SyntaxColors syntax;

  /// Null picks the shared palette for [brightness].
  final CanvasPalette? canvasPalette;

  /// Brand mark shown in Settings → About.
  final String logoAsset;

  // ---------- Overrides ----------

  final Color? grid;
  final Color? raised;
  final Color? inset;
  final Color? backdrop;
  final Color? strong;
  final Color? disabled;
  final Color? divider;
  final Color? indicator;
  final Color? action;
  final Color? onAction;
  final Color? dangerFill;
  final Color? onDanger;
  final Color? selection;
  final Color? dropTarget;
  final Color? glassEdge;
  final Color? shadow;
  final Color? hover;
  final Color? pressed;
  final Color? current;
  final Color? currentHover;
}

// ---------- Canvas ----------

/// Colors for the presets offered for drawings and text on the canvas.
/// The Default preset is not here, because it always follows the theme's strong text.
@immutable
class CanvasPalette {
  const CanvasPalette({
    required this.gray,
    required this.red,
    required this.orange,
    required this.yellow,
    required this.green,
    required this.blue,
    required this.purple,
    required this.pink,
  });

  static const dark = CanvasPalette(
    gray: Color(0xffb5aba3),
    red: Color(0xffff9088),
    orange: Color(0xffffa75e),
    yellow: Color(0xfff4d564),
    green: Color(0xff80c580),
    blue: Color(0xff80afff),
    purple: Color(0xffbea4ff),
    pink: Color(0xfff590ca),
  );

  static const light = CanvasPalette(
    gray: Color(0xff615851),
    red: Color(0xffa52832),
    orange: Color(0xff974400),
    yellow: Color(0xff715600),
    green: Color(0xff286332),
    blue: Color(0xff2853a0),
    purple: Color(0xff643ba4),
    pink: Color(0xff993366),
  );

  final Color gray;
  final Color red;
  final Color orange;
  final Color yellow;
  final Color green;
  final Color blue;
  final Color purple;
  final Color pink;
}

// ---------- Syntax ----------

/// Colors for highlighted code. Each one covers a group of related highlighter scopes.
/// Code outside every group uses the theme's text color.
@immutable
class SyntaxColors {
  const SyntaxColors({
    required this.comment,
    required this.keyword,
    required this.tag,
    required this.literal,
    required this.string,
    required this.number,
    required this.title,
    required this.type,
  });

  final Color comment;
  final Color keyword;
  final Color tag;
  final Color literal;
  final Color string;
  final Color number;
  final Color title;
  final Color type;

  /// Styles by highlighter scope, as the code editor and Markdown previews expect them.
  Map<String, TextStyle> get styles => {
    for (final scope in const ['comment', 'quote']) scope: TextStyle(color: comment, fontStyle: FontStyle.italic),
    for (final scope in const ['doctag', 'keyword', 'formula']) scope: TextStyle(color: keyword),
    for (final scope in const ['section', 'name', 'selector-tag', 'deletion', 'subst']) scope: TextStyle(color: tag),
    'literal': TextStyle(color: literal),
    for (final scope in const ['string', 'regexp', 'addition', 'attribute', 'meta-string'])
      scope: TextStyle(color: string),
    for (final scope in const [
      'attr',
      'variable',
      'template-variable',
      'type',
      'selector-class',
      'selector-attr',
      'selector-pseudo',
      'number',
    ])
      scope: TextStyle(color: number),
    for (final scope in const ['symbol', 'bullet', 'link', 'meta', 'selector-id', 'title'])
      scope: TextStyle(color: title),
    for (final scope in const ['built_in', 'title.class_', 'class-title']) scope: TextStyle(color: type),
    'emphasis': const TextStyle(fontStyle: FontStyle.italic),
    'strong': const TextStyle(fontWeight: FontWeight.bold),
  };
}
