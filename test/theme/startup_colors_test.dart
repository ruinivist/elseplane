// Verifies that the files shown before Dart starts agree with the themes in lib/theme.
// The web page, the installed web app and the Linux window each hold a copy, because they cannot read Dart.

import 'dart:convert';
import 'dart:io';

import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Tests ----------

void main() {
  test('the web loader knows every theme and reads the saved one', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains("localStorage.getItem('$themePreferenceKey')"));
    for (final theme in themes) {
      final selector = theme == defaultTheme ? ':root' : ':root[data-theme="${theme.id}"]';
      final rule = RegExp('${RegExp.escape(selector)} \\{([^}]*)\\}').firstMatch(html)?.group(1);
      expect(rule, isNotNull, reason: 'web/index.html has no colors for ${theme.name}');
      expect(rule, contains('color-scheme: ${theme.brightness.name};'), reason: theme.name);
      expect(rule, contains('--canvas: ${_hex(theme.canvas)};'), reason: theme.name);
      expect(rule, contains('--secondary: ${_hex(theme.secondary)};'), reason: theme.name);
      final logo = File(theme.logoAsset).readAsStringSync();
      final tile = RegExp(r'<rect\b[^>]*\bfill="([^"]+)"').firstMatch(logo)?.group(1)?.toLowerCase();
      final stroke = RegExp(r'<path\b[^>]*\bstroke="([^"]+)"').firstMatch(logo)?.group(1)?.toLowerCase();
      expect(tile, isNotNull, reason: '${theme.logoAsset} has no <rect fill>');
      expect(stroke, isNotNull, reason: '${theme.logoAsset} has no <path stroke>');
      expect(rule, contains('--logo-tile: $tile;'), reason: theme.name);
      expect(rule, contains('--logo-stroke: $stroke;'), reason: theme.name);
    }
  });

  test('the installed app and the Linux window open in the default canvas color', () {
    final canvas = _hex(defaultTheme.canvas);
    final manifest = jsonDecode(File('web/manifest.json').readAsStringSync()) as Map<String, dynamic>;
    for (final key in ['background_color', 'theme_color']) {
      expect((manifest[key] as String).toLowerCase(), canvas, reason: key);
    }
    expect(
      File('linux/runner/my_application.cc').readAsStringSync(),
      contains('gdk_rgba_parse(&background_color, "$canvas")'),
    );
  });
}

String _hex(Color color) => '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
