/// Desktop keys and mouse selection inside the code editor.
///
/// re_editor reads the platform once per isolate and handles Delete and
/// mouse selection only on desktop, so these tests need their own file and must all use a desktop platform.
library;

import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../../../test_helpers.dart';

void main() {
  testWidgets('native Delete removes the selected code and keeps the block and canvas selection', (tester) async {
    await pumpElseplaneApp(tester);
    await placeCodeBlock(tester, const Offset(300, 200));
    final model = codeBlock(tester)..setSelected(value: true);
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
    expect(model.selected, isTrue);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('dragging in the source selects code, and pressing the title switches fields', (tester) async {
    await pumpElseplaneApp(tester);
    await placeCodeBlock(tester, const Offset(300, 200));
    final model = codeBlock(tester)..controller.text = 'native code';
    final session = canvasSession(tester);
    await tester.pump(const Duration(milliseconds: 100));
    final source = tester.getTopLeft(find.byType(CodeEditor)) + const Offset(60, 18);
    final title = tester.getCenter(find.byKey(const ValueKey('code-title-input')));

    final drag = await tester.startGesture(source, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(60, 0));
    await drag.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(model.controller.selection.isCollapsed, isFalse);
    expect(session.editing, (id: model.data.id, field: EditorField.source));

    await tester.tapAt(title, kind: PointerDeviceKind.mouse);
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
