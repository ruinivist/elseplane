// Verifies appearance controls, dialog motion, and block backgrounds.

import 'package:elseplane/app/app.dart';
import 'package:elseplane/app/feature_flags.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

// ---------- Tests ----------

void main() {
  testWidgets('appearance flags guard root state, callbacks, and settings independently', (tester) async {
    await tester.pumpWidget(
      ElseplaneApp(
        initialThemeMode: ThemeMode.light,
        initialSurfaceStyle: SurfaceStyle.solid,
        libraryStore: TestLibraryStore(),
        attachmentStore: TestAttachmentStore(),
      ),
    );
    await tester.pumpAndSettle();
    final page = tester.widget<CanvasPage>(find.byType(CanvasPage));
    final context = tester.element(find.byType(CanvasPage));
    expect(Theme.of(context).brightness, FeatureFlags.themeSelection ? Brightness.light : Brightness.dark);
    expect(
      BTheme.of(context).surfaceStyle,
      FeatureFlags.surfaceStyleSelection ? SurfaceStyle.solid : SurfaceStyle.glass,
    );
    expect(page.onThemeModeChanged, FeatureFlags.themeSelection ? isNotNull : isNull);
    expect(page.onSurfaceStyleChanged, FeatureFlags.surfaceStyleSelection ? isNotNull : isNull);

    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    if (FeatureFlags.themeSelection || FeatureFlags.surfaceStyleSelection) {
      await tester.tap(find.text('Appearance').last);
      await tester.pumpAndSettle();
    } else {
      expect(find.text('Appearance'), findsNothing);
    }
    expect(find.byKey(const ValueKey('theme-select')), FeatureFlags.themeSelection ? findsOneWidget : findsNothing);
    expect(
      find.byKey(const ValueKey('surface-style-select')),
      FeatureFlags.surfaceStyleSelection ? findsOneWidget : findsNothing,
    );
  });

  testWidgets('Glass Settings scales without fading and dims the canvas separately', (tester) async {
    await tester.pumpWidget(testElseplaneApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pump();

    final dialog = find.byType(SettingsDialog);
    final scale = find.ancestor(of: dialog, matching: find.byType(ScaleTransition));
    final fades = find.ancestor(of: dialog, matching: find.byType(FadeTransition));
    final barrier = find.byType(AnimatedModalBarrier);
    final shownBarrier = BTheme.of(tester.element(dialog)).colors.scrim;
    expect(tester.widget<ScaleTransition>(scale).scale.value, lessThan(1));
    expect(tester.widgetList<FadeTransition>(fades).every((fade) => fade.opacity.value == 1), isTrue);
    expect(tester.widget<AnimatedModalBarrier>(barrier).color.value!.a, lessThan(shownBarrier.a));
    final glass = find.descendant(of: dialog, matching: find.byType(BackdropFilter));
    expect(tester.widget<BackdropFilter>(glass).enabled, isTrue);
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedModalBarrier>(barrier).color.value, shownBarrier);

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(tester.widget<ScaleTransition>(scale).scale.value, lessThan(1));
    expect(tester.widgetList<FadeTransition>(fades).every((fade) => fade.opacity.value == 1), isTrue);
    expect(tester.widget<BackdropFilter>(glass).enabled, isTrue);
    expect(tester.widget<AnimatedModalBarrier>(barrier).color.value!.a, lessThan(shownBarrier.a));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });

  for (final tool in ['text', 'code']) {
    testWidgets('new $tool backgrounds follow live surface style without changing existing blocks', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = TestLibraryStore();
      await tester.pumpWidget(testElseplaneApp(store));
      await tester.pumpAndSettle();

      Future<void> place(Offset position) async {
        await tester.tap(
          find.descendant(of: find.byKey(ValueKey('toolbar-$tool')), matching: find.byType(TextButton)),
        );
        await tester.pumpAndSettle();
        await tester.tapAt(position, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        await pumpPastSave(tester);
      }

      List<BlockBackgroundKind> backgrounds() => tool == 'text'
          ? tester
                .widgetList<TextElementView>(find.byType(TextElementView))
                .map((widget) => widget.resources.style.background)
                .toList()
          : tester
                .widgetList<CodeElementView>(find.byType(CodeElementView))
                .map((widget) => widget.resources.background)
                .toList();

      await place(const Offset(100, 200));
      expect(backgrounds(), [BlockBackgroundKind.glass]);
      if (FeatureFlags.surfaceStyleSelection) {
        await _openAppearance(tester);
        await _selectSurfaceStyle(tester, 'Solid');
        await tester.tap(find.byKey(const ValueKey('settings-close')));
        await tester.pumpAndSettle();
      }
      await place(const Offset(800, 200));
      const secondBackground = FeatureFlags.surfaceStyleSelection
          ? BlockBackgroundKind.card
          : BlockBackgroundKind.glass;
      expect(backgrounds(), [BlockBackgroundKind.glass, secondBackground]);
      if (FeatureFlags.surfaceStyleSelection) {
        await _openAppearance(tester);
        await _selectSurfaceStyle(tester, 'Glass');
        await tester.tap(find.byKey(const ValueKey('settings-close')));
        await tester.pumpAndSettle();
      }
      await place(const Offset(100, 750));
      final expected = [BlockBackgroundKind.glass, secondBackground, BlockBackgroundKind.glass];
      expect(backgrounds(), expected);
      final saved = CanvasDocument.fromJson(store.persisted!.toJson());
      expect(
        saved.elements.map(
          (element) => switch (element) {
            TextElementData(:final style) => style.background,
            CodeElementData(:final background) => background,
            _ => throw StateError('Unexpected element'),
          },
        ),
        expected,
      );
    });
  }
}

// ---------- Helpers ----------

Future<void> _openAppearance(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('settings-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Appearance').last);
  await tester.pumpAndSettle();
}

Future<void> _selectSurfaceStyle(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byKey(const ValueKey('surface-style-select')), matching: find.byType(TextButton)),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}
