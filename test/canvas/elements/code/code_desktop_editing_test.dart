/// Desktop keys and mouse selection inside the code editor.
///
/// re_editor reads the platform once per isolate and handles Delete and
/// mouse selection only on desktop, so these tests need their own file and must all use a desktop platform.
library;

import 'package:elseplane/canvas/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../../test_helpers.dart';

void main() {
  testWidgets('native Delete removes the selected code and keeps the block', (tester) async {
    await pumpElseplaneApp(tester);
    await placeCodeBlock(tester, const Offset(300, 200));
    final model = codeBlock(tester);
    model.controller.text = 'native code';
    model.focusNode.requestFocus();
    await tester.pump();
    model.controller.selection = const CodeLineSelection(baseIndex: 0, baseOffset: 0, extentIndex: 0, extentOffset: 7);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(model.controller.text, 'code');
    expect(model.data.source, 'code');
    expect(find.byType(CodeElementView), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('placing a code block or clicking one starts typing at once', (tester) async {
    await pumpElseplaneApp(tester);
    await placeCodeBlock(tester, const Offset(300, 200));
    final model = codeBlock(tester);
    await tester.pump(const Duration(milliseconds: 100));
    // re_editor can hold focus without a caret or a keyboard connection, so focus alone proves nothing.
    expect(model.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(model.editing, isFalse);
    expect(tester.testTextInput.hasAnyClients, isFalse);

    await tester.tapAt(tester.getCenter(find.byType(CodeEditor)), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(model.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('dragging a closed code block moves it and leaves no code selected', (tester) async {
    await pumpElseplaneApp(tester);
    await placeCodeBlock(tester, const Offset(300, 200));
    final model = codeBlock(tester)..controller.text = 'native code';
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 100));
    final position = model.data.position;

    final drag = await tester.startGesture(
      tester.getTopLeft(find.byType(CodeEditor)) + const Offset(60, 18),
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 0; step < 3; step++) {
      await drag.moveBy(const Offset(30, 0));
      await tester.pump();
    }
    await drag.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(model.controller.selection.isCollapsed, isTrue);
    expect(model.data.position, position + const Offset(90, 0));
    expect(model.editing, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('dragging in the source selects code, and double-clicking the title switches fields', (tester) async {
    await pumpElseplaneApp(tester);
    await placeCodeBlock(tester, const Offset(300, 200));
    final model = codeBlock(tester)..controller.text = 'native code';
    final session = canvasSession(tester);
    await tester.pump(const Duration(milliseconds: 100));
    final source = tester.getTopLeft(find.byType(CodeEditor)) + const Offset(60, 18);
    final title = tester.getCenter(find.byKey(const ValueKey('code-title-tab')));

    final drag = await tester.startGesture(source, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(60, 0));
    await drag.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(model.controller.selection.isCollapsed, isFalse);
    expect(session.editing, (id: model.data.id, field: EditorField.source));

    await doubleClickAt(tester, title);
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.editing, (id: model.data.id, field: EditorField.title));
    expect(model.titleFocusNode.hasFocus, isTrue);
    await tester.tapAt(source, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.editing, (id: model.data.id, field: EditorField.source));
    expect(model.focusNode.hasFocus, isTrue);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
