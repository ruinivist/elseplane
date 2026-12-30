// Defines what a theme file sets: its main colors, optional overrides and syntax colors.
// Used by concrete themes, and by BColors, which calculates everything left out.

import 'package:material_ui/material_ui.dart';

// ---------- Theme ----------

/// Overrides are optional, because BColors calculates a default for each one.
@immutable
class ThemeDefinition {
  const ThemeDefinition({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.text,
    required this.secondary,
    required this.controlBorder,
    required this.accent,
    required this.action,
    required this.danger,
    required this.syntax,
    this.grid,
    this.raised,
    this.inset,
    this.backdrop,
    this.strong,
    this.disabled,
    this.divider,
    this.indicator,
    this.onAction,
    this.dangerFill,
    this.onDanger,
    this.selection,
    this.dropTarget,
    this.glassTint,
    this.glassEdge,
    this.shadow,
    this.hover,
    this.pressed,
    this.current,
    this.currentHover,
  });

  /// Picks the strength of calculated colors. Widgets never read it.
  final Brightness brightness;

  // ---------- Main colors ----------

  final Color canvas;
  final Color surface;
  final Color text;
  final Color secondary;
  final Color controlBorder;
  final Color accent;
  final Color action;
  final Color danger;
  final SyntaxColors syntax;

  // ---------- Overrides ----------

  final Color? grid;
  final Color? raised;
  final Color? inset;
  final Color? backdrop;
  final Color? strong;
  final Color? disabled;
  final Color? divider;
  final Color? indicator;
  final Color? onAction;
  final Color? dangerFill;
  final Color? onDanger;
  final Color? selection;
  final Color? dropTarget;
  final Color? glassTint;
  final Color? glassEdge;
  final Color? shadow;

  // Glass only. Solid panels are lighter, so a color picked for Glass can vanish on them.
  final Color? hover;
  final Color? pressed;
  final Color? current;
  final Color? currentHover;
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
