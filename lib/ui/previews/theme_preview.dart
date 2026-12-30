// Previews every color role, text style and fixed size of the app theme.
// Also provides the shared app theme for component previews.

import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Preview theme ----------

PreviewThemeData previewTheme() => const _AppPreviewTheme(SurfaceStyle.glass);

/// Draws a preview in [theme], or without one in the Starless theme of the preview's brightness.
final class _AppPreviewTheme extends PreviewThemeData {
  const _AppPreviewTheme(this.surfaceStyle, [this.theme]);

  final SurfaceStyle surfaceStyle;
  final ThemeDefinition? theme;

  @override
  Widget apply(BuildContext context, Widget child) => Theme(
    data: buildThemeData(
      theme ?? (MediaQuery.platformBrightnessOf(context) == Brightness.dark ? starlessDark : starlessLight),
      surfaceStyle,
    ),
    child: child,
  );
}

/// Previews a widget in every theme, with Glass and with Solid.
final class PreviewInEveryTheme extends MultiPreview {
  const PreviewInEveryTheme(this.name, {required this.size});

  final String name;
  final Size size;

  @override
  List<Preview> get previews => [
    for (final theme in themes)
      for (final style in SurfaceStyle.values)
        Preview(
          name: '$name, ${theme.name}, ${style.name}',
          size: size,
          theme: () => _AppPreviewTheme(style, theme),
          brightness: theme.brightness,
        ),
  ];
}

// ---------- Theme preview ----------

@PreviewInEveryTheme('Theme', size: Size(1100, 1500))
Widget themePreview() => const _ThemePreview();

class _ThemePreview extends StatelessWidget {
  const _ThemePreview();

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return Material(
      color: theme.colors.canvas,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(BSpacing.dialog),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: BSpacing.group,
          children: [
            for (final (title, content) in [
              ('Colors', _Colors(theme)),
              ('States on a surface', _States(theme)),
              ('Canvas presets', _CanvasPresets(theme)),
              ('Syntax', _Syntax(theme)),
              ('Text', _TextStyles(theme)),
              ('Sizes', _Sizes(theme)),
            ]) ...[
              Text(title, style: theme.typo.heading),
              content,
            ],
          ],
        ),
      ),
    );
  }
}

// ---------- Colors ----------

class _Colors extends StatelessWidget {
  const _Colors(this.theme);

  final BTheme theme;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    return Wrap(
      spacing: BSpacing.panel,
      runSpacing: BSpacing.panel,
      children: [
        for (final (label, color) in [
          ('canvas', colors.canvas),
          ('grid', colors.grid),
          ('surface', colors.surface),
          ('raised', colors.raised),
          ('inset', colors.inset),
          ('backdrop', colors.backdrop),
          ('text', colors.text),
          ('strong', colors.strong),
          ('secondary', colors.secondary),
          ('disabled', colors.disabled),
          ('divider', colors.divider),
          ('control', colors.control),
          ('controlHover', colors.controlHover),
          ('controlPressed', colors.controlPressed),
          ('field', colors.field),
          ('accent', colors.accent),
          ('indicator', colors.indicator),
          ('action', colors.action),
          ('onAction', colors.onAction),
          ('danger', colors.danger),
          ('dangerFill', colors.dangerFill),
          ('onDanger', colors.onDanger),
          ('hover', colors.hover),
          ('pressed', colors.pressed),
          ('current', colors.current),
          ('currentHover', colors.currentHover),
          ('selection', colors.selection),
          ('dropTarget', colors.dropTarget),
          ('glassTint', colors.glassTint),
          ('glassEdge', colors.glassEdge),
          ('shadow', colors.shadow),
        ])
          SizedBox(
            width: 108,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BGeo.radiusMedium,
                    border: Border.all(color: colors.divider),
                  ),
                ),
                const SizedBox(height: BSpacing.tight),
                Text(label, style: theme.typo.caption),
                Text(_hex(color), style: theme.typo.caption.copyWith(color: colors.secondary)),
              ],
            ),
          ),
      ],
    );
  }

  String _hex(Color color) {
    final argb = color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();
    return argb.startsWith('FF') ? '#${argb.substring(2)}' : '#$argb';
  }
}

class _States extends StatelessWidget {
  const _States(this.theme);

