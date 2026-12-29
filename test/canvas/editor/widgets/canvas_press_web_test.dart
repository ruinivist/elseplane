// Verifies a field's Undo and Redo keys where Flutter Web leaves them to the browser.

@TestOn('browser')
library;

import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_helpers.dart';

void main() {
  testWidgets('a field takes Undo and Redo from the browser', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CanvasFieldRegion(
            field: EditorField.title,
            child: TextField(controller: controller, autofocus: true),
          ),
        ),
      ),
    );
    for (final text in ['one', 'two']) {
      await tester.pump(const Duration(seconds: 1));
      tester.testTextInput.enterText(text);
    }
    await tester.pump(const Duration(seconds: 1));

    await pressCommand(tester, LogicalKeyboardKey.keyZ, repeat: true);
    expect(controller.text, isEmpty, reason: 'held Undo repeats');
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(controller.text, 'one');
  });
}
