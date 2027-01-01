// Puts pasted text into a text field.
// Used by fields that handle the paste themselves.

import 'package:flutter/widgets.dart';

/// Puts pasted [text] in place of the selection, or at the end without one.
void pasteIntoField(TextEditingController controller, String text, {bool singleLine = false}) {
  final value = controller.value;
  final selection = value.selection.isValid ? value.selection : TextSelection.collapsed(offset: value.text.length);
  final inserted = singleLine ? text.replaceAll('\n', '') : text;
  controller.value = TextEditingValue(
    text: value.text.replaceRange(selection.start, selection.end, inserted),
    selection: TextSelection.collapsed(offset: selection.start + inserted.length),
  );
}
