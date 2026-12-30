import 'dart:async';

import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/preferences_fixture.dart';

void main() {
  test('choices apply at once and are saved in the order they were made', () async {
    final firstSave = Completer<void>();
    final preferences = TestPreferences(
      onSave: (_, value) async => value == 'starless-light' ? await firstSave.future : null,
    );
    final appearance = _appearance(preferences);
    var notifications = 0;
    appearance.addListener(() => notifications++);

    final saves = [
      appearance.setTheme(starlessLight),
      appearance.setSurfaceStyle(SurfaceStyle.solid),
      appearance.setTheme(starlessDark),
    ];
    expect(appearance.theme, starlessDark);
    expect(appearance.surfaceStyle, SurfaceStyle.solid);
    expect(notifications, 3);

    await pumpEventQueue();
    expect(preferences.saves, [(themePreferenceKey, 'starless-light')], reason: 'later saves wait for the first');
    firstSave.complete();
    await Future.wait(saves);
    expect(preferences.saves, [
      (themePreferenceKey, 'starless-light'),
      (surfaceStylePreferenceKey, 'solid'),
      (themePreferenceKey, 'starless-dark'),
    ]);
  });

  test('a failed save reaches its caller, keeps the choice and does not stop later saves', () async {
    final preferences = TestPreferences(
      onSave: (key, _) async => key == themePreferenceKey ? throw StateError('Storage unavailable') : null,
    );
    final appearance = _appearance(preferences);

    final failed = appearance.setTheme(starlessLight);
    final saved = appearance.setSurfaceStyle(SurfaceStyle.solid);
    await expectLater(failed, throwsStateError);
    await expectLater(saved, completes);
    expect(appearance.theme, starlessLight);
    expect(preferences.saves, [(themePreferenceKey, 'starless-light'), (surfaceStylePreferenceKey, 'solid')]);
  });

  test('every theme can be saved and found again, and an unknown id is the default', () {
    for (final theme in themes) {
      expect(themeById(theme.id), theme, reason: theme.name);
    }
    for (final id in [null, 'no-such-theme', defaultTheme.name]) {
      expect(themeById(id), defaultTheme, reason: '$id');
    }
  });
}

AppearanceController _appearance(TestPreferences preferences) {
  final appearance = AppearanceController(preferences: preferences);
  addTearDown(appearance.dispose);
  return appearance;
}
