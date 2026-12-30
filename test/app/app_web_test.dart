// Verifies browser settings and appearance defaults, including unreadable preferences.

@TestOn('browser')
library;

import 'package:elseplane/app/app.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_web/shared_preferences_web.dart';
import 'package:web/web.dart' as web;

import '../canvas/test_helpers.dart';

// ---------- Tests ----------

void main() {
  setUp(() async {
    SharedPreferencesAsyncWeb.registerWith(null);
    await SharedPreferencesAsync().remove(themePreferenceKey);
    await SharedPreferencesAsync().remove(surfaceStylePreferenceKey);
  });
  tearDown(() async {
    await SharedPreferencesAsync().remove(themePreferenceKey);
    await SharedPreferencesAsync().remove(surfaceStylePreferenceKey);
  });

  testWidgets('hides GitHub actions when no API is configured', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    final settings = find.byKey(const ValueKey('settings-button'));
    await tester.ensureVisible(settings);
    await tester.pump();
    expect(settings.hitTestable(), findsOneWidget);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsOneWidget);
    expect(find.text('Sync'), findsNothing);
    expect(find.byKey(const ValueKey('github-connect')), findsNothing);
  });

  testWidgets('new users and unreadable settings get the default theme and Glass', (tester) async {
    final preferences = SharedPreferencesAsync();
    expect(await loadTheme(preferences), defaultTheme);
    expect(await loadSurfaceStyle(preferences), SurfaceStyle.glass);
    await preferences.setString(themePreferenceKey, 'unknown');
    await preferences.setString(surfaceStylePreferenceKey, 'unknown');
    expect(await loadTheme(preferences), defaultTheme);
    expect(await loadSurfaceStyle(preferences), SurfaceStyle.glass);
    web.window.localStorage.setItem(themePreferenceKey, 'not JSON');
    expect(await loadTheme(preferences), defaultTheme);
    final unavailable = _FailingPreferences();
    expect(await loadTheme(unavailable), defaultTheme);
    expect(await loadSurfaceStyle(unavailable), SurfaceStyle.glass);
    await tester.pumpWidget(ElseplaneApp(libraryStore: TestLibraryStore()));
    await tester.pumpAndSettle();
    final theme = BTheme.of(tester.element(find.byType(CanvasPage)));
    expect(theme.colors.canvas, defaultTheme.canvas);
    expect(theme.surfaceStyle, SurfaceStyle.glass);
  });

  testWidgets('a chosen theme recolors the page and is saved the way the web loader reads it', (tester) async {
    addTearDown(() => web.document.documentElement!.removeAttribute('data-theme'));
    await tester.pumpWidget(ElseplaneApp(libraryStore: TestLibraryStore(), preferences: SharedPreferencesAsync()));
    await tester.pumpAndSettle();
    await canvasProvided<AppearanceController?>(tester)!.setTheme(starlessLight);
    expect(web.document.documentElement!.getAttribute('data-theme'), starlessLight.id);
    // web/index.html parses this value as JSON.
    expect(web.window.localStorage.getItem(themePreferenceKey), '"${starlessLight.id}"');
    expect(await loadTheme(SharedPreferencesAsync()), starlessLight);
  });
}

// ---------- Helpers ----------

class _FailingPreferences extends SharedPreferencesAsync {
  @override
  Future<String?> getString(String key) async => throw StateError('Storage unavailable');
}