  final BTheme theme;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    Widget row(String label, {Color? fill, Color? color, Border? border}) => Container(
      height: BSizes.controlMedium,
      padding: const EdgeInsets.symmetric(horizontal: BSpacing.panel),
      decoration: BoxDecoration(color: fill, borderRadius: BGeo.radiusSmall, border: border),
      child: Center(
        widthFactor: 1,
        child: Text(label, style: theme.typo.body.copyWith(color: color)),
      ),
    );
    return Surface(
      child: Padding(
        padding: const EdgeInsets.all(BSpacing.panel),
        child: Wrap(
          spacing: BSpacing.related,
          runSpacing: BSpacing.related,
          children: [
            row('Rest'),
            row('Hover', fill: colors.hover, color: colors.strong),
            row('Pressed', fill: colors.pressed, color: colors.strong),
            row('Current', fill: colors.current, color: colors.strong),
            row('Current and hovered', fill: colors.currentHover, color: colors.strong),
            row('Keyboard focus', border: Border.all(color: colors.indicator, width: 2)),
            row('Disabled', color: colors.disabled),
            row('Danger', color: colors.danger),
            row('Action', fill: colors.action, color: colors.onAction),
            row('Danger button', fill: colors.dangerFill, color: colors.onDanger),
            row('Selected text', fill: colors.selection),
            row('Drop target', fill: colors.dropTarget),
          ],
        ),
      ),
    );
  }
}

class _CanvasPresets extends StatelessWidget {
  const _CanvasPresets(this.theme);

  final BTheme theme;

  @override
  Widget build(BuildContext context) {
    final BColors(:strong, canvasPalette: palette) = theme.colors;
    return Wrap(
      spacing: BSpacing.group,
      children: [
        for (final (label, color) in [
          ('Default', strong),
          ('Gray', palette.gray),
          ('Red', palette.red),
          ('Orange', palette.orange),
          ('Yellow', palette.yellow),
          ('Green', palette.green),
          ('Blue', palette.blue),
          ('Purple', palette.purple),
          ('Pink', palette.pink),
        ])
          Text(label, style: theme.typo.body.copyWith(color: color)),
      ],
    );
  }
}

class _Syntax extends StatelessWidget {
  const _Syntax(this.theme);

  final BTheme theme;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(BSpacing.panel),
    color: theme.colors.inset,
    child: Wrap(
      spacing: BSpacing.group,
      children: [
        Text('text', style: theme.typo.code),
        // Highlighter scopes, one for each named color.
        for (final scope in ['comment', 'keyword', 'name', 'literal', 'string', 'number', 'title', 'built_in'])
          Text(scope, style: theme.typo.code.merge(theme.syntaxTheme[scope])),
      ],
    ),
  );
}

// ---------- Text ----------

class _TextStyles extends StatelessWidget {
  const _TextStyles(this.theme);

  final BTheme theme;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: BSpacing.related,
    children: [
      for (final (label, style) in [
        ('caption', theme.typo.caption),
        ('body', theme.typo.body),
        ('label', theme.typo.label),
        ('heading', theme.typo.heading),
        ('code', theme.typo.code),
      ])
        Text('$label · The quick brown fox jumps over the lazy dog', style: style),
    ],
  );
}

// ---------- Sizes ----------

class _Sizes extends StatelessWidget {
  const _Sizes(this.theme);

  final BTheme theme;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    Widget named(String label, Widget sample) => Column(
      mainAxisSize: MainAxisSize.min,
      spacing: BSpacing.tight,
      children: [
        sample,
        Text(label, style: theme.typo.caption),
      ],
    );
    Widget box(double width, double height, [BorderRadius? corners]) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: corners,
        border: Border.all(color: colors.divider),
      ),
    );
    return Wrap(
      spacing: BSpacing.group,
      runSpacing: BSpacing.group,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        for (final (label, value) in [
          ('tight', BSpacing.tight),
          ('related', BSpacing.related),
          ('panel', BSpacing.panel),
          ('group', BSpacing.group),
          ('dialog', BSpacing.dialog),
        ])
          named(
            '$label ${value.round()}',
            ColoredBox(
              color: colors.accent,
              child: SizedBox(width: value, height: 24),
            ),
          ),
        for (final (label, corners) in [
          ('radiusSmall', BGeo.radiusSmall),
          ('radiusMedium', BGeo.radiusMedium),
          ('radiusLarge', BGeo.radiusLarge),
        ])
          named('$label ${corners.topLeft.x.round()}', box(48, 48, corners)),
        for (final (label, height) in [
          ('controlSmall', BSizes.controlSmall),
          ('controlMedium', BSizes.controlMedium),
          ('controlLarge', BSizes.controlLarge),
        ])
          named('$label ${height.round()}', box(96, height, BGeo.radiusMedium)),
        for (final (label, size) in [
          ('iconSmall', BSizes.iconSmall),
          ('iconMedium', BSizes.iconMedium),
        ])
          named('$label ${size.round()}', Icon(LucideIcons.pencil, size: size)),
        for (final (label, duration) in [
          ('quick', BMotion.quick),
          ('reveal', BMotion.reveal),
          ('dismiss', BMotion.dismiss),
        ])
          Text('$label ${duration.inMilliseconds} ms', style: theme.typo.caption),
      ],
    );
  }
}
