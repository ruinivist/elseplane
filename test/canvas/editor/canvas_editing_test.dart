// Verifies what closes an open text field and how its typing is grouped for undo.
// Exercises real fields on a mounted canvas.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers.dart';

void main() {
  // ---------- Undo grouping ----------

  // The inactive Code preview acts before the canvas sees the release, every other element after it.
  for (final next in ['empty canvas', 'shape', 'code']) {
    testWidgets('typing, then clicking $next, is one undo step', (tester) async {
      final editor = await _pump(tester);
      await clickAt(tester, _text);
      await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'typed');
      await clickAt(tester, switch (next) {
        'shape' => _shape,
        'code' => _codeBody,
        _ => _empty,
      });
      expect((editor.element('text')! as TextElementData).markdown, 'typed');
      expect(editor.activeId, next == 'empty canvas' ? isNull : next);
      expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
      expect(_undoAll(editor), 1);
      expect((editor.element('text')! as TextElementData).markdown, 'text');
    });
  }

  testWidgets('typing in one element after another adds one step for each', (tester) async {
    final editor = await _pump(tester);
    await clickAt(tester, _text);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'typed');
    await clickAt(tester, _codeBody);
    codeBlock(tester).controller.text = 'typed';
    await clickAt(tester, _text);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'typed again');
    await clickAt(tester, _empty);

    editor.undo();
    expect((editor.element('text')! as TextElementData).markdown, 'typed');
    expect((editor.element('code')! as CodeElementData).source, 'typed');
    editor.undo();
    expect((editor.element('code')! as CodeElementData).source, 'code');
    expect(_undoAll(editor), 1);
  });

  for (final handle in ['shape-block-handle', 'shape-resize-handle']) {
    testWidgets('typing in a shape, then dragging its $handle, is two undo steps', (tester) async {
      final editor = await _pump(tester);
      final original = editor.element('shape')! as ShapeElementData;
      await _openShapeLabel(tester);
      await tester.enterText(find.byKey(const ValueKey('shape-text-editor')), 'typed');
      final drag = await _drag(tester, handle);
      await drag.up();
      await tester.pumpAndSettle();
      final dragged = editor.element('shape')! as ShapeElementData;
      expect((dragged.position, dragged.size), isNot((original.position, original.size)));

      editor.undo();
      expect(editor.element('shape'), original.copyWith(text: 'typed'));
      expect(_undoAll(editor), 1);
      expect(editor.element('shape'), original);
    });
  }

  testWidgets('switching between code source and title starts a new undo step', (tester) async {
    final editor = await _pump(tester);
    await clickAt(tester, _codeBody);
    expect(editor.editing, (id: 'code', field: EditorField.source));
    codeBlock(tester).controller.text = 'source';
    final title = find.byKey(const ValueKey('code-title-input'));
    await clickAt(tester, tester.getCenter(title));
    expect(editor.editing, (id: 'code', field: EditorField.title));
    await tester.enterText(title, 'title');
    await clickAt(tester, _codeBody);
    expect(editor.editing, (id: 'code', field: EditorField.source));
    codeBlock(tester).controller.text = 'source again';
    await clickAt(tester, _empty);

    (String, String) content() {
      final code = editor.element('code')! as CodeElementData;
      return (code.source, code.title);
    }

    editor.undo();
    expect(content(), ('source', 'title'));
    editor.undo();
    expect(content(), ('source', 'name'));
    expect(_undoAll(editor), 1);
    expect(content(), ('code', 'name'));
  });

  testWidgets('opening and leaving fields without typing adds no undo step', (tester) async {
    final editor = await _pump(tester);
    final document = editor.document;
    for (final position in [_text, _codeBody, _shape, _text, _empty]) {
      await clickAt(tester, position);
    }
    await _openShapeLabel(tester);
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('shape-block-handle'))));
    await clickAt(tester, _empty);
    expect(editor.document, document);
    expect(_undoAll(editor), 0);
  });
}

// ---------- Helpers ----------

const _empty = Offset(800, 600);
const _text = Offset(200, 130);
const _shape = Offset(540, 130);
const _codeBody = Offset(300, 420);

Future<EditorSession> _pump(WidgetTester tester) async {
  setViewSize(tester, const Size(1400, 900));
  await pumpCanvas(
    tester,
    TestLibraryStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          TextElementData(
            id: 'text',
            position: const Offset(100, 100),
            width: 240,
            height: null,
            markdown: 'text',
            style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
            autoArrange: false,
          ),
          ShapeElementData(
            id: 'shape',
            position: const Offset(460, 80),
            size: const Size(160, 100),
            kind: ShapeKind.rectangle,
            strokeColor: const Color(0xff000000),
            strokeWidth: 2,
            fillColor: const Color(0xffffffff),
            autoArrange: false,
          ),
          CodeElementData(
            id: 'code',
            position: const Offset(100, 300),
            size: const Size(400, 240),
            language: CodeLanguage.dart,
            source: 'code',
            title: 'name',
            showLineNumbers: false,
            autoArrange: false,
          ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
  return canvasSession(tester);
}

Future<void> _openShapeLabel(WidgetTester tester) => _doubleClick(tester, _shape);

Future<void> _doubleClick(WidgetTester tester, Offset position) async {
  for (final start in [1000, 1100]) {
    final click = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await click.down(position, timeStamp: Duration(milliseconds: start));
    await click.up(timeStamp: Duration(milliseconds: start + 20));
    await tester.pump(const Duration(milliseconds: 80));
  }
  await tester.pumpAndSettle();
}

Future<TestGesture> _drag(WidgetTester tester, String handle) async {
  final drag = await tester.startGesture(
    tester.getCenter(find.byKey(ValueKey(handle))),
    kind: PointerDeviceKind.mouse,
  );
  await drag.moveBy(const Offset(30, 20));
  await drag.moveBy(const Offset(30, 20));
  return drag;
}

/// Undoes everything and returns how many steps that took.
int _undoAll(EditorSession session) {
  var steps = 0;
  while (true) {
    final generation = session.restorationGeneration;
    session.undo();
    if (session.restorationGeneration == generation) return steps;
    steps++;
  }
}
