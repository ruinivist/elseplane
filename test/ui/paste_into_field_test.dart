import 'package:elseplane/ui/common/paste_into_field.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pasted text replaces the selection of a field, or goes at its end', () {
    final controller = TextEditingController(text: 'words');
    addTearDown(controller.dispose);
    pasteIntoField(controller, '!\n');
    expect(controller.value, const TextEditingValue(text: 'words!\n', selection: TextSelection.collapsed(offset: 7)));

    controller.value = const TextEditingValue(
      text: 'words',
      selection: TextSelection(baseOffset: 3, extentOffset: 1),
      composing: TextRange(start: 0, end: 5),
    );
    pasteIntoField(controller, 'a\nb', singleLine: true);
    expect(controller.value, const TextEditingValue(text: 'wabds', selection: TextSelection.collapsed(offset: 3)));
  });
}
