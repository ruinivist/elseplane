// Verifies browser settings and appearance defaults, including unreadable preferences.

@TestOn('browser')
library;

import 'package:elseplane/app/app.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_web/shared_preferences_web.dart';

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

  testWidgets('new users start dark and glass', (tester) async {
    final preferences = SharedPreferencesAsync();
    expect(await loadThemeMode(preferences), ThemeMode.dark);
    expect(await loadSurfaceStyle(preferences), SurfaceStyle.glass);
    await preferences.setString(themePreferenceKey, 'unknown');
    await preferences.setString(surfaceStylePreferenceKey, 'unknown');
    expect(await loadThemeMode(preferences), ThemeMode.dark);
    expect(await loadSurfaceStyle(preferences), SurfaceStyle.glass);
    final unavailable = _FailingPreferences();
    expect(await loadThemeMode(unavailable), ThemeMode.dark);
    expect(await loadSurfaceStyle(unavailable), SurfaceStyle.glass);
    await tester.pumpWidget(ElseplaneApp(libraryStore: TestLibraryStore()));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(CanvasPage));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(BTheme.of(context).surfaceStyle, SurfaceStyle.glass);
  });
}

// ---------- Helpers ----------

class _FailingPreferences extends SharedPreferencesAsync {
  @override
  Future<String?> getString(String key) async => throw StateError('Storage unavailable');
}
