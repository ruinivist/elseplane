import 'dart:async';

import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../support/preferences_fixture.dart';

void main() {
  test('choices apply at once and are saved in the order they were made', () async {
    final firstSave = Completer<void>();
    final preferences = TestPreferences(onSave: (_, value) async => value == 'light' ? await firstSave.future : null);
    final appearance = _appearance(preferences);
    var notifications = 0;
    appearance.addListener(() => notifications++);

    final saves = [
      appearance.setThemeMode(ThemeMode.light),
      appearance.setSurfaceStyle(SurfaceStyle.solid),
      appearance.setThemeMode(ThemeMode.dark),
    ];
    expect(appearance.themeMode, ThemeMode.dark);
    expect(appearance.surfaceStyle, SurfaceStyle.solid);
    expect(notifications, 3);

    await pumpEventQueue();
    expect(preferences.saves, [(themePreferenceKey, 'light')], reason: 'later saves wait for the first');
    firstSave.complete();
    await Future.wait(saves);
    expect(preferences.saves, [
      (themePreferenceKey, 'light'),
      (surfaceStylePreferenceKey, 'solid'),
      (themePreferenceKey, 'dark'),
    ]);
  });

  test('a failed save reaches its caller, keeps the choice and does not stop later saves', () async {
    final preferences = TestPreferences(
      onSave: (key, _) async => key == themePreferenceKey ? throw StateError('Storage unavailable') : null,
    );
    final appearance = _appearance(preferences);

    final failed = appearance.setThemeMode(ThemeMode.light);
    final saved = appearance.setSurfaceStyle(SurfaceStyle.solid);
    await expectLater(failed, throwsStateError);
    await expectLater(saved, completes);
    expect(appearance.themeMode, ThemeMode.light);
    expect(preferences.saves, [(themePreferenceKey, 'light'), (surfaceStylePreferenceKey, 'solid')]);
  });

  for (final offered in [false, true]) {
    test('saved choices are ${offered ? 'restored when offered' : 'ignored when not offered'}', () {
      final appearance = AppearanceController(
        offersThemeMode: offered,
        offersSurfaceStyle: offered,
        savedThemeMode: ThemeMode.light,
        savedSurfaceStyle: SurfaceStyle.solid,
      );
      addTearDown(appearance.dispose);
      expect(appearance.themeMode, offered ? ThemeMode.light : ThemeMode.dark);
      expect(appearance.surfaceStyle, offered ? SurfaceStyle.solid : SurfaceStyle.glass);
    });
  }
}

AppearanceController _appearance(TestPreferences preferences) {
  final appearance = AppearanceController(offersThemeMode: true, offersSurfaceStyle: true, preferences: preferences);
  addTearDown(appearance.dispose);
  return appearance;
}
