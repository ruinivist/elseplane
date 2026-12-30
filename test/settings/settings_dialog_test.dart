// Verifies settings navigation, editing, and project transfer actions.
// Exercises the settings dialog under responsive widget layouts.

import 'dart:async';

import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../canvas/test_helpers.dart';
import '../support/preferences_fixture.dart';

// ---------- Tests ----------

void main() {
  testWidgets('about links open the repository and the exact build commit', (tester) async {
    const gitSha = '0123456789abcdef0123456789abcdef01234567';
    final launcher = installUrlLauncher();
    await _openCanvasSettings(tester, gitSha: gitSha);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('elseplane logo'), findsOneWidget);
    expect(find.text('Development build'), findsNothing);

    final github = find.widgetWithText(TextButton, 'GitHub');
    await tester.tap(github);
    await tester.pumpAndSettle();
    expect(launcher.launched, ['https://github.com/ruinivist/elseplane']);

    final build = find.widgetWithText(TextButton, 'Build 0123456');
    await tester.tap(build);
    await tester.pumpAndSettle();
    expect(launcher.launched.last, 'https://github.com/ruinivist/elseplane/commit/$gitSha');

    for (final link in [build, github]) {
      launcher.successful = false;
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(_dialogText('Could not open link'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      launcher.successful = true;
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(_dialogText('Could not open link'), findsNothing);
    }
  });

  testWidgets('a build without a commit is a development build with no commit link', (tester) async {
    await _openCanvasSettings(tester);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('Development build'), findsOneWidget);
    expect(find.textContaining(RegExp('^Build')), findsNothing);
  });

  for (final themeEnabled in [false, true]) {
    for (final surfaceEnabled in [false, true]) {
      testWidgets('appearance offers only the available choices with theme $themeEnabled and surface $surfaceEnabled', (
        tester,
      ) async {
        final preferences = TestPreferences();
        final appearance = _appearance(
          preferences,
          offersThemeMode: themeEnabled,
          offersSurfaceStyle: surfaceEnabled,
        );
        await _openCanvasSettings(tester, appearance: appearance);
        if (!themeEnabled && !surfaceEnabled) {
          expect(find.text('Appearance'), findsNothing);
          return;
        }
        await tester.tap(find.text('Appearance').last);
        await tester.pumpAndSettle();
        final theme = find.byKey(const ValueKey('theme-select'));
        final surface = find.byKey(const ValueKey('surface-style-select'));
        expect(theme, themeEnabled ? findsOneWidget : findsNothing);
        expect(surface, surfaceEnabled ? findsOneWidget : findsNothing);
        if (themeEnabled) tester.widget<Select<ThemeMode>>(theme).onChanged!(ThemeMode.light);
        if (surfaceEnabled) tester.widget<Select<SurfaceStyle>>(surface).onChanged!(SurfaceStyle.solid);
        await tester.pumpAndSettle();
        if (themeEnabled) expect(tester.widget<Select<ThemeMode>>(theme).value, ThemeMode.light);
        if (surfaceEnabled) expect(tester.widget<Select<SurfaceStyle>>(surface).value, SurfaceStyle.solid);
        expect(preferences.saves, [
          if (themeEnabled) (themePreferenceKey, 'light'),
          if (surfaceEnabled) (surfaceStylePreferenceKey, 'solid'),
        ]);
      });
    }
  }

  testWidgets('Settings without an appearance controller omits Appearance', (tester) async {
    await _openCanvasSettings(tester);
    expect(find.text('Canvas'), findsWidgets);
    expect(find.text('Appearance'), findsNothing);
  });

  testWidgets('the chosen theme shows before its save completes and stays after it fails', (tester) async {
    final save = Completer<void>();
    final appearance = _appearance(TestPreferences(onSave: (_, _) => save.future));
    await _openCanvasSettings(tester, appearance: appearance);
    await tester.tap(find.text('Appearance').last);
    await tester.pumpAndSettle();
    Select<ThemeMode> select() => tester.widget(find.byKey(const ValueKey('theme-select')));
    expect(select().value, ThemeMode.dark);

    select().onChanged!(ThemeMode.light);
    await tester.pump();
    expect(select().value, ThemeMode.light);
    expect(_dialogText('Could not save theme preference.'), findsNothing);

    save.completeError(StateError('Theme save failed'));
    await tester.pumpAndSettle();
    expect(select().value, ThemeMode.light);
    expect(_dialogText('Could not save theme preference.'), findsOneWidget);

    // The outcome outlives the section that shows it.
    await tester.tap(find.text('Canvas').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance').last);
    await tester.pumpAndSettle();
    expect(_dialogText('Could not save theme preference.'), findsOneWidget);
  });

  testWidgets('Appearance reports save failures inline and ignores superseded failures', (tester) async {
    final firstThemeSave = Completer<void>();
    var themeSaves = 0;
    var failSurface = true;
    await _openCanvasSettings(
      tester,
      appearance: _appearance(
        TestPreferences(
          onSave: (key, _) async {
            if (key == surfaceStylePreferenceKey) {
              if (failSurface) throw StateError('Surface save failed');
              return;
            }
            final attempt = ++themeSaves;
            if (attempt == 1) await firstThemeSave.future;
            if (attempt == 3) throw StateError('Theme save failed');
          },
        ),
      ),
    );
    await tester.tap(find.text('Appearance').last);
    await tester.pumpAndSettle();
    final changeTheme = tester.widget<Select<ThemeMode>>(find.byKey(const ValueKey('theme-select'))).onChanged!;
    final changeSurface = tester
        .widget<Select<SurfaceStyle>>(
          find.byKey(const ValueKey('surface-style-select')),
        )
        .onChanged!;
    final themeError = _dialogText('Could not save theme preference.');
    final surfaceError = _dialogText('Could not save surface style preference.');

    changeTheme(ThemeMode.dark);
    changeTheme(ThemeMode.light);
    changeSurface(SurfaceStyle.solid);
    firstThemeSave.completeError(StateError('Superseded theme save failed'));
    await tester.pumpAndSettle();
    expect(themeError, findsNothing);
    expect(surfaceError, findsOneWidget);

    changeTheme(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(themeError, findsOneWidget);
    expect(surfaceError, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    failSurface = false;
    changeSurface(SurfaceStyle.solid);
    changeTheme(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(themeError, findsNothing);
    expect(surfaceError, findsNothing);
  });

  testWidgets(
    'transfer actions stay disabled until an export completes',
    (tester) async {
      final exportCompleted = Completer<bool>();
      var exportCalls = 0;

      await _openCanvasSettings(
        tester,
        onExport: () {
          exportCalls++;
          return exportCompleted.future;
        },
      );

      const actions = ['canvas-import-button', 'canvas-export-button', 'library-export-button'];
      expect(find.text('Import'), findsOneWidget);
      expect(find.text('Export current canvas'), findsOneWidget);
      expect(find.text('Export library'), findsOneWidget);
      for (final action in actions) {
        expect(_button(tester, action).onPressed, isNotNull, reason: action);
      }

      await tester.tap(find.byKey(const ValueKey('canvas-export-button')));
      await tester.pump();

      expect(exportCalls, 1);
      for (final action in actions) {
        expect(_button(tester, action).onPressed, isNull, reason: action);
      }
      expect(_dialogText('Canvas exported'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('canvas-export-button')));
      await tester.pump();
      expect(exportCalls, 1);

      exportCompleted.complete(true);
      await tester.pumpAndSettle();

      expect(find.byType(SettingsDialog), findsOneWidget);
      expect(_dialogText('Canvas exported'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      for (final action in actions) {
        expect(_button(tester, action).onPressed, isNotNull, reason: action);
      }
    },
  );

  testWidgets('export failure stays inline and a canceled retry is silent', (tester) async {
    var fail = true;
    await _openCanvasSettings(
      tester,
      onExport: () async {
        if (fail) throw StateError('Export failed');
        return false;
      },
    );
    final export = find.byKey(const ValueKey('library-export-button'));
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(_dialogText('Could not export library'), findsOneWidget);
    expect(_dialogText('Library exported'), findsNothing);
    expect(_button(tester, 'library-export-button').onPressed, isNotNull);
    expect(find.byType(SnackBar), findsNothing);

    fail = false;
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsOneWidget);
    expect(_dialogText('Could not export library'), findsNothing);
    expect(_dialogText('Library exported'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('import closes Settings only when the callback succeeds', (tester) async {
    var imported = true;
    var importCalls = 0;

    Future<bool> onImport() async {
      importCalls++;
      return imported;
    }

    await _openCanvasSettings(tester, onImport: onImport);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await tester.pumpAndSettle();

    expect(importCalls, 1);
    expect(find.byType(SettingsDialog), findsNothing);

    imported = false;
    await _openCanvasSettings(tester, onImport: onImport);
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await tester.pumpAndSettle();

    expect(importCalls, 2);
    expect(find.byType(SettingsDialog), findsOneWidget);
  });

  testWidgets('Data actions stay reachable in narrow dark Settings', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var exports = 0;
    await _openCanvasSettings(
      tester,
      theme: buildThemeData(starlessDark, SurfaceStyle.solid),
      onExport: () async {
        exports++;
        return true;
      },
    );

    expect(find.byKey(const ValueKey('canvas-import-button')).hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('canvas-export-button')).hitTestable(), findsOneWidget);
    final exportLibrary = find.byKey(const ValueKey('library-export-button'));
    expect(exportLibrary.hitTestable(), findsOneWidget);
    await tester.tap(exportLibrary);
    await tester.pumpAndSettle();

    expect(exports, 1);
    expect(_dialogText('Library exported'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('export feedback scrolls into view in short Settings', (tester) async {
    await tester.binding.setSurfaceSize(const Size(280, 310));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _openCanvasSettings(tester, onExport: () async => throw StateError('Export failed'));
    final export = find.byKey(const ValueKey('canvas-export-button'));
    await Scrollable.ensureVisible(
      tester.element(export),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    await tester.pumpAndSettle();
    expect(export.hitTestable(), findsOneWidget);
    await tester.tap(export);
    await tester.pumpAndSettle();

    expect(_dialogText('Could not export canvas').hitTestable(), findsOneWidget);
  });
}

ButtonStyleButton _button(WidgetTester tester, String key) => tester.widget(find.byKey(ValueKey(key)));

Finder _dialogText(String text) => find.descendant(of: find.byType(SettingsDialog), matching: find.text(text));

// ---------- Test helpers ----------

AppearanceController _appearance(
  TestPreferences preferences, {
  bool offersThemeMode = true,
  bool offersSurfaceStyle = true,
}) {
  final appearance = AppearanceController(
    offersThemeMode: offersThemeMode,
    offersSurfaceStyle: offersSurfaceStyle,
    preferences: preferences,
  );
  addTearDown(appearance.dispose);
  return appearance;
}

Future<void> _openCanvasSettings(
  WidgetTester tester, {
  Future<bool> Function() onImport = _cancelTransfer,
  Future<bool> Function() onExport = _cancelTransfer,
  String gitSha = '',
  ThemeData? theme,
  AppearanceController? appearance,
}) async {
  final app = MaterialApp(
    theme: theme ?? buildThemeData(starlessLight, SurfaceStyle.solid),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          key: const ValueKey('open-settings-button'),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => SettingsDialog(
              onImport: onImport,
              onExportCanvas: onExport,
              onExportLibrary: onExport,
              gitSha: gitSha,
            ),
          ),
          child: const Text('Open settings'),
        ),
      ),
    ),
  );
  await tester.pumpWidget(
    appearance == null ? app : ChangeNotifierProvider<AppearanceController?>.value(value: appearance, child: app),
  );
  await tester.tap(find.byKey(const ValueKey('open-settings-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Canvas').last);
  await tester.pumpAndSettle();
}

Future<bool> _cancelTransfer() async => false;
