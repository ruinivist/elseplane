// Verifies persisted pen interaction, options, and ink selection.

import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:elseplane/ui/common/color_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../../../test_helpers.dart';

void main() {
  testWidgets('pen hover moves the cursor without rebuilding the canvas', (tester) async {
    await pumpElseplaneApp(tester);
    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pumpAndSettle();

    final canvas = find.byType(LazyCanvas);
    final preview = find.byKey(const ValueKey('pen-preview'));
    final originalCanvas = tester.widget<LazyCanvas>(canvas);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 200));
    addTearDown(mouse.removePointer);

    for (final position in [const Offset(120, 220), const Offset(180, 260)]) {
      await mouse.moveTo(position);
      await tester.pump();

      final local = position - tester.getTopLeft(preview);
      expect(preview, paints..circle(x: local.dx, y: local.dy));
      expect(tester.widget<LazyCanvas>(canvas), same(originalCanvas));
    }
    expect(find.byType(PenElementView), findsNothing);
  });

  testWidgets('pen strokes are not selected, and the pen stays on', (tester) async {
    await pumpElseplaneApp(tester);

    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pump();
    await tester.dragFrom(const Offset(100, 200), const Offset(80, 40), kind: PointerDeviceKind.mouse);
    await tester.dragFrom(const Offset(100, 300), const Offset(80, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(find.byType(PenElementView), findsNWidgets(2));
    expect(canvasSession(tester).selectedIds, isEmpty);
    expect(canvasSession(tester).tool, CanvasTool.pen);
    expect(find.byKey(const ValueKey('pen-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('pen-block-handle')), findsNothing);
    expect(find.byKey(const ValueKey('pen-block-delete-control')), findsNothing);
  });

  testWidgets('inactive pen does not draw', (tester) async {
    await pumpElseplaneApp(tester);

    expect(find.byKey(const ValueKey('draw-settings-panel')), findsNothing);
    expect(find.byKey(const ValueKey('pen-preview')), findsNothing);

    await tester.dragFrom(const Offset(100, 200), const Offset(80, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(find.byType(PenElementView), findsNothing);
  });

  testWidgets('draw settings persist and affect only future strokes', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);

    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('draw-settings-panel')), findsOneWidget);
    final widthSlider = find.descendant(
      of: find.byKey(const ValueKey('stroke-width-slider')),
      matching: find.byType(Slider),
    );
    final smoothingSlider = find.descendant(
      of: find.byKey(const ValueKey('pen-smoothing-slider')),
      matching: find.byType(Slider),
    );
    expect(tester.widget<Slider>(smoothingSlider).label, '2');

    await tester.dragFrom(const Offset(100, 300), const Offset(80, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(tester.widget<ColorControl>(find.byType(ColorControl)).enableAlpha, isTrue);
    await tester.tap(find.byKey(const ValueKey('color-preset-Red')));
    tester.widget<Slider>(widthSlider).onChanged!(3);
    tester.widget<Slider>(smoothingSlider).onChanged!(0.75);
    await tester.pump();
    expect(tester.widget<Slider>(smoothingSlider).label, '3');
    await tester.dragFrom(const Offset(100, 450), const Offset(80, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final strokes = tester
        .widgetList<PenElementView>(find.byType(PenElementView))
        .map((stroke) => stroke.resources.data)
        .toList();
    expect(strokes, hasLength(2));
    expect(strokes.first.color, isNot(strokes.last.color));
    expect(strokes.first.width, 8);
    expect(strokes.first.streamline, penStreamlineDefault);
    expect(
      strokes.last.color,
      presetColors.firstWhere((swatch) => swatch.label == 'Red').color,
    );
    expect(strokes.last.width, 2.4);
    expect(strokes.last.streamline, 0.75);

    await tester.tap(find.byKey(const ValueKey('toolbar-erase')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('draw-settings-panel')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(widthSlider).label, '3');
    expect(tester.widget<Slider>(smoothingSlider).value, 0.75);
    expect(
      tester
          .widget<Semantics>(
            find
                .ancestor(
                  of: find.byKey(const ValueKey('color-preset-Red')),
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .selected,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('color-picker-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('color-picker-custom')), findsOneWidget);
  });

  for (final (scale, end) in const <(double, Offset)>[
    (0.25, Offset(80, 40)),
    (2, Offset(80, 40)),
    (1, Offset.zero),
  ]) {
    testWidgets('releasing a stroke at ${scale}x to $end changes nothing on screen', (tester) async {
      await pumpCanvas(tester, TestLibraryStore());
      final session = canvasSession(tester)..chooseTool(CanvasTool.pen);
      final canvas = canvasController(tester)
        ..updateScalebyDelta(scale - 1, focalPoint: Offset.zero)
        ..scrollBy(const Offset(30, 20));
      await tester.pumpAndSettle();
      const start = Offset(200, 300);
      final onCanvas = start / scale + canvas.offset;

      final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
      await drag.moveBy(end / 2);
      await drag.moveBy(end / 2);
      await tester.pump();
      final drawing = await _pixels(tester);
      await drag.up();
      await tester.pumpAndSettle();
      final saved = await _pixels(tester);

      final pen = session.document.elements.single as PenElementData;
      expect(pen.position, offsetMoreOrLessEquals(onCanvas));
      expect(pen.width, 8);
      // The saved points are relative to the stroke, so antialiasing can round differently.
      expect([for (var i = 0; i < saved.length; i++) (saved[i] - drawing[i]).abs()].reduce(math.max), lessThan(4));
      await pumpPastSave(tester);
    });
  }

  testWidgets('zooming and panning while drawing keep the drawn part in place on the canvas', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    final session = canvasSession(tester)..chooseTool(CanvasTool.pen);
    await tester.pumpAndSettle();
    final canvas = canvasController(tester);
    final drag = await tester.startGesture(const Offset(200, 300), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(60, 0));
    await tester.pump();
    canvas
      ..updateScalebyDelta(1, focalPoint: Offset.zero)
      ..scrollBy(const Offset(50, 100));
    await tester.pumpAndSettle();
    final offset = canvas.offset;
    final preview = find.byKey(const ValueKey('pen-preview'));
    expect(
      preview,
      paints
        ..scale(x: 2)
        ..translate(x: -offset.dx, y: -offset.dy)
        ..path(includes: const [Offset(230, 300)], excludes: const [Offset(230, 310)])
        // The cursor shows the new thickness on screen.
        ..circle(x: 260, y: 300, radius: 8),
    );

    await drag.moveBy(const Offset(0, 100));
    await drag.up();
    await tester.pumpAndSettle();
    final pen = session.document.elements.single as PenElementData;
    expect(
      [for (final point in pen.points) point.position + pen.position],
      [
        const Offset(200, 300),
        const Offset(260, 300),
        const Offset(260, 400) / 2 + offset,
      ],
    );
    await pumpPastSave(tester);
  });

  testWidgets('changing the width of a stroke resizes its box around an unmoved line', (tester) async {
    final pen = PenElementData(
      id: 'pen',
      position: const Offset(200, 300),
      color: const Color(0xff000000),
      width: 8,
      points: const [PenPointData(Offset.zero, pressure: 0.5), PenPointData(Offset(100, 0), pressure: 0.5)],
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [pen])),
    );
    final session = canvasSession(tester)..setSelection(['pen']);
    await tester.pumpAndSettle();
    final stroke = find.byType(PenElementView);
    expect(find.byKey(const ValueKey('pen-smoothing-slider')), findsNothing);
    for (final (value, width) in const <(double, double)>[(20, 16), (1, 0.8)]) {
      tester.widget<Slider>(find.byType(Slider)).onChanged!(value);
      await tester.pumpAndSettle();
      expect(session.element('pen'), pen.copyWith(width: width));
      final box = tester.getRect(stroke);
      expect(box, rectMoreOrLessEquals(const Rect.fromLTRB(200, 300, 300, 300).inflate(width * 0.75)));
      final ink = tester.widget<PenElementView>(stroke).resources.path.getBounds().shift(box.topLeft);
      expect(ink.center.dy, closeTo(300, 0.1));
      expect(ink.left, closeTo(200 - width / 2, width / 4));
    }
    await pumpPastSave(tester);
  });

  testWidgets('ctrl-click selects only near stroke ink', (tester) async {
    await pumpElseplaneApp(tester);

    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pump();
    await tester.dragFrom(const Offset(40, 300), const Offset(60, 60), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pump();

    final strokeFinder = find.byType(PenElementView);
    final stroke = tester.widget<PenElementView>(strokeFinder).resources;
    final strokeTopLeft = tester.getTopLeft(strokeFinder);
    final strokeSize = tester.getSize(strokeFinder);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tapAt(strokeTopLeft + Offset(strokeSize.width - 2, 2), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(stroke.selected, isFalse);

    await tester.tapAt(tester.getCenter(strokeFinder), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(stroke.selected, isTrue);
    final selectedStrokePosition = tester.getTopLeft(strokeFinder);
    await tester.drag(
      strokeFinder,
      const Offset(48, 36),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(tester.getTopLeft(strokeFinder), selectedStrokePosition);
    expect(stroke.selected, isTrue);
    expect(
      find.descendant(
        of: strokeFinder,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected == true,
        ),
      ),
      findsOneWidget,
    );

    await placeCodeBlock(tester, const Offset(180, 140));
    await tester.tapAt(tester.getCenter(strokeFinder), kind: PointerDeviceKind.mouse);
    await tester.pump();
    final code = codeBlock(tester);
    expect(stroke.selected, isTrue);
    expect(code.selected, isTrue);

    await tester.tapAt(tester.getCenter(strokeFinder), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(stroke.selected, isFalse);
    expect(code.selected, isTrue);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tapAt(const Offset(20, 220), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(code.selected, isFalse);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  });
}

/// The colors on screen around the strokes drawn here.
Future<Uint8List> _pixels(WidgetTester tester) async => (await tester.runAsync(() async {
  final image = await captureImage(tester.element(find.byType(LazyCanvas)));
  final bytes = (await image.toByteData())!;
  final all = bytes.buffer.asUint8List();
  final region = [
    for (var y = 260; y < 380; y++) ...all.sublist((y * image.width + 160) * 4, (y * image.width + 340) * 4),
  ];
  image.dispose();
  return Uint8List.fromList(region);
}))!;
