// Verifies the tool panel's scroll boundary and the width control its panels share.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_helpers.dart';

void main() {
  for (final height in [60.0, 800.0]) {
    testWidgets('tool options contain scrolling with content height $height', (tester) async {
      var ancestorScrolls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildThemeData(starlessLight, SurfaceStyle.solid),
          home: Scaffold(
            body: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  GestureBinding.instance.pointerSignalResolver.register(event, (_) => ancestorScrolls++);
                }
              },
              child: Center(
                child: SizedBox(
                  width: ToolOptions.outerWidth,
                  height: 240,
                  child: ToolOptions(child: SizedBox(height: height)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scrollable = find.byType(Scrollable);
      final position = tester.state<ScrollableState>(scrollable).position;
      final point = tester.getCenter(scrollable);
      Future<void> wheel(Offset point, Offset delta) async {
        await tester.sendEventToBinding(PointerScrollEvent(position: point, scrollDelta: delta));
        await tester.pumpAndSettle();
      }

      await wheel(point, const Offset(0, -60));
      expect(position.pixels, position.minScrollExtent);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      await wheel(point, const Offset(0, 60));
      expect(position.pixels, position.maxScrollExtent);
      await wheel(point, const Offset(60, 0));
      await wheel(
        tester.getTopLeft(scrollable) + Offset(tester.getSize(scrollable).width / 2, 2),
        const Offset(0, 60),
      );
      await wheel(point, const Offset(0, -60));
      if (height > 240) expect(position.pixels, lessThan(position.maxScrollExtent));
      expect(ancestorScrolls, 0);
      await wheel(const Offset(10, 10), const Offset(0, 60));
      expect(ancestorScrolls, 1);
    });
  }

  testWidgets('pen, arrow and shape share one width scale for new and existing objects', (tester) async {
    const color = ExactColor(0xff000000);
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        PenElementData(
          id: 'pen',
          position: const Offset(100, 100),
          points: const [PenPointData(Offset.zero, pressure: 0.5)],
          color: color,
          width: 8,
        ),
        ArrowElementData(
          id: 'arrow',
          start: const Offset(100, 200),
          controls: const [Offset(150, 200)],
          end: const Offset(200, 200),
          color: color,
          strokeStyle: ArrowStrokeStyle.solid,
          strokeWidth: 2,
        ),
        ShapeElementData(
          id: 'shape',
          kind: ShapeKind.rectangle,
          position: const Offset(100, 300),
          size: const Size(80, 80),
          strokeColor: color,
          fillColor: null,
          strokeWidth: 2,
        ),
      ],
    );
    await pumpCanvas(tester, TestLibraryStore(document));
    final session = canvasSession(tester);
    Slider slider() => tester.widget<Slider>(
      find.descendant(of: find.byKey(const ValueKey('stroke-width-slider')), matching: find.byType(Slider)),
    );

    for (final (tool, normal) in [(CanvasTool.pen, 8.0), (CanvasTool.arrow, 2.0), (CanvasTool.shape, 2.0)]) {
      double newWidth() => switch (tool) {
        CanvasTool.pen => session.defaults.width,
        CanvasTool.arrow => session.defaults.arrowWidth,
        _ => session.defaults.shapeWidth,
      };
      double existingWidth() => switch (session.element(tool.name)!) {
        PenElementData(:final width) => width,
        ArrowElementData(:final strokeWidth) || ShapeElementData(:final strokeWidth) => strokeWidth,
        _ => throw StateError('No width'),
      };
      for (final (name, open, width) in [
        ('new', () => session.chooseTool(tool), newWidth),
        (
          'existing',
          () {
            session
              ..chooseTool(CanvasTool.select)
              ..setSelection([tool.name]);
          },
          existingWidth,
        ),
      ]) {
        final reason = '$name ${tool.name}';
        open();
        await tester.pumpAndSettle();
        expect(slider().label, '10', reason: reason);
        for (final (value, expected) in [(slider().min, normal / 10), (slider().max, normal * 2)]) {
          slider().onChanged!(value);
          await tester.pumpAndSettle();
          expect(width(), expected, reason: reason);
          expect(slider().label, value == slider().min ? '1' : '20', reason: reason);
        }
      }
    }
    await pumpPastSave(tester);
  });
}
