// Verifies that text, markers and focus outlines stay readable in every built-in theme.
// Checks each color against what is painted behind it, including state colors.

import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Tests ----------

void main() {
  for (final (name, definition) in [('Starless Dark', starlessDark), ('Starless Light', starlessLight)]) {
    for (final style in SurfaceStyle.values) {
      test('$name keeps text, markers and focus readable with ${style.name} surfaces', () {
        final colors = BTheme(definition, style).colors;
        final panel = style == SurfaceStyle.glass ? colors.simulatedGlass : colors.raised;
        final backgrounds = {'canvas': colors.canvas, 'card': colors.surface, 'panel': panel};
        final states = {
          'hover': colors.hover,
          'pressed': colors.pressed,
          'current': colors.current,
          'currentHover': colors.currentHover,
        };
        final rows = {
          'panel': panel,
          for (final MapEntry(:key, :value) in states.entries) key: Color.alphaBlend(value, panel),
        };

        final failures = <String>[];
        void check(String pair, Color foreground, Color background, double minimum) {
          final contrast = _contrast(foreground, background);
          if (contrast < minimum) failures.add('$pair: ${contrast.toStringAsFixed(2)} is below $minimum');
        }

        for (final MapEntry(key: place, value: background) in backgrounds.entries) {
          check('text on $place', colors.text, background, 4.5);
          check('strong on $place', colors.strong, background, 4.5);
          check('secondary on $place', colors.secondary, background, 4.5);
          check('link on $place', colors.accent, background, 4.5);
          check('accent marker on $place', colors.accent, background, 3);
          check('indicator on $place', colors.indicator, background, 3);
          check('selected text on $place', colors.text, Color.alphaBlend(colors.selection, background), 4.5);
        }
        for (final MapEntry(key: place, value: background) in rows.entries) {
          check('text on $place row', colors.text, background, 4.5);
          check('strong on $place row', colors.strong, background, 4.5);
          check('icon on $place row', colors.secondary, background, 3);
          check('accent marker on $place row', colors.accent, background, 3);
          check('indicator on $place row', colors.indicator, background, 3);
        }
        check('error on a panel', colors.danger, panel, 4.5);
        check('quote and code on inset', colors.text, colors.inset, 4.5);
        check('tooltip', colors.surface, colors.text, 4.5);
        check('filled button', colors.onAction, colors.action, 4.5);
        check('filled danger button', colors.onDanger, colors.dangerFill, 4.5);
        expect(failures, isEmpty);
      });
    }
  }
}

// ---------- Contrast ----------

/// WCAG contrast ratio, from 1 to 21.
double _contrast(Color foreground, Color background) {
  final a = Color.alphaBlend(foreground, background).computeLuminance() + 0.05;
  final b = background.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}
