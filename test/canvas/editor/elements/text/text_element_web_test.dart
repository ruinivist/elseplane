@TestOn('browser')
library;

import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_helpers.dart';

void main() {
  testWidgets('text editor forwards arrow keys to native editing', (tester) async {
    await pumpElseplaneApp(tester);
    await tester.tap(find.byKey(const ValueKey('toolbar-text')));
    await tester.pump();
    await tester.tapAt(const Offset(120, 200), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final model = tester.widget<TextElementView>(find.byType(TextElementView)).resources;
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      'first line\nsecond line',
    );
    await tester.pump();
    expect(model.focusNode.hasFocus, isTrue);

    for (final key in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ]) {
      expect(await tester.sendKeyEvent(key), isFalse, reason: '$key must reach the browser');
    }

    expect(model.editing, isTrue);
    expect(model.node.markdown, 'first line\nsecond line');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  });
}
