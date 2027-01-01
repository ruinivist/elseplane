// Verifies shared canvas element controls.
// Covers the Delete tooltip and click, and keyboard use of the buttons.

import 'package:elseplane/canvas/view/element_transform_controls.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

// ---------- Tests ----------

void main() {
  testWidgets('Delete shows on hover, dismisses on exit, and retains its action', (tester) async {
    var deleted = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight),
        home: Scaffold(
          body: Center(
            child: testPress(
              testSession(CanvasLibrary.emptyDocument),
              'text',
              child: ElementTransformControls(
                elementName: 'text',
                rotation: 0,
                onMove: (_) {},
                onRotate: (_) {},
                onDelete: () => deleted = true,
                onArrange: (_) {},
                onTransformEnd: () {},
                rotationCenter: () => Offset.zero,
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byTooltip('Delete')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
    expect(deleted, isFalse);
    await mouse.moveTo(Offset.zero);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
    await mouse.removePointer();
    await tester.tap(find.byKey(const ValueKey('text-block-delete-control')));
    expect(deleted, isTrue);
  });

  testWidgets('Arrange and Delete are named buttons that Enter and Space press', (tester) async {
    final semantics = tester.ensureSemantics();
    var arranged = 0;
    var deleted = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight),
        home: Scaffold(
          body: testPress(
            testSession(CanvasLibrary.emptyDocument),
            'text',
            child: ElementTransformControls(
              elementName: 'text',
              rotation: 0,
              onMove: (_) {},
              onDelete: () => deleted++,
              onArrange: (_) => arranged++,
              onTransformEnd: () {},
              rotationCenter: () => Offset.zero,
            ),
          ),
        ),
      ),
    );
    for (final (name, icon) in [('Arrange', LucideIcons.layers), ('Delete', Icons.delete_outline)]) {
      expect(tester.getSemantics(find.byIcon(icon)), isSemantics(tooltip: name, isButton: true));
      Focus.of(tester.element(find.byIcon(icon))).requestFocus();
      await tester.pump();
      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
    }
    expect(arranged, 2);
    expect(deleted, 2);
    semantics.dispose();
  });
}
