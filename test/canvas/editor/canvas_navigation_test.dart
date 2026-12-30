// Verifies mouse and keyboard canvas navigation.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/gestures/pan_gesture.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:provider/provider.dart';

import '../test_helpers.dart';

void main() {
  group('pointer navigation', () {
    testWidgets('right and middle drag pan over block controls', (tester) async {
      await tester.pumpWidget(testElseplaneApp());
      await tester.pump();
      await placeCodeBlock(tester, const Offset(120, 140));

      final block = find.byType(CodeElementView);
      final model = tester.widget<CodeElementView>(block).resources;
      final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas));
      final originalGridPosition = canvas.controller.widgetsWithScreenPositions().single.gsPosition;

      final rightDrag = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('code-block-surface'))),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await rightDrag.moveBy(const Offset(80, 60));
      await rightDrag.up();
      await tester.pump();

      expect(canvas.controller.offset, isNot(Offset.zero));
      expect(model.selected, isFalse);
      expect(
        canvas.controller.widgetsWithScreenPositions().single.gsPosition,
        originalGridPosition,
      );

      final offsetAfterRightDrag = canvas.controller.offset;
      final originalSize = model.size;
      final middleDrag = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey('code-block-resize-handle')),
        ),
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await middleDrag.moveBy(const Offset(40, 30));
      await middleDrag.up();
      await tester.pump();

      expect(canvas.controller.offset, isNot(offsetAfterRightDrag));
      expect(model.size, originalSize);

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('right drag pans instead of drawing in Draw mode', (
      tester,
    ) async {
      await tester.pumpWidget(testElseplaneApp());
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
      await tester.pump();

      final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas));
      final rightDrag = await tester.startGesture(
        const Offset(300, 500),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await rightDrag.moveBy(const Offset(80, 60));
      await rightDrag.up();
      await tester.pump();

      expect(canvas.controller.offset, isNot(Offset.zero));
      expect(find.byType(PenElementView), findsNothing);
    });

    testWidgets('space temporarily hands dragging back to the canvas', (
      tester,
    ) async {
      await tester.pumpWidget(testElseplaneApp());
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(find.byKey(const ValueKey('pen-preview')), findsOneWidget);
      await tester.dragFrom(
        const Offset(100, 200),
        const Offset(80, 40),
        kind: PointerDeviceKind.mouse,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(find.byType(PenElementView), findsNothing);

      await tester.dragFrom(
        const Offset(100, 200),
        const Offset(80, 40),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(find.byType(PenElementView), findsOneWidget);
    });

    for (final (tool, button) in const [
      (CanvasTool.text, 'toolbar-text'),
      (CanvasTool.code, 'toolbar-code'),
      (CanvasTool.media, 'toolbar-media'),
      (CanvasTool.frame, 'toolbar-frame'),
      (CanvasTool.shape, 'toolbar-shape'),
      (CanvasTool.pen, 'toolbar-draw'),
      (CanvasTool.eraser, 'toolbar-erase'),
      (CanvasTool.arrow, 'toolbar-arrow'),
    ]) {
      testWidgets('space drag with ${tool.name} only pans', (tester) async {
        final (:session, :controller) = await _pumpNavigation(tester, button);
        final elements = session.document.elements;
        void expectOnlyPanned() {
          expect(find.byKey(const ValueKey('drag-selection-marquee')), findsNothing);
          expect(session.selectedIds, isEmpty);
          expect(session.controlsId, isNull);
          expect(session.tool, tool);
          expect(session.document.elements, elements);
          final input = tester.element(find.byType(LazyCanvas)).read<CanvasInput>();
          expect(input.gesture, anyOf(isNull, isA<PanGesture>()));
        }

        for (final (place, start) in [
          ('empty canvas', () => const Offset(100, 200)),
          ('a block', () => tester.getCenter(find.byType(TextElementView))),
          ('a frame header', () => tester.getCenter(find.byType(BlockTitleTab))),
        ]) {
          controller.scrollBy(-controller.offset);
          await tester.pumpAndSettle();
          final before = controller.offset;
          await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
          await tester.pump();
          final drag = await tester.startGesture(start(), kind: PointerDeviceKind.mouse);
          await drag.moveBy(const Offset(40, 20));
          await drag.moveBy(const Offset(40, 20));
          await tester.pump();
          expect(controller.offset, isNot(before), reason: place);
          expectOnlyPanned();

          // The press keeps its meaning when Space is released before the button.
          await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
          await tester.pump();
          await drag.moveTo(tester.getCenter(find.byType(TextElementView)));
          await tester.pump();
          expectOnlyPanned();
          await drag.up();
          await tester.pumpAndSettle();
          expectOnlyPanned();
        }

        final offset = controller.offset;
        await tester.dragFrom(
          tester.getCenter(find.byType(TextElementView)),
          const Offset(200, 140),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(controller.offset, offset);
        if (tool == CanvasTool.eraser) {
          expect(session.element('text'), isNull);
        } else {
          expect(session.document.elements, hasLength(elements.length + 1));
        }
        await _settleFocus(tester);
      });
    }

    // These press without a frame after the key, because the next press must already follow it.
    testWidgets('a press right after space changes follows the key', (tester) async {
      final (:session, :controller) = await _pumpNavigation(tester, 'toolbar-erase');
      final block = tester.getCenter(find.byType(TextElementView));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.dragFrom(block, const Offset(80, 40), kind: PointerDeviceKind.mouse);
      expect(session.element('text'), isNotNull);
      final panned = controller.offset;
      expect(panned, isNot(Offset.zero));

      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.dragFrom(block + const Offset(80, 40), const Offset(20, 10), kind: PointerDeviceKind.mouse);
      expect(session.element('text'), isNull);
      expect(controller.offset, panned);
      await tester.pumpAndSettle();
    });

    for (final from in [CanvasTool.shape, CanvasTool.select]) {
      testWidgets('space held since ${from.name} still pans after choosing Eraser', (tester) async {
        final (:session, :controller) = await _pumpNavigation(tester);
        session.chooseTool(from);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
        expect(session.tool, CanvasTool.eraser);
        await tester.pump();
        final block = tester.getCenter(find.byType(TextElementView));
        await tester.dragFrom(block, const Offset(80, 40), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(session.element('text'), isNotNull);
        expect(controller.offset, isNot(Offset.zero));

        await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
        final offset = controller.offset;
        await tester.dragFrom(
          tester.getCenter(find.byType(TextElementView)),
          const Offset(20, 10),
          kind: PointerDeviceKind.mouse,
        );
        expect(session.element('text'), isNull);
        expect(controller.offset, offset);
        await tester.pumpAndSettle();
      });
    }

    testWidgets('secondary drags pan in a drawing tool and secondary clicks do nothing', (tester) async {
      final (:session, :controller) = await _pumpNavigation(tester, 'toolbar-shape');
      final elements = session.document.elements;
      final block = tester.getCenter(find.byType(TextElementView));
      await tester.tapAt(block, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('Paste'), findsNothing);
      expect(controller.offset, Offset.zero);

      await tester.dragFrom(block, const Offset(80, 40), buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(controller.offset, isNot(Offset.zero));
      expect(session.document.elements, elements);
      expect(session.tool, CanvasTool.shape);
    });

    testWidgets('space drag in Select keeps its normal meaning', (tester) async {
      final (:session, :controller) = await _pumpNavigation(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pump();

      final marquee = await tester.startGesture(const Offset(100, 180), kind: PointerDeviceKind.mouse);
      await marquee.moveBy(const Offset(40, 20));
      await marquee.moveBy(const Offset(40, 20));
      await tester.pump();
      expect(find.byKey(const ValueKey('drag-selection-marquee')), findsOneWidget);
      await marquee.up();
      await tester.pump();

      final block = session.element('text')! as TextElementData;
      await tester.dragFrom(
        tester.getCenter(find.byType(TextElementView)),
        const Offset(80, 40),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect((session.element('text')! as TextElementData).position, isNot(block.position));
      expect(controller.offset, Offset.zero);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    });

    testWidgets('space pressed while drawing keeps the drawing', (tester) async {
      final (:session, :controller) = await _pumpNavigation(tester, 'toolbar-shape');
      final drag = await tester.startGesture(const Offset(100, 380), kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(50, 30));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await drag.moveBy(const Offset(50, 30));
      await drag.up();
      await tester.pump();

      expect(controller.offset, Offset.zero);
      expect(session.tool, CanvasTool.select);
      expect(session.document.elements.whereType<ShapeElementData>().single.size, const Size(100, 60));

      // Returning to Select ends Space panning even before the key is released.
      await tester.dragFrom(const Offset(700, 100), const Offset(-40, 40), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(controller.offset, Offset.zero);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await _settleFocus(tester);
    });

    testWidgets('a focused field owns space but not its release', (tester) async {
      final (:session, :controller) = await _pumpNavigation(tester, 'toolbar-arrow');
      await tester.tap(find.byKey(const ValueKey('color-picker-toggle')));
      await tester.pumpAndSettle();
      Future<void> expectDraws(Offset start) async {
        final count = session.document.elements.length;
        await tester.dragFrom(start, const Offset(80, 40), kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(controller.offset, Offset.zero);
        expect(session.document.elements, hasLength(count + 1));
        session.chooseTool(CanvasTool.arrow);
        await tester.pump();
      }

      // Space held on the canvas ends even if a field took focus before the release.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await expectDraws(const Offset(100, 380));

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await expectDraws(const Offset(100, 480));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await _settleFocus(tester);
    });
  });
}

/// Opens a canvas with a block and a frame, then chooses the tool behind [button].
Future<({EditorSession session, LazyCanvasController controller})> _pumpNavigation(
  WidgetTester tester, [
  String? button,
]) async {
  final document = CanvasDocument(
    background: CanvasBackgroundKind.plain,
    elements: [
      TextElementData(
        id: 'text',
        position: const Offset(140, 180),
        size: const Size(200, 100),
        markdown: 'nearby',
        style: const TextNodeStyle(fontFamily: 'Source Serif 4'),
      ),
      const FrameElementData(
        id: 'frame',
        position: Offset(400, 280),
        size: Size(200, 150),
        color: ExactColor(0xFF336699),
      ),
    ],
  );
  await tester.pumpWidget(testElseplaneApp(TestLibraryStore(document)));
  await tester.pump();
  if (button != null) {
    await tester.tap(find.byKey(ValueKey(button)));
    await tester.pumpAndSettle();
  }
  return (session: canvasSession(tester), controller: canvasController(tester));
}

/// Lets a newly placed editor release its focus timers.
Future<void> _settleFocus(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump(const Duration(milliseconds: 100));
}
