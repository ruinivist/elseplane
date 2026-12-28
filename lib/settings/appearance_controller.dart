// Owns the application's appearance choices and their saved preferences.
// Created by the root app; selected by the app theme and Settings.

import 'package:elseplane/theme/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

// ---------- Saved preferences ----------

const themePreferenceKey = 'elseplane.theme.mode';
const surfaceStylePreferenceKey = 'elseplane.surface.style';

Future<SurfaceStyle> loadSurfaceStyle(SharedPreferencesAsync preferences) async {
  try {
    return await preferences.getString(surfaceStylePreferenceKey) == 'solid' ? SurfaceStyle.solid : SurfaceStyle.glass;
  } on Object {
    return SurfaceStyle.glass;
  }
}

Future<ThemeMode> loadThemeMode(SharedPreferencesAsync preferences) async {
  try {
    return await preferences.getString(themePreferenceKey) == 'light' ? ThemeMode.light : ThemeMode.dark;
  } on Object {
    return ThemeMode.dark;
  }
}

// ---------- Controller ----------

/// Applies each choice immediately and saves choices in the order they were made.
/// A choice that is not offered keeps its shipped value, whatever was saved.
class AppearanceController extends ChangeNotifier {
  AppearanceController({
    required this.offersThemeMode,
    required this.offersSurfaceStyle,
    ThemeMode savedThemeMode = ThemeMode.dark,
    SurfaceStyle savedSurfaceStyle = SurfaceStyle.glass,
    this._preferences,
  }) : _themeMode = offersThemeMode ? savedThemeMode : ThemeMode.dark,
       _surfaceStyle = offersSurfaceStyle ? savedSurfaceStyle : SurfaceStyle.glass;

  final bool offersThemeMode;
  final bool offersSurfaceStyle;
  SharedPreferencesAsync? _preferences;
  ThemeMode _themeMode;
  SurfaceStyle _surfaceStyle;
  Future<void> _saveQueue = Future<void>.value();

  ThemeMode get themeMode => _themeMode;
  SurfaceStyle get surfaceStyle => _surfaceStyle;

  /// Completes when the choice is saved, or with the error that prevented it.
  Future<void> setThemeMode(ThemeMode mode) {
    assert(offersThemeMode, 'Theme selection is not offered.');
    _themeMode = mode;
    notifyListeners();
    return _save(themePreferenceKey, mode.name);
  }

  /// Completes when the choice is saved, or with the error that prevented it.
  Future<void> setSurfaceStyle(SurfaceStyle style) {
    assert(offersSurfaceStyle, 'Surface style selection is not offered.');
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
