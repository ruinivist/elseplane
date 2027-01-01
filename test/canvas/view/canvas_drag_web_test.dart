@TestOn('browser')
library;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

import '../test_helpers.dart';

void main() {
  testWidgets('browser clipboard events do nothing during a drag and work after it', (tester) async {
    await pumpCanvas(
      tester,
      TestLibraryStore(
        CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [
            ShapeElementData(
              id: 'box',
              kind: ShapeKind.rectangle,
              position: const Offset(300, 250),
              size: const Size(100, 80),
              strokeColor: const ExactColor(0xff000000),
              fillColor: null,
              strokeWidth: 2,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    final drag = await tester.startGesture(const Offset(350, 290), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(40, 30));
    await tester.pump();
    final during = session.document;

    for (final type in ['copy', 'cut', 'paste']) {
      expect(_dispatch(type), isFalse, reason: type);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(session.document, same(during), reason: type);
    }

    await drag.up();
    await tester.pumpAndSettle();
    expect(_dispatch('copy'), isTrue);
    expect(_dispatch('paste'), isTrue);
    await pumpUntil(tester, () => session.document.elements.length == 2);
    await pumpPastSave(tester);
  });
}

/// Returns whether the canvas handled a browser clipboard event of [type].
bool _dispatch(String type) {
  final data = web.DataTransfer();
  if (type == 'paste') data.setData('text/plain', 'pasted');
  final event = web.ClipboardEvent(type, web.ClipboardEventInit(clipboardData: data, cancelable: true));
  web.window.dispatchEvent(event);
  return event.defaultPrevented;
}
