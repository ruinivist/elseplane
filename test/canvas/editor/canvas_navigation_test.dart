// Verifies mouse and keyboard canvas navigation.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_preview.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';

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

    for (final (tool, button) in [(CanvasTool.pen, 'toolbar-draw'), (CanvasTool.eraser, 'toolbar-erase')]) {
      testWidgets('space drag with ${tool.name} only pans', (tester) async {
        final document = CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [
            TextElementData(
              id: 'text',
              position: const Offset(140, 180),
              width: 200,
              height: 100,
              markdown: 'nearby',
              style: const TextNodeStyle(fontFamily: 'Source Serif 4'),
            ),
          ],
        );
        await tester.pumpWidget(testElseplaneApp(TestLibraryStore(document)));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey(button)));
        await tester.pump();
        final session = canvasSession(tester);
        final controller = canvasController(tester);
        final elements = session.document.elements;
        void expectOnlyPanned() {
          expect(find.byKey(const ValueKey('drag-selection-marquee')), findsNothing);
          expect(session.selectedIds, isEmpty);
          expect(session.document.elements, elements);
          if (tool == CanvasTool.pen) {
            final preview = tester.widget<CustomPaint>(find.byKey(const ValueKey('pen-preview')));
            expect((preview.painter! as PenPreviewPainter).tool.points, isEmpty);
          }
        }

        await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
        await tester.pump();
        final drag = await tester.startGesture(const Offset(100, 200), kind: PointerDeviceKind.mouse);
        await drag.moveBy(const Offset(40, 20));
        await drag.moveBy(const Offset(40, 20));
        await tester.pump();
        expect(controller.offset, isNot(Offset.zero));
        expectOnlyPanned();

        // The press keeps its meaning when Space is released before the button.
        await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
        await tester.pump();
        await drag.moveTo(tester.getCenter(find.byType(TextElementView)));
        await tester.pump();
        expectOnlyPanned();
        await drag.up();
        await tester.pump();
        expectOnlyPanned();

        final offset = controller.offset;
        await tester.dragFrom(
          tester.getCenter(find.byType(TextElementView)),
          const Offset(80, 40),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(controller.offset, offset);
        expect(find.byType(PenElementView), tool == CanvasTool.pen ? findsOneWidget : findsNothing);
        expect(find.byType(TextElementView), tool == CanvasTool.eraser ? findsNothing : findsOneWidget);
      });
    }
  });
}
