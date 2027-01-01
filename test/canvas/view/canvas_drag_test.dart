// Verifies what the keyboard does while a drag is held: Escape undoes the drag and canvas commands wait.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/input/gestures/eraser_gesture.dart';
import 'package:elseplane/canvas/input/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/input/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_find_dialog.dart';
import 'package:elseplane/canvas/view/canvas_tool_options.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../test_helpers.dart';

void main() {
  // The drag starts on empty canvas, on the selected element's handle or on an object.
  for (final (name, :tool, :selected, :start, :alt) in <_Drag>[
    ('a marquee', tool: CanvasTool.select, selected: 'other', start: (_) => _empty, alt: false),
    ('a move', tool: CanvasTool.select, selected: 'other', start: (_) => _boxCenter, alt: false),
    ('an Alt-drag', tool: CanvasTool.select, selected: 'box', start: (_) => _boxCenter, alt: true),
    ('a resize', tool: CanvasTool.select, selected: 'box', start: _handle('shape-resize-handle'), alt: false),
    ('a rotation', tool: CanvasTool.select, selected: 'text', start: _handle('text-block-rotate-control'), alt: false),
    ('an arrow end', tool: CanvasTool.select, selected: 'arrow', start: _handle('arrow-end-handle'), alt: false),
    ('an arrow bend', tool: CanvasTool.select, selected: 'arrow', start: _handle('arrow-control-0-handle'), alt: false),
    ('an option slider', tool: CanvasTool.select, selected: 'box', start: _handle('discrete-slider'), alt: false),
    ('drawing', tool: CanvasTool.pen, selected: null, start: (_) => _empty, alt: false),
    ('erasing', tool: CanvasTool.eraser, selected: null, start: (_) => _boxCenter, alt: false),
  ]) {
    testWidgets('Escape during $name restores the canvas, selection and history', (tester) async {
      final session = await _pump(tester);
      final original = session.document.elements;
      // One step to undo and one to redo, both with the tool of the drag.
      session
        ..chooseTool(tool)
        ..move(['other'], const Offset(5, 0))
        ..finishOperation();
      final undoable = session.document.elements;
      session
        ..move(['other'], const Offset(0, 5))
        ..finishOperation();
      final redoable = session.document.elements;
      session.undo();
      if (selected != null) session.setSelection([selected]);
      await tester.pumpAndSettle();

      if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      final from = start(tester);
      final drag = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(40, 30));
      await drag.moveBy(const Offset(40, 30));
      final input = tester.element(find.byType(CanvasToolOptions)).read<CanvasInput>();
      expect(input.gesture, switch (tool) {
        CanvasTool.pen => isA<PenGesture>(),
        CanvasTool.eraser => isA<EraserGesture>(),
        _ when from == _empty => isA<MarqueeGesture>(),
        _ when name == 'an option slider' => isA<OptionsGesture>().having((g) => g.changed, 'changed', isTrue),
        _ => isA<WidgetGesture>().having((gesture) => gesture.transforming, 'transforming', isTrue),
      });
      if (alt) expect(session.document.elements, hasLength(undoable.length + 1));
      // Scrolling and reading go on during a drag, and are not part of it.
      canvasController(tester).scrollBy(const Offset(10, 20));
      session.setPdfPosition('pdf', _read);
      await pumpPastSave(tester);
      final viewport = session.document.viewport;
      expect(viewport.offset, const Offset(10, 20));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      List<CanvasElementData> withReading(List<CanvasElementData> elements) => [
        for (final value in elements)
          if (value is MediaElementData) value.withPdfPosition(_read) else value,
      ];
      void expectRestored() {
        expect(session.document.elements, withReading(undoable));
        expect(session.document.viewport, viewport);
        expect(session.selectedIds, {?selected});
        expect(session.tool, tool);
      }

      expectRestored();
      expect(input.gesture, isNull);
      await drag.moveBy(const Offset(40, 30));
      await drag.up();
      await tester.pumpAndSettle();
      expectRestored();

      session.redo();
      expect(session.document.elements, withReading(redoable));
      session
        ..undo()
        ..undo();
      expect(session.document.elements, withReading(original));
      await tester.pumpAndSettle();
      await pumpPastSave(tester);
    });
  }

  for (final button in ['delete', 'lock', 'arrange']) {
    for (final (name, interrupt) in <(String, Future<void> Function(WidgetTester, EditorSession))>[
      ('Escape', (tester, _) => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
      (
        'its object is deleted and restored',
        (_, session) async => session
          ..delete(['box'])
          ..undo()
          ..setSelection(['box']),
      ),
    ]) {
      testWidgets('a held $button button does nothing once $name, and keys still press it', (tester) async {
        final semantics = tester.ensureSemantics();
        final session = await _pump(tester)
          ..setSelection(['box']);
        await tester.pumpAndSettle();
        final control = find.byKey(ValueKey('shape-block-$button-control'));
        final elements = session.document.elements;
        bool acted() => switch (button) {
          'delete' => session.element('box') == null,
          'lock' => session.isLocked('box'),
          _ => find.text('Bring Forward').evaluate().isNotEmpty,
        };
        for (final activate in <Future<void> Function()>[
          () async {
            Focus.of(tester.element(find.descendant(of: control, matching: find.byType(Icon)))).requestFocus();
            await tester.pump();
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          },
          () async => tester.semantics.tap(
            find.semantics.byPredicate((node) => node.tooltip.toLowerCase() == button),
          ),
        ]) {
          final press = await tester.startGesture(tester.getCenter(control), kind: PointerDeviceKind.mouse);
          await tester.pump();
          await interrupt(tester, session);
          await tester.pump();
          await press.up();
          await tester.pumpAndSettle();
          expect(acted(), isFalse);
          expect(session.document.elements, elements);
          expect(session.selectedIds, {'box'});

          await activate();
          await tester.pumpAndSettle();
          expect(acted(), isTrue);
          if (button == 'arrange') {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          } else {
            session
              ..undo()
              ..setSelection(['box']);
          }
          await tester.pumpAndSettle();
        }
        await pumpPastSave(tester);
        semantics.dispose();
      });
    }
  }

  testWidgets('Escape selects the object whose typing the drag ended, and keeps the text', (tester) async {
    final session = await _pump(tester);
    for (final start in [_empty, _boxCenter]) {
      session
        ..editField((id: 'box', field: EditorField.markdown))
        ..setMarkdown('box', 'typed at $start');
      await tester.pumpAndSettle();
      // The edge of the shape is outside its label.
      final drag = await tester.startGesture(start == _empty ? start : _boxEdge, kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(40, 30));
      await tester.pump();
      expect(session.editing, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await drag.up();
      await tester.pumpAndSettle();
      expect(session.selectedIds, {'box'});
      final box = session.element('box')! as ShapeElementData;
      expect(box.text, 'typed at $start');
      expect(box.position, _box.position);
    }
    await pumpPastSave(tester);
  });

  // Closed code follows the pointer on its own, because its editor handles pointers itself.
  for (final (name, id, start, view) in [
    ('object', 'box', _boxCenter, ShapeElementView),
    ('closed code block', 'code', _codeCenter, CodeElementView),
  ]) {
    testWidgets('a dragged $name that scrolls out of view keeps its move as one undo step', (tester) async {
      final session = await _pump(tester);
      final input = tester.element(find.byType(CanvasToolOptions)).read<CanvasInput>();
      Offset position() => session.layout.body(session.element(id)!).topLeft;
      final original = position();
      final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(40, 30));
      await drag.moveBy(const Offset(40, 30));
      canvasController(tester).scrollBy(const Offset(20000, 0));
      await tester.pumpAndSettle();
      expect(find.byType(view), findsNothing);
      expect(input.gesture, isNull);
      await drag.moveBy(const Offset(40, 30));
      await drag.up();
      canvasController(tester).scrollBy(const Offset(-20000, 0));
      await tester.pumpAndSettle();
      expect(position(), original + const Offset(80, 60));

      session.undo();
      await tester.pumpAndSettle();
      expect(position(), original);
      await tester.dragFrom(start, const Offset(40, 30), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(position(), original + const Offset(40, 30));
      await pumpPastSave(tester);
    });
  }

  for (final (name, selected, start, alt) in [
    ('a marquee', 'other', (WidgetTester _) => _empty, false),
    ('a move', 'box', (WidgetTester _) => _boxCenter, false),
    ('an Alt-drag', 'box', (WidgetTester _) => _boxCenter, true),
    ('an arrow point drag', 'arrow', _handle('arrow-end-handle'), false),
    ('an option slider drag', 'box', _handle('discrete-slider'), false),
  ]) {
    testWidgets('canvas commands do nothing during $name and work after it', (tester) async {
      var clipboard = 0;
      final session = await _pump(tester, onClipboard: () => clipboard++);
      session
        ..move(['other'], const Offset(5, 0))
        ..finishOperation()
        ..setSelection([selected]);
      await tester.pumpAndSettle();
      final elements = session.document.elements.length;
      if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      final drag = await tester.startGesture(start(tester), kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(40, 30));
      if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      if (alt) expect(session.document.elements, hasLength(elements + 1));
      final input = tester.element(find.byType(CanvasToolOptions)).read<CanvasInput>();
      final gesture = input.gesture;
      final during = (session.document, session.interaction, session.tool);

      for (final (key, command) in [
        (LogicalKeyboardKey.delete, false),
        (LogicalKeyboardKey.keyV, true),
        (LogicalKeyboardKey.keyZ, true),
        (LogicalKeyboardKey.keyF, true),
      ]) {
        if (command) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        expect(await tester.sendKeyDownEvent(key), isTrue, reason: '${key.keyLabel} must not reach the browser');
        await tester.sendKeyUpEvent(key);
        if (command) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect((session.document, session.interaction, session.tool), during, reason: key.keyLabel);
        expect(input.gesture, same(gesture), reason: key.keyLabel);
      }
      expect(clipboard, 0);
      expect(find.byType(CanvasFindDialog), findsNothing);

      await drag.up();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      expect(session.tool, CanvasTool.pen);
      await tester.pumpAndSettle();
      await pumpPastSave(tester);
    });
  }
}

typedef _Drag = (
  String, {
  CanvasTool tool,
  String? selected,
  Offset Function(WidgetTester) start,
  bool alt,
});

Offset Function(WidgetTester) _handle(String key) =>
    (tester) => tester.getCenter(find.byKey(ValueKey(key)));

// ---------- Fixtures ----------

const _empty = Offset(230, 160);
const _boxCenter = Offset(350, 290);
const _codeCenter = Offset(1190, 600);
const _boxEdge = Offset(301, 290);
const PdfPosition _read = (page: 3, offset: 0.5, zoom: 1);

final _box = ShapeElementData(
  id: 'box',
  kind: ShapeKind.rectangle,
  position: const Offset(300, 250),
  size: const Size(100, 80),
  strokeColor: const ExactColor(0xff000000),
  fillColor: null,
  strokeWidth: 2,
);

Future<EditorSession> _pump(WidgetTester tester, {VoidCallback? onClipboard}) async {
  setViewSize(tester, const Size(1400, 900));
  await pumpCanvas(
    tester,
    TestLibraryStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          _box,
          _box.copyWith(id: 'other', position: const Offset(450, 250)),
          ArrowElementData(
            id: 'arrow',
            start: const Offset(700, 200),
            controls: const [Offset(750, 180)],
            end: const Offset(800, 200),
            color: const ExactColor(0xff000000),
            strokeStyle: ArrowStrokeStyle.solid,
            strokeWidth: 3,
          ),
          TextElementData(
            id: 'text',
            position: const Offset(300, 450),
            size: const Size(200, 100),
            markdown: 'text',
            style: const TextNodeStyle(fontFamily: 'Inter', color: ExactColor(0xff000000)),
          ),
          CodeElementData(
            id: 'code',
            position: const Offset(1050, 450),
            size: const Size(280, 240),
            language: CodeLanguage.dart,
            source: 'source',
            title: '',
            showLineNumbers: false,
          ),
          MediaElementData(
            id: 'pdf',
            position: const Offset(700, 440),
            width: 300,
            url: 'attachments/00000000-0000-4000-8000-000000000000.pdf',
            pdf: (title: 'pdf title', height: 200, position: initialPdfPosition),
          ),
        ],
      ),
    ),
    readClipboard: () async {
      onClipboard?.call();
      return (text: null, file: null);
    },
    writeClipboardText: (_) async => onClipboard?.call(),
  );
  await tester.pumpAndSettle();
  return canvasSession(tester);
}
