// Verifies that text, code, canvas presets, markers and focus outlines stay readable in every built-in theme.
// Checks each color against what is painted behind it, including state colors.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Tests ----------

void main() {
  for (final definition in themes) {
    for (final style in SurfaceStyle.values) {
      test('${definition.name} keeps text, markers and focus readable with ${style.name} surfaces', () {
        final theme = BTheme(definition, style);
        final colors = theme.colors;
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
          check('link on $place', colors.indicator, background, 4.5);
          check('accent marker on $place', colors.accent, background, 3);
          check('indicator on $place', colors.indicator, background, 3);
          check('selected text on $place', colors.text, Color.alphaBlend(colors.selection, background), 4.5);
        }
        for (final MapEntry(key: place, value: background) in rows.entries) {
          check('text on $place row', colors.text, background, 4.5);
          check('strong on $place row', colors.strong, background, 4.5);
          check('icon on $place row', colors.secondary, background, 3);
          check('danger on $place row', colors.danger, background, 4.5);
          check('accent marker on $place row', colors.accent, background, 3);
          check('indicator on $place row', colors.indicator, background, 3);
        }
        check('error on a card', colors.danger, colors.surface, 4.5);
        check('quote and code on inset', colors.text, colors.inset, 4.5);
        check('link in a quote', colors.indicator, colors.inset, 4.5);
        check('line number on inset', colors.secondary, colors.inset, 4.5);
        check('tooltip', colors.surface, colors.text, 4.5);
        final buttons = {
          'outlined button': controlStyle(theme, filled: true),
          'main button': filledStyle(theme),
          'danger button': filledStyle(theme, danger: true),
        };
        for (final MapEntry(key: name, value: button) in buttons.entries) {
          for (final states in [
            <WidgetState>{},
            {WidgetState.hovered},
            {WidgetState.pressed},
          ]) {
            final fill = Color.alphaBlend(button.backgroundColor!.resolve(states)!, panel);
            check('$name, $states', button.foregroundColor!.resolve(states)!, fill, 4.5);
          }
        }
        check('typed text in a field', colors.text, colors.field, 4.5);
        check('hint in a field', colors.secondary, colors.field, 4.5);
        check('switch thumb when on', colors.raised, colors.accent, 3);
        check('switch thumb when off', colors.secondary, Color.alphaBlend(colors.controlHover, panel), 3);

        for (final preset in CanvasPreset.values) {
          check('${preset.id} preset on canvas', preset.resolve(colors), colors.canvas, 4.5);
        }
        // Code sits on a card, on the simulated glass of a block, on the canvas, or in a Markdown fence.
        final codeBackgrounds = {
          'surface': colors.surface,
          'inset': colors.inset,
          'glass block': colors.simulatedGlass,
          'canvas': colors.canvas,
        };
        for (final MapEntry(key: place, value: background) in codeBackgrounds.entries) {
          for (final MapEntry(key: scope, value: TextStyle(:color)) in theme.syntaxTheme.entries) {
            if (color != null) check('$scope code on $place', color, background, 4.5);
          }
        }
        expect(failures, isEmpty);
      });
    }
  }
}

// ---------- Contrast ----------

double _contrast(Color foreground, Color background) =>
    contrastRatio(Color.alphaBlend(foreground, background), background);
