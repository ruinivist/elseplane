// Verifies erasing overlapping elements and saving completed edits.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';

import '../test_helpers.dart';

void main() {
  testWidgets('eraser scrubs every overlapping element and saves', (
    tester,
  ) async {
    PenElementData stroke(String id, Offset position) => PenElementData(
      id: id,
      position: position,
      size: const Size(100, 100),
      hitSlop: 6,
      color: const Color(0xff000000),
      width: 3,
      points: const [
        PenPointData(Offset(0, 50), pressure: 0.5),
        PenPointData(Offset(100, 50), pressure: 0.5),
      ],
    );

    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      outline: [
        CanvasOutlineNode(
          elementId: 'text-overlap',
          children: [CanvasOutlineNode(elementId: 'text-safe')],
        ),
      ],
      elements: [
        TextElementData(
          id: 'text-overlap',
          position: const Offset(100, 250),
          width: 280,
          height: 100,
          markdown: 'overlap',
          style: const TextNodeStyle(
            fontFamily: 'Source Serif 4',
            color: Color(0xff201C1A),
          ),
        ),
        CodeElementData(
          id: 'code-overlap',
          position: const Offset(100, 250),
          size: const Size(280, 240),
          language: CodeLanguage.dart,
          source: '',
          title: '',
          showLineNumbers: true,
        ),
        stroke('pen-overlap', const Offset(100, 250)),
        ArrowElementData(
          id: 'arrow-overlap',
          start: const Offset(100, 300),
          controls: const [Offset(150, 300)],
          end: const Offset(200, 300),
          color: const Color(0xff000000),
          strokeStyle: ArrowStrokeStyle.solid,
          strokeWidth: 2,
        ),
        TextElementData(
          id: 'text-drag',
          position: const Offset(500, 250),
          width: 160,
          height: 100,
          markdown: 'drag',
          style: const TextNodeStyle(
            fontFamily: 'Source Serif 4',
            color: Color(0xff201C1A),
          ),
        ),
        TextElementData(
          id: 'text-safe',
          position: const Offset(500, 450),
          width: 160,
          height: 100,
          markdown: 'surviving child',
          style: const TextNodeStyle(fontFamily: 'Source Serif 4'),
        ),
        stroke('pen-safe', const Offset(100, 450)),
      ],
    );
    final store = TestLibraryStore(document);
    await pumpCanvas(tester, store);

    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.tap(find.byKey(const ValueKey('toolbar-erase')));
    await tester.pump();
    final erase = await tester.startGesture(
      const Offset(150, 300),
      kind: PointerDeviceKind.mouse,
    );
    await erase.moveTo(const Offset(550, 300));
    await erase.up();
    await tester.pump();

    expect(tester.widget<TextElementView>(find.byType(TextElementView)).data.id, 'text-safe');
    expect(find.byType(CodeElementView), findsNothing);
    expect(find.byType(ArrowElementView), findsNothing);
    expect(find.byType(PenElementView), findsOneWidget);
    expect(
      tester.widget<PenElementView>(find.byType(PenElementView)).resources.data.id,
      'pen-safe',
    );

    final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    final pan = await tester.startGesture(
      const Offset(150, 500),
      kind: PointerDeviceKind.mouse,
    );
    await pan.moveBy(const Offset(40, 20));
    await pan.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(canvas.controller.offset, isNot(Offset.zero));
    expect(find.byType(PenElementView), findsOneWidget);

    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    final saved = store.persisted!;
    expect(saved.elements.map((element) => element.id), ['text-safe', 'pen-safe']);
    expect(saved.outline, [CanvasOutlineNode(elementId: 'text-safe')]);
    expect(saved.viewport, (offset: canvas.controller.offset, scale: canvas.controller.scale));

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    await pumpPastSave(tester);
    expect(store.persisted, document.copyWith(viewport: saved.viewport));
  });

  for (final (name, element) in [
    (
      'an arrow',
      ArrowElementData(
        id: 'line',
        start: const Offset(100, 200),
        controls: const [Offset(200, 300)],
        end: const Offset(300, 400),
        color: const Color(0xff000000),
        strokeStyle: ArrowStrokeStyle.solid,
        strokeWidth: 2,
      ),
    ),
    (
      'a pen stroke',
      PenElementData(
        id: 'line',
        position: const Offset(100, 200),
        size: const Size(200, 200),
        hitSlop: 6,
        color: const Color(0xff000000),
        width: 3,
        points: const [PenPointData(Offset.zero, pressure: 0.5), PenPointData(Offset(200, 200), pressure: 0.5)],
      ),
    ),
  ]) {
    testWidgets('eraser removes $name only along its line', (tester) async {
      await pumpCanvas(
        tester,
        TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [element])),
      );
      final session = canvasSession(tester)..chooseTool(CanvasTool.eraser);
      canvasController(tester)
        ..updateScalebyDelta(0.25, focalPoint: Offset.zero)
        ..scrollBy(const Offset(20, 30));
      await tester.pumpAndSettle();
      Offset onScreen(Offset position) {
        final canvas = canvasController(tester);
        return (position - canvas.offset) * canvas.scale;
      }

      for (final beside in const [Offset(260, 240), Offset(140, 360)]) {
        await tester.tapAt(onScreen(beside), kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(session.document.elements, [element]);
      }
      await tester.tapAt(onScreen(const Offset(200, 300)), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(session.document.elements, isEmpty);
      await pumpPastSave(tester);
    });
  }

  for (final (name, front, hit) in [
    (
      'empty corner of an ellipse',
      ShapeElementData(
        id: 'front',
        position: const Offset(220, 220),
        size: const Size(200, 200),
        kind: ShapeKind.ellipse,
        strokeColor: const Color(0xff000000),
        strokeWidth: 2,
        fillColor: null,
      ),
      const Offset(228, 228),
    ),
    (
      'hidden title strip of a Code block',
      CodeElementData(
        id: 'front',
        position: const Offset(220, 220 + elementTitleHeight),
        size: const Size(280, 240),
        language: CodeLanguage.dart,
        source: '',
        title: '',
        showLineNumbers: true,
      ),
      const Offset(260, 220 + elementTitleHeight / 2),
    ),
    (
      'hidden title strip of a PDF',
      MediaElementData(
        id: 'front',
        position: const Offset(220, 220 + elementTitleHeight),
        width: 300,
        url: 'attachments/00000000-0000-4000-8000-000000000000.pdf',
        pdf: (title: '', height: 200, position: initialPdfPosition),
      ),
      const Offset(260, 220 + elementTitleHeight / 2),
    ),
  ]) {
    testWidgets('click, Ctrl-click and eraser pass through $name', (tester) async {
      final behind = ShapeElementData(
        id: 'behind',
        position: const Offset(200, 200),
        size: const Size(340, 300),
        kind: ShapeKind.rectangle,
        strokeColor: const Color(0xff000000),
        strokeWidth: 2,
        fillColor: const Color(0xffffffff),
        autoArrange: false,
      );
      await pumpCanvas(
        tester,
        TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [behind, front])),
      );
      final session = canvasSession(tester);

      await tester.tapAt(hit, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(session.selectedIds, {'behind'}, reason: 'plain click');

      session.setSelection(const []);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.tapAt(hit, kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(session.selectedIds, {'behind'}, reason: 'Ctrl-click');

      session.chooseTool(CanvasTool.eraser);
      await tester.pumpAndSettle();
      await tester.tapAt(hit, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(session.document.elements.map((element) => element.id), ['front'], reason: 'eraser');
      await pumpPastSave(tester);
    });
  }
}
