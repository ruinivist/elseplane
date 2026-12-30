// Owns the application's theme choice and its saved preference.
// Created by the root app; selected by the app theme and Settings.

import 'package:elseplane/theme/theme_definition.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------- Saved preferences ----------

/// The loader in web/index.html reads this key too.
const themePreferenceKey = 'elseplane.theme';

Future<ThemeDefinition> loadTheme(SharedPreferencesAsync preferences) async {
  try {
    return themeById(await preferences.getString(themePreferenceKey));
  } on Object {
    return defaultTheme;
  }
}

// ---------- Controller ----------

/// Applies each choice immediately and saves choices in the order they were made.
class AppearanceController extends ChangeNotifier {
  AppearanceController({
    this._theme = defaultTheme,
    this._preferences,
  });

  SharedPreferencesAsync? _preferences;
  ThemeDefinition _theme;
  Future<void> _saveQueue = Future<void>.value();

  ThemeDefinition get theme => _theme;

  /// Completes when the choice is saved, or with the error that prevented it.
  Future<void> setTheme(ThemeDefinition theme) {
    _theme = theme;
    notifyListeners();
    // Opened here, so an unavailable store is reported as a failed save.
    final save = _saveQueue.then(
      (_) => (_preferences ??= SharedPreferencesAsync()).setString(themePreferenceKey, theme.id),
    );
    _saveQueue = save.catchError((Object _) {});
    return save;
  }
}
