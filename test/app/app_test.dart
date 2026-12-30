// Verifies the shipped appearance, dialog motion, and block backgrounds.

import 'package:elseplane/app/app.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

// ---------- Tests ----------

void main() {
  testWidgets('ships dark and glass without appearance settings', (tester) async {
    await tester.pumpWidget(
      ElseplaneApp(
        initialThemeMode: ThemeMode.light,
        initialSurfaceStyle: SurfaceStyle.solid,
        libraryStore: TestLibraryStore(),
        attachmentStore: TestAttachmentStore(),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(CanvasPage));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(BTheme.of(context).surfaceStyle, SurfaceStyle.glass);

    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    expect(find.text('Canvas'), findsWidgets);
    expect(find.text('Appearance'), findsNothing);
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
    final shownBarrier = BTheme.of(tester.element(dialog)).colors.backdrop;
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
    testWidgets('new $tool blocks start with the shipped glass background and save it', (tester) async {
      final store = TestLibraryStore();
      await tester.pumpWidget(testElseplaneApp(store));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('toolbar-$tool')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(100, 200), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await pumpPastSave(tester);

      final saved = CanvasDocument.fromJson(store.persisted!.toJson()).elements.single;
      expect(saved.type, tool);
      expect(switch (saved) {
        TextElementData(:final style) => style.background,
        CodeElementData(:final background) => background,
        _ => null,
      }, BlockBackgroundKind.glass);
    });
  }
}
