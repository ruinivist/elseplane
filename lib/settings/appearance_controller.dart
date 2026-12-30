// Owns the application's appearance choices and their saved preferences.
// Created by the root app; selected by the app theme and Settings.

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:elseplane/theme/themes.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------- Saved preferences ----------

/// The loader in web/index.html reads this one too.
const themePreferenceKey = 'elseplane.theme';
const surfaceStylePreferenceKey = 'elseplane.surface.style';

Future<SurfaceStyle> loadSurfaceStyle(SharedPreferencesAsync preferences) async {
  try {
    return await preferences.getString(surfaceStylePreferenceKey) == 'solid' ? SurfaceStyle.solid : SurfaceStyle.glass;
  } on Object {
    return SurfaceStyle.glass;
  }
}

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
    this._surfaceStyle = SurfaceStyle.glass,
    this._preferences,
  });

  SharedPreferencesAsync? _preferences;
  ThemeDefinition _theme;
  SurfaceStyle _surfaceStyle;
  Future<void> _saveQueue = Future<void>.value();

  ThemeDefinition get theme => _theme;
  SurfaceStyle get surfaceStyle => _surfaceStyle;

  /// Completes when the choice is saved, or with the error that prevented it.
  Future<void> setTheme(ThemeDefinition theme) {
    _theme = theme;
    notifyListeners();
    return _save(themePreferenceKey, theme.id);
  }

  /// Completes when the choice is saved, or with the error that prevented it.
  Future<void> setSurfaceStyle(SurfaceStyle style) {
    _surfaceStyle = style;
    notifyListeners();
    return _save(surfaceStylePreferenceKey, style.name);
  }

  Future<void> _save(String key, String value) {
    // Opened here, so an unavailable store is reported as a failed save.
    final save = _saveQueue.then((_) => (_preferences ??= SharedPreferencesAsync()).setString(key, value));
    _saveQueue = save.catchError((Object _) {});
    return save;
  }
}
