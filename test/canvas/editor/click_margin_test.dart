// Verifies how far from its visible line an object can be clicked, erased and dragged.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_input_viewport.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers.dart';

const _black = ExactColor(0xff000000);
const _right = Offset(1, 0);
const _down = Offset(0, 1);

Offset _rotate(Offset offset, double angle) => Offset.fromDirection(offset.direction + angle, offset.distance);

final _ellipse = ShapeElementData(
  id: 'object',
  position: const Offset(-100, -50),
  size: const Size(200, 100),
  rotation: 0.7,
  kind: ShapeKind.ellipse,
  strokeColor: _black,
  strokeWidth: 4,
  fillColor: null,
);

// Pressing hard makes a line thicker than its width.
const _pressedHard = [
  PenPointData(Offset.zero, pressure: 1),
  PenPointData(Offset(100, 0), pressure: 0.99),
  PenPointData(Offset(200, 0), pressure: 1),
];
final Rect _ink = createPenPath(_pressedHard, 16, penStreamlineDefault).getBounds();

void main() {
  // Each probe is a point on the visible edge and the direction away from the line.
  for (final (name, element, probes) in [
    (
      'a thick pen stroke',
      PenElementData(
        id: 'object',
        position: const Offset(-100, 0),
        color: _black,
        width: 16,
        points: _pressedHard,
      ),
      [
        (_ink.centerRight + const Offset(-100, 0), _right),
        (_ink.bottomCenter + const Offset(-100, 0), _down),
        (_ink.topCenter + const Offset(-100, 0), const Offset(0, -1)),
      ],
    ),
    (
      'a dashed arrow',
      ArrowElementData(
        id: 'object',
        start: const Offset(-100, 0),
        controls: const [Offset.zero],
        end: const Offset(100, 0),
        color: _black,
        strokeStyle: ArrowStrokeStyle.dashed,
        strokeWidth: 4,
      ),
      // Dashes are 8 long with gaps of 6, so the fourth gap is centered 53 along the shaft.
      const [(Offset(102, 0), _right), (Offset(-47, 2), _down), (Offset(-47, -2), Offset(0, -1))],
    ),
    (
      'a rotated ellipse',
      _ellipse,
      [
        (_rotate(const Offset(102, 0), 0.7), _rotate(_right, 0.7)),
        (_rotate(const Offset(0, 52), 0.7), _rotate(_down, 0.7)),
      ],
    ),
    (
      'both sides of a frame border',
      const FrameElementData(id: 'object', position: Offset(-100, -60), size: Size(200, 120), color: _black),
      const [
        (Offset(100.5, 0), _right),
        (Offset(99.5, 0), Offset(-1, 0)),
        (Offset(0, 60.5), _down),
        (Offset(0, 59.5), Offset(0, -1)),
        (Offset(-70, -94.5), Offset(0, -1)),
      ],
    ),
  ]) {
    testWidgets('$name can be hit from 8 screen pixels away', (tester) async {
      setViewSize(tester, const Size(1600, 1200));
      await pumpCanvas(
        tester,
        TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [element])),
      );
      final session = canvasSession(tester);
      final canvas = canvasController(tester)..scrollBy(const Offset(-800, -600));
      for (final scale in [0.25, 1.0, 2.0]) {
        canvas.updateScalebyDelta(scale - canvas.scale, focalPoint: const Offset(800, 600));
        await tester.pumpAndSettle();
        for (final (edge, outward) in probes) {
          for (final (distance, hits) in [(7, true), (9, false)]) {
            final reason = '$distance px from $edge at ${scale}x';
            final position = (edge - canvas.offset) * canvas.scale + outward * distance.toDouble();
            session.setSelection(const []);
            await tester.pumpAndSettle();
            await clickAt(tester, position);
            expect(session.selectedIds, hits ? {'object'} : isEmpty, reason: 'click $reason');

            session.setSelection(const []);
            await tester.pumpAndSettle();
            await tester.dragFrom(position, const Offset(40, 30), kind: PointerDeviceKind.mouse);
            await tester.pumpAndSettle();
            final moved = hits ? moveElement(element, const Offset(40, 30) / scale) : element;
            expect(session.document.elements, [moved], reason: 'drag $reason');
            if (hits) session.undo();

            session.chooseTool(CanvasTool.eraser);
            await tester.pumpAndSettle();
            await clickAt(tester, position);
            expect(session.document.elements, hits ? isEmpty : [element], reason: 'eraser $reason');
            if (hits) session.undo();
            session.chooseTool(CanvasTool.select);
          }
        }
      }
      await pumpPastSave(tester);
    });
  }

  testWidgets('the buttons and handles of an object are not part of it', (tester) async {
    await pumpCanvas(
      tester,
      TestLibraryStore(
        CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [_ellipse.copyWith(position: const Offset(300, 200), size: const Size(200, 200), rotation: 0)],
        ),
      ),
    );
    canvasSession(tester).setSelection(const ['object']);
    await tester.pumpAndSettle();
    final viewport = tester.state<State<CanvasView>>(find.byType(CanvasView)) as CanvasInputViewport;
    expect(viewport.hitTest(const Offset(400, 300)), ['object']);
    for (final key in ['shape-block-delete-control', 'shape-resize-handle']) {
      final control = find.byKey(ValueKey(key));
      expect(control.hitTestable(), findsOneWidget, reason: key);
      expect(viewport.hitTest(tester.getCenter(control)), isEmpty, reason: key);
    }
  });
}
