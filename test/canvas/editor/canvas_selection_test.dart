// Verifies selection, mixed group movement, and marquee behavior.

import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';

import '../test_helpers.dart';

void main() {
  testWidgets('a screen reader opens Code source and selects an Arrow', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCanvas(
      tester,
      TestLibraryStore(
        CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [
            CodeElementData(
              id: 'code',
              position: const Offset(100, 150),
              size: const Size(400, 240),
              language: CodeLanguage.dart,
              source: '',
              title: 'Snippet',
              showLineNumbers: false,
            ),
            ArrowElementData(
              id: 'arrow',
              start: const Offset(500, 200),
              end: const Offset(700, 300),
              controls: const [Offset(600, 250)],
              color: const ExactColor(0xff000000),
              strokeStyle: ArrowStrokeStyle.solid,
              strokeWidth: 2,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);

    // The toolbar has a button with the same label.
    tester.semantics.tap(find.semantics.byPredicate((node) => node.label == 'Arrow' && !node.flagsCollection.isButton));
    await tester.pumpAndSettle();
    expect(session.selectedIds, {'arrow'});
    expect(session.editing, isNull);

    tester.semantics.tap(find.semantics.byLabel('Snippet'));
    await tester.pumpAndSettle();
    expect(session.editing, (id: 'code', field: EditorField.source));
    semantics.dispose();
  });

  testWidgets('primary+A selects and deletes offscreen mixed children', (
    tester,
  ) async {
    final store = TestLibraryStore();
    await pumpElseplaneApp(tester, libraryStore: store);

    await placeTextBlock(tester, const Offset(40, 520));
    final text = textBlock(tester);
    final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas));
    text.moveBy(const Offset(10000, 10000) - text.canvasPosition);
    await tester.pump();

    await _drawStroke(tester);
    await placeCodeBlock(tester, const Offset(120, 140));
    await tester.pump(const Duration(milliseconds: 100));

    final code = codeBlock(tester);
    final stroke = tester.widget<PenElementView>(find.byType(PenElementView)).resources;
    final visibleIds = canvas.controller.widgetsWithScreenPositions().map((child) => child.id).toList();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pump();
    expect(canvasSession(tester).tool, CanvasTool.pen);
    await pressCommand(tester, LogicalKeyboardKey.keyA);
    expect(canvasSession(tester).tool, CanvasTool.select);

    expect(text.selected, isTrue);
    expect(code.selected, isTrue);
    expect(stroke.selected, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    await tester.pump();

    expect(find.byType(TextElementView), findsNothing);
    expect(find.byType(CodeElementView), findsNothing);
    expect(find.byType(PenElementView), findsNothing);
    expect(canvas.controller.hasChild(text.data.id), isFalse);
    for (final id in visibleIds) {
      expect(canvas.controller.hasChild(id), isFalse);
    }
    await pumpPastSave(tester);
    expect(store.persisted!.elements, isEmpty);

    // Deleting again with nothing left must not fail.
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
  });

  testWidgets('ctrl-click selects several blocks without typing in them', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);

    await placeTextBlock(tester, const Offset(40, 350));
    await placeCodeBlock(tester, const Offset(120, 140));
    await tester.pump(const Duration(milliseconds: 100));

    final text = textBlock(tester);
    final code = codeBlock(tester);
    final textTapPosition = _exposedText(tester);
    final codeSurfaceCenter = tester.getCenter(
      find.byKey(const ValueKey('code-block-surface')),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(code.showControls, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tapAt(textTapPosition, kind: PointerDeviceKind.mouse);
    await tester.pump();
    // Code was being typed in, so it stays selected.
    expect(text.selected, isTrue);
    expect(code.selected, isTrue);
    expect(text.showControls, isFalse);
    expect(code.showControls, isFalse);
    await tester.tapAt(codeSurfaceCenter, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(text.selected, isTrue);
    expect(text.showControls, isTrue);
    expect(code.selected, isFalse);
    await tester.tapAt(codeSurfaceCenter, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(text.selected, isTrue);
    expect(code.selected, isTrue);
    expect(text.editing, isFalse);
    expect(text.field.focusNode.hasFocus, isFalse);
    expect(code.focusNode.hasFocus, isFalse);
    final selectedSemantics = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.selected == true,
    );
    expect(
      find.descendant(of: find.byType(TextElementView), matching: selectedSemantics),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(CodeElementView), matching: selectedSemantics),
      findsOneWidget,
    );

    await tester.tapAt(textTapPosition, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(text.showControls, isTrue);
    expect(code.showControls, isFalse);
    expect(text.editing, isTrue);
    expect(text.selected, isFalse);
    expect(code.selected, isFalse);

    await tester.tapAt(const Offset(20, 300), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(text.selected, isFalse);
    expect(code.selected, isFalse);
  });

  for (final cancel in [false, true]) {
    testWidgets('inactive media moves its selected group under zoom with cancellation $cancel', (tester) async {
      const mediaPosition = Offset(120, 150);
      const textPosition = Offset(480, 350);
      final document = CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          MediaElementData(id: 'media', position: mediaPosition, width: 400, url: ''),
          TextElementData(
            id: 'text',
            position: textPosition,
            size: const Size(280, 120),
            markdown: 'Group member',
            style: const TextNodeStyle(fontFamily: 'Inter'),
          ),
        ],
      );
      await pumpCanvas(tester, TestLibraryStore(document));
      final media = mediaBlock(tester);
      final text = textBlock(tester);
      final controller = canvasController(tester)..updateScalebyDelta(-0.5, focalPoint: Offset.zero);
      media.session.setSelection(['media', 'text']);
      await tester.pump();

      const delta = Offset(60, 30);
      final drag = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('media-url-panel'))),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(delta);
      await tester.pump();
      if (cancel) {
        await drag.cancel();
      } else {
        await drag.up();
      }
      await tester.pumpAndSettle();
      expect(media.data.position, mediaPosition + delta / controller.scale);
      expect(text.data.position, textPosition + delta / controller.scale);
      expect(media.session.selectedIds, {'media', 'text'});
      expect(media.showControls, isFalse);
      expect(media.focusNode.hasFocus, isFalse);

      media.session.undo();
      await tester.pumpAndSettle();
      expect(media.data.position, mediaPosition);
      expect(text.data.position, textPosition);
    });
  }

  testWidgets('dragging a selected mixed group moves once under zoom', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);

    await placeTextBlock(tester, const Offset(40, 520));
    await _drawStroke(tester);
    await placeCodeBlock(tester, const Offset(120, 140));
    await tester.pump(const Duration(milliseconds: 100));

    final textFinder = find.byType(TextElementView);
    final codeFinder = find.byType(CodeElementView);
    final strokeFinder = find.byType(PenElementView);
    final text = tester.widget<TextElementView>(textFinder).resources;
    final code = tester.widget<CodeElementView>(codeFinder).resources;
    final stroke = tester.widget<PenElementView>(strokeFinder).resources;
    final controller = canvasController(tester)..updateScalebyDelta(-0.5, focalPoint: Offset.zero);
    text.rotate(math.pi / 6);
    await tester.pump();
    final originalPositions = [text.canvasPosition, code.canvasPosition, stroke.canvasPosition];
    final textPosition = tester.getTopLeft(textFinder);
    final codePosition = tester.getTopLeft(codeFinder);
    final strokePosition = tester.getTopLeft(strokeFinder);

    await controlClickAt(tester, tester.getCenter(find.byKey(const ValueKey('text-markdown-preview-surface'))));
    await controlClickAt(tester, tester.getCenter(strokeFinder));

    // Code was being typed in, so it stays selected.
    expect(text.selected, isTrue);
    expect(code.selected, isTrue);
    expect(stroke.selected, isTrue);

    final order = controller.childOrder;
    const delta = Offset(48, 36);
    await tester.drag(strokeFinder, delta, kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(tester.getTopLeft(textFinder), textPosition + delta);
    expect(tester.getTopLeft(codeFinder), codePosition + delta);
    expect(tester.getTopLeft(strokeFinder), strokePosition + delta);
    expect(text.selected, isTrue);
    expect(code.selected, isTrue);
    expect(stroke.selected, isTrue);
    expect(controller.childOrder, order);
    for (var index = 0; index < 3; index++) {
      final model = <ElementResources>[text, code, stroke][index];
      expect(model.canvasPosition, originalPositions[index] + delta / controller.scale);
      expect(controller.getInfo(model.data.id).gsPosition, model.canvasPosition);
    }

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('dragging an unselected object selects only that object and moves it alone', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);

    await placeTextBlock(tester, const Offset(40, 350));
    await placeCodeBlock(tester, const Offset(120, 140));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    final textFinder = find.byType(TextElementView);
    final codeFinder = find.byType(CodeElementView);
    final text = tester.widget<TextElementView>(textFinder).resources;
    final code = tester.widget<CodeElementView>(codeFinder).resources;
    final preview = find.byKey(const ValueKey('code-block-preview-surface'));

    await controlClickAt(tester, _exposedText(tester));
    expect(text.selected, isTrue);
    expect(code.selected, isFalse);

    final textPosition = tester.getTopLeft(textFinder);
    final codePosition = tester.getTopLeft(codeFinder);
    const delta = Offset(72, 44);
    await tester.drag(preview, delta, kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(tester.getTopLeft(textFinder), textPosition);
    expect(tester.getTopLeft(codeFinder), codePosition + delta);
    expect(text.selected, isFalse);
    expect(code.selected, isTrue);
    expect(code.editing, isFalse);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('drag marquee selects overlaps and ctrl toggles hits', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);

    await placeTextBlock(tester, const Offset(40, 520));
    await placeTextBlock(tester, const Offset(500, 520));
    await _drawStroke(tester);
    await placeCodeBlock(tester, const Offset(120, 140));
    await tester.pump(const Duration(milliseconds: 100));

    final texts = tester
        .widgetList<TextElementView>(find.byType(TextElementView))
        .map((block) => block.resources)
        .toList();
    final insideText = texts.singleWhere(
      (model) => model.data.position.dx == 40,
    );
    final outsideText = texts.singleWhere(
      (model) => model.data.position.dx == 500,
    );
    final code = codeBlock(tester);
    final stroke = tester.widget<PenElementView>(find.byType(PenElementView)).resources;

    final marquee = await tester.startGesture(
      const Offset(20, 590),
      kind: PointerDeviceKind.mouse,
    );
    await marquee.moveTo(const Offset(380, 490));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('drag-selection-marquee')),
      findsOneWidget,
    );
    expect(insideText.editing, isFalse);
    expect(code.focusNode.hasFocus, isFalse);

    await marquee.up();
    await tester.pump();
    expect(insideText.selected, isTrue);
    expect(code.selected, isTrue);
    expect(stroke.selected, isTrue);
    expect(outsideText.selected, isFalse);
    expect(
      find.byKey(const ValueKey('drag-selection-marquee')),
      findsNothing,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tapAt(const Offset(640, 546), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(outsideText.selected, isTrue);

    final toggleMarquee = await tester.startGesture(
      const Offset(20, 590),
      kind: PointerDeviceKind.mouse,
    );
    await toggleMarquee.moveTo(const Offset(380, 490));
    await toggleMarquee.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(insideText.selected, isFalse);
    expect(code.selected, isFalse);
    expect(stroke.selected, isFalse);
    expect(outsideText.selected, isTrue);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('marquee uses rotated bounds after pointer drag threshold', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);
    await placeCodeBlock(tester, const Offset(200, 200));

    final model = codeBlock(tester)
      ..setSize(const Size(400, 200))
      ..rotate(math.pi / 4);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    final tinyDrag = await tester.startGesture(
      const Offset(700, 500),
      kind: PointerDeviceKind.mouse,
    );
    await tinyDrag.moveBy(const Offset(1, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('drag-selection-marquee')), findsNothing);
    await tinyDrag.up();

    final unrotatedCorner = await tester.startGesture(
      const Offset(560, 210),
      kind: PointerDeviceKind.mouse,
    );
    await unrotatedCorner.moveTo(const Offset(590, 240));
    await unrotatedCorner.up();
    expect(model.selected, isFalse);

    final rotatedCorner = await tester.startGesture(
      const Offset(350, 100),
      kind: PointerDeviceKind.mouse,
    );
    await rotatedCorner.moveTo(const Offset(390, 160));
    await rotatedCorner.up();
    expect(model.selected, isTrue);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('canvas shortcuts do nothing while an open field has lost keyboard focus', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);
    await placeTextBlock(tester, const Offset(120, 200));
    final session = canvasSession(tester);
    final field = session.editing;
    expect(field, isNotNull);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
    final elements = session.document.elements;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    await tester.pump();

    expect(session.editing, field);
    expect(session.tool, CanvasTool.select);
    expect(session.document.elements, elements);
    await pumpPastSave(tester);
  });
}

/// A point on the text block that the overlapping code block leaves exposed.
Offset _exposedText(WidgetTester tester) =>
    tester.getTopLeft(find.byKey(const ValueKey('text-markdown-preview-surface'))) + const Offset(32, 32);

Future<void> _drawStroke(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
  await tester.pump();
  await tester.dragFrom(const Offset(350, 540), const Offset(50, 20), kind: PointerDeviceKind.mouse);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
}
