@TestOn('browser')
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_helpers.dart';

void main() {
  testWidgets('text editor forwards arrow keys to native editing', (tester) async {
    await pumpElseplaneApp(tester);
    await placeTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final model = textBlock(tester);
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      'first line\nsecond line',
    );
    await tester.pump();
    expect(model.field.focusNode.hasFocus, isTrue);

    for (final key in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ]) {
      expect(await tester.sendKeyEvent(key), isFalse, reason: '$key must reach the browser');
    }

    expect(model.editing, isTrue);
    expect(model.data.markdown, 'first line\nsecond line');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  });
}
