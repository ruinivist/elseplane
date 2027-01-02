// Verifies shared canvas element controls.
// Covers the names and the keyboard use of the buttons.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/view/element_transform_controls.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

// ---------- Tests ----------

void main() {
  testWidgets('Arrange and Delete are named buttons that Enter and Space press', (tester) async {
    final semantics = tester.ensureSemantics();
    var arranged = 0;
    var deleted = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight),
        home: Scaffold(
          body: testPress(
            testSession(CanvasDocument.empty()),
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
