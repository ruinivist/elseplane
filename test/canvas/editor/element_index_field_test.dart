import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/widgets/element_index_field.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  final field = find.descendant(of: find.byType(ElementIndexField), matching: find.byType(TextField));

  testWidgets('Index ignores composing Enter and applies Escape without deactivating', (tester) async {
    final session = _session()..setActive('a');
    await _show(tester, session);
    await tester.enterText(field, '  Draft  ');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '  Draft  ',
        selection: TextSelection.collapsed(offset: 7),
        composing: TextRange(start: 2, end: 7),
      ),
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(session.elementIndexLabel('a'), isNull);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    expect(session.activeId, 'a');
    expect(session.elementIndexLabel('a'), 'Draft');
    expect(tester.widget<TextField>(field).controller!.text, 'Draft');

    await _command(tester, LogicalKeyboardKey.keyZ);
    expect(session.elementIndexLabel('a'), isNull);
    expect(session.activeId, isNull);
  });

  testWidgets('Index applies to the original shape and before opening Explorer', (tester) async {
    final session = _session()..setActive('a');
    String? savedLabel;
    await _show(tester, session, onOpenLibrary: () async => savedLabel = session.elementIndexLabel('b'));

    await tester.enterText(field, 'First');
    expect(session.elementIndexLabel('a'), isNull);
    await tester.tapAt(const Offset(300, 240), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(session.activeId, 'b');
    expect(session.elementIndexLabel('a'), 'First');
    expect(session.elementIndexLabel('b'), isNull);

    await tester.enterText(field, 'Second');
    await _command(tester, LogicalKeyboardKey.keyP);
    expect(savedLabel, 'Second');
    expect(session.elementIndexLabel('b'), 'Second');
    expect((session.element('a')! as ShapeElementData).text, isEmpty);
    expect((session.element('b')! as ShapeElementData).text, isEmpty);
  });

  testWidgets('Index applies Enter once and never applies an outstanding draft on disposal', (tester) async {
    final session = _session()..setActive('a');
    var writes = 0;
    session.documentChanges.addListener(() => writes++);
    await _show(tester, session);
    await tester.enterText(field, 'First');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(session.elementIndexLabel('a'), 'First');
    expect(writes, 1);

    await tester.enterText(field, '  First ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(writes, 1);

    await tester.enterText(field, 'Discard on disposal');
    await tester.pumpWidget(const SizedBox.shrink());
    expect(writes, 1);
    expect(session.elementIndexLabel('a'), 'First');
  });
}

EditorSession _session() => testSession(
  CanvasDocument(
    background: CanvasBackgroundKind.plain,
    elements: [
      for (final (id, x) in [('a', 100.0), ('b', 250.0)])
        ShapeElementData(
          id: id,
          autoArrange: false,
          position: Offset(x, 200),
          size: const Size(100, 100),
          kind: ShapeKind.rectangle,
          strokeColor: Colors.black,
          fillColor: Colors.white,
          strokeWidth: 2,
        ),
    ],
  ),
);

Future<void> _show(WidgetTester tester, EditorSession session, {Future<void> Function()? onOpenLibrary}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: starlessLightThemeData.copyWith(platform: TargetPlatform.linux),
      home: CanvasPage(
        session: session,
        attachmentStore: TestAttachmentStore(),
        libraryPath: const ['Test'],
        onOpenLibrary: onOpenLibrary ?? () async {},
        onExportCanvas: () async => false,
        readClipboard: () async => (text: null, image: null),
        writeClipboardText: (_) async {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _command(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}
