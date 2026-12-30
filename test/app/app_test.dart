// Verifies live theme changes, dialog motion, and block backgrounds.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

// ---------- Tests ----------

void main() {
  testWidgets('a new theme reaches the canvas, open Settings, its backdrop and the browser bar at once', (
    tester,
  ) async {
    await tester.pumpWidget(testElseplaneApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    BColors colorsAt(Type widget) => BTheme.of(tester.element(find.byType(widget))).colors;
    expect(colorsAt(CanvasPage).canvas, starlessDark.canvas);

    // A single frame, because the change must not fade in.
    tester.widget<Select<ThemeDefinition>>(find.byKey(const ValueKey('theme-select'))).onChanged!(starlessLight);
    await tester.pump();
    expect(colorsAt(CanvasPage).canvas, starlessLight.canvas);
    expect(colorsAt(SettingsDialog).canvas, starlessLight.canvas);
    final barrier = tester.widget<AnimatedModalBarrier>(find.byType(AnimatedModalBarrier));
    expect(barrier.color.value, colorsAt(SettingsDialog).backdrop);
    expect(SystemChrome.latestStyle?.statusBarColor, starlessLight.canvas, reason: 'the browser bar');

    final app = find.byType(MaterialApp);
    final firstFrame = (await tester.runAsync(() => captureImage(tester.element(app))))!;
    addTearDown(firstFrame.dispose);
    await tester.pumpAndSettle();
    await expectLater(app, matchesReferenceImage(firstFrame), reason: 'no edge, shadow or label fades');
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
