/// Desktop key handling inside the code editor.
///
/// re_editor reads the platform once per isolate and handles Delete only on
/// desktop, so these tests need their own file and must all use a desktop platform.
library;

import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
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
}
