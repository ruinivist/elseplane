// Verifies persisted arrow editing, controls, and selection.

import 'dart:async';
import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:elseplane/canvas/widgets/toolbar_button.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/ui/common/menu_surface.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../test_helpers.dart';

void main() {
  testWidgets('draws on blocks, previews the nearest anchor, and keeps the pinned bend', (tester) async {
    final store = TestLibraryStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          _box('left', const Offset(120, 250)),
          _box('right', const Offset(440, 250)),
          _box('above', const Offset(390, 170)),
        ],
      ),
    );
    await pumpCanvas(tester, store);
    await tester.tap(find.byKey(const ValueKey('toolbar-arrow')));
    await tester.pumpAndSettle();

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.down(const Offset(200, 280)));
    await tester.sendEventToBinding(pointer.move(const Offset(310, 200), buttons: kPrimaryButton | kSecondaryButton));
    // Inside "right", but nearer to the bottom of "above".
    await tester.sendEventToBinding(pointer.move(const Offset(443, 251), buttons: kPrimaryButton));
    await tester.pump();
    final preview =
        tester.widget<CustomPaint>(find.byKey(const ValueKey('arrow-preview'))).painter! as ArrowPreviewPainter;
    expect(preview.preview.snapPoints, const [Offset(440, 250)]);
    expect(preview.preview.geometry.end, const Offset(440, 250));
    await tester.sendEventToBinding(pointer.up());
    await tester.pumpAndSettle();

    ArrowElementView view() => tester.widget(find.byType(ArrowElementView));
    final model = canvasElement(tester, view().data);
    expect(model.data.startAttachment, const ArrowAttachment(targetId: 'left', side: ArrowAnchorSide.right));
    expect(model.data.endAttachment, const ArrowAttachment(targetId: 'above', side: ArrowAnchorSide.bottom));
    expect(model.controls, const [Offset(310, 200)]);
    expect(find.byKey(const ValueKey('arrow-preview')), findsNothing);

    model.session.move(['above'], const Offset(70, -20));
    model.session.finishOperation();
    await tester.pumpAndSettle();
    expect(view().geometry.end, const Offset(510, 230));
    expect(view().geometry.controls, const [Offset(310, 200)]);
    expect(tester.getCenter(find.byKey(const ValueKey('arrow-end-handle'))), const Offset(510, 230));
    final controller = canvasController(tester);
    expect(controller.getInfo(model.id).gsPosition, view().geometry.bounds(model.data.strokeWidth).topLeft);
    await pumpPastSave(tester);
    expect(store.persisted!.elements.whereType<ArrowElementData>().single.endAttachment, model.data.endAttachment);
  });

  testWidgets('endpoint drag cancels without editing and releases as one undoable reattachment', (tester) async {
    final free = _arrowDocument().elements.single as ArrowElementData;
    final arrow = free.copyWith(
      end: const Offset(360, 240),
      endAttachment: const ArrowAttachment(targetId: 'old', side: ArrowAnchorSide.left),
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(
        _arrowDocument().copyWith(
          elements: [arrow, _box('old', const Offset(360, 200)), _box('new', const Offset(540, 270))],
        ),
      ),
    );
    ArrowElementView view() => tester.widget(find.byType(ArrowElementView));
    final model = canvasElement(tester, arrow)..setSelected(value: true);
    final tip = find.byKey(const ValueKey('arrow-end-handle'));
    await tester.pump();
    final before = model.session.document;
    const canceledPointer = 71;
    final canceled = await tester.startGesture(
      tester.getCenter(tip),
      pointer: canceledPointer,
      kind: PointerDeviceKind.mouse,
    );
    await canceled.moveTo(const Offset(546, 308));
    await tester.pump();
    final oldPress = CanvasPressScope.of(tester.element(tip)).entry.bindPress(canceledPointer)!;
    expect(view().geometry.end, const Offset(540, 310));
    expect(tester.widget<ArrowEditor>(find.byType(ArrowEditor)).snapPoint, const Offset(540, 310));
    expect(model.session.document, same(before));
    await canceled.cancel();
    await tester.pumpAndSettle();
    expect(model.session.document, same(before));
    expect(view().geometry.end, const Offset(360, 240));
    expect(tester.widget<ArrowEditor>(find.byType(ArrowEditor)).snapPoint, isNull);

    final released = await tester.startGesture(tester.getCenter(tip), kind: PointerDeviceKind.mouse);
    await released.moveTo(const Offset(546, 308));
    await tester.pump();
    oldPress.finish();
    await tester.pump();
    expect(view().geometry.end, const Offset(540, 310));
    expect(tester.widget<ArrowEditor>(find.byType(ArrowEditor)).snapPoint, const Offset(540, 310));
    await released.up();
    await tester.pumpAndSettle();
    expect(model.data.endAttachment, const ArrowAttachment(targetId: 'new', side: ArrowAnchorSide.left));
    expect(model.data.controls, arrow.controls);
    model.session.undo();
    await tester.pumpAndSettle();
    expect(model.data.endAttachment, arrow.endAttachment);
  });

  testWidgets('Ctrl on an arrow handle toggles selection on a click, and a drag does nothing', (tester) async {
    await pumpCanvas(tester, TestLibraryStore(_arrowDocument()));
    final model = canvasElement(tester, _arrowDocument().elements.single as ArrowElementData)..setSelected(value: true);
    await tester.pump();
    final before = model.data;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final tip = tester.getCenter(find.byKey(const ValueKey('arrow-end-handle')));
    await tester.tapAt(tip, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.selected, isFalse);
    await tester.tapAt(before.start, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.selected, isTrue);
    await tester.dragFrom(tip, const Offset(60, 60), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.selected, isTrue);
    expect(model.data, before);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.dragFrom(tip, const Offset(60, 60), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.data.end, before.end + const Offset(60, 60));
  });

  testWidgets('a wheel pan resamples a stationary endpoint drag before release', (tester) async {
    final arrow = _arrowDocument().elements.single as ArrowElementData;
    await pumpCanvas(
      tester,
      TestLibraryStore(_arrowDocument().copyWith(elements: [arrow, _box('target', const Offset(540, 270))])),
    );
    ArrowElementView view() => tester.widget(find.byType(ArrowElementView));
    final model = canvasElement(tester, arrow)..setSelected(value: true);
    final tip = find.byKey(const ValueKey('arrow-end-handle'));
    await tester.pump();
    const cursor = Offset(540, 310);
    final drag = await tester.startGesture(tester.getCenter(tip), kind: PointerDeviceKind.mouse);
    await drag.moveTo(cursor);
    await tester.pump();
    expect(view().geometry.end, cursor);
    expect(tester.widget<ArrowEditor>(find.byType(ArrowEditor)).snapPoint, cursor);

    const scroll = Offset(0, 150);
    await tester.sendEventToBinding(const PointerScrollEvent(position: cursor, scrollDelta: scroll));
    await tester.pumpAndSettle();
    final controller = canvasController(tester);
    expect(controller.offset, scroll);
    expect(tester.widget<ArrowEditor>(find.byType(ArrowEditor)).snapPoint, isNull);
    expect(tester.getCenter(tip), cursor);

    await drag.up();
    await tester.pumpAndSettle();
    expect(model.data.endAttachment, isNull);
    expect(model.end, cursor + scroll);
    expect(tester.getCenter(tip), cursor);

    model.session.undo();
    await tester.pumpAndSettle();
    expect(model.data, arrow);
    expect(view().geometry.end, arrow.end);
  });

  testWidgets('fixed-height text and a rotated code body provide live anchors', (tester) async {
    final arrow = (_arrowDocument().elements.single as ArrowElementData).copyWith(
      startAttachment: const ArrowAttachment(targetId: 'text', side: ArrowAnchorSide.bottom),
      endAttachment: const ArrowAttachment(targetId: 'code', side: ArrowAnchorSide.top),
    );
    final text = TextElementData(
      id: 'text',
      position: const Offset(100, 230),
      size: const Size(180, 120),
      markdown: 'One line',
      style: const TextNodeStyle(fontFamily: defaultFontFamily),
    );
    final code = CodeElementData(
      id: 'code',
      position: const Offset(400, 220),
      size: const Size(280, 240),
      language: CodeLanguage.dart,
      source: '',
      title: 'Not an attachment target',
      showLineNumbers: true,
      rotation: math.pi / 2,
    );
    await pumpCanvas(tester, TestLibraryStore(_arrowDocument().copyWith(elements: [arrow, text, code])));
    await tester.pumpAndSettle();
    ArrowElementView view() => tester.widget(find.byType(ArrowElementView));
    final session = canvasElement(tester, arrow).session;
    expect(view().geometry.start, const Offset(190, 350));
    expect(view().geometry.end.dx, closeTo(660, 1e-6));
    expect(view().geometry.end.dy, closeTo(340, 1e-6));

    session.resizeBy(text.id, const Offset(0, 80));
    await tester.pumpAndSettle();
    expect(view().geometry.start, const Offset(190, 430));
    expect(view().geometry.controls, arrow.controls);
  });

  for (final kind in [ShapeKind.rectangle, ShapeKind.ellipse]) {
    testWidgets('an arrow attached to a rotated ${kind.name} ends on its visible outline', (tester) async {
      final arrow = (_arrowDocument().elements.single as ArrowElementData).copyWith(
        endAttachment: const ArrowAttachment(targetId: 'shape', side: ArrowAnchorSide.right),
      );
      final shape = ShapeElementData(
        id: 'shape',
        kind: kind,
        position: const Offset(400, 220),
        size: const Size(200, 100),
        strokeColor: const ExactColor(0xff000000),
        fillColor: null,
        strokeWidth: 2,
        rotation: math.pi / 6,
      );
      await pumpCanvas(tester, TestLibraryStore(_arrowDocument().copyWith(elements: [arrow, shape])));
      await tester.pumpAndSettle();
      final end = tester.widget<ArrowElementView>(find.byType(ArrowElementView)).geometry.end;
      expect(end, offsetMoreOrLessEquals(Offset(500 + 50 * math.sqrt(3), 320), epsilon: 0.001));
    });
  }

  testWidgets('a culled image updates its connector when its size becomes known', (tester) async {
    final arrow = (_arrowDocument().elements.single as ArrowElementData).copyWith(
      endAttachment: const ArrowAttachment(targetId: 'image', side: ArrowAnchorSide.bottom),
    );
    final media = MediaElementData(
      id: 'image',
      position: const Offset(3500, 230),
      width: 220,
      url: 'attachments/71884c52-f3bc-4cea-9289-0af9fdcb5262.png',
    );
    final store = _DeferredAttachmentStore();
    await pumpCanvas(
      tester,
      TestLibraryStore(_arrowDocument().copyWith(elements: [arrow, media])),
      attachmentStore: store,
    );
    await tester.pumpAndSettle();
    ArrowElementView view() => tester.widget(find.byType(ArrowElementView));
    final session = canvasElement(tester, arrow).session;
    final before = session.element(arrow.id);
    expect(find.byType(MediaElementView), findsNothing);
    expect(view().geometry.end, isNot(const Offset(3610, 450)));

    store.image.complete(onePixelPngBytes);
    await pumpUntil(tester, () => view().geometry.end == const Offset(3610, 450));
    expect(find.byType(MediaElementView), findsNothing);
    expect((session.element('image')! as MediaElementData).aspectRatio, 1);
    expect(session.element(arrow.id), same(before));
  });

  test('arrow points edit independently and preserve minimum length', () {
    final model = testArrowFixture(
      ArrowElementData(
        id: 'arrow',
        start: const Offset(10, 20),
        controls: const [Offset(60, 5), Offset(80, 20)],
        end: const Offset(110, 40),
        color: const ExactColor(0xff000000),
        strokeStyle: ArrowStrokeStyle.solid,
        strokeWidth: 2,
      ),
    );

    final geometry = model.geometry;
    final snapshot = model.data;
    model.session.setArrowBend(model.id, 0, const Offset(70, 10));
    expect(model.start, const Offset(10, 20));
    expect(model.controls, const [Offset(70, 10), Offset(80, 20)]);
    expect(geometry.controls, const [Offset(60, 5), Offset(80, 20)]);
    expect(snapshot.controls, geometry.controls);
    expect(model.end, const Offset(110, 40));

    model.session.setArrowEndpoint(model.id, start: false, position: model.start, opposite: model.start);
    expect(
      (model.end - model.start).distance,
      greaterThanOrEqualTo(arrowMinimumLength),
    );
    expect(
      () => ArrowElementData.fromJson(model.data.toJson()),
      returnsNormally,
    );
  });

  testWidgets(
    'multi-handle drawing and editing at zoom stays on canvas, saves, undoes, and hides handles when inactive',
    (tester) async {
      final store = TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: []));
      await pumpCanvas(tester, store);
      final controller = canvasController(tester)..updateScalebyDelta(1, focalPoint: Offset.zero);
      await tester.tap(find.byKey(const ValueKey('toolbar-arrow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('arrow-style-dashed')));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.down(const Offset(120, 300)));
      await tester.sendEventToBinding(pointer.move(const Offset(200, 300), buttons: kPrimaryButton | kSecondaryButton));
      await tester.pump();
      final preview =
          tester.widget<CustomPaint>(find.byKey(const ValueKey('arrow-preview'))).painter! as ArrowPreviewPainter;
      expect(preview.preview.showControls, isTrue);
      expect(preview.preview.geometry.controls, const [Offset(100, 150)]);
      await tester.sendEventToBinding(pointer.move(const Offset(360, 220), buttons: kPrimaryButton));
      await tester.sendEventToBinding(pointer.move(const Offset(360, 220), buttons: kPrimaryButton | kSecondaryButton));
      await tester.sendEventToBinding(pointer.move(const Offset(520, 340), buttons: kSecondaryButton));
      await tester.pump();
      expect(controller.offset, Offset.zero);
      expect(find.byKey(const ValueKey('arrow-preview')), findsNothing);
      expect(find.byType(ArrowElementView), findsOneWidget);
      expect(tester.widget<ToolbarButton>(find.byKey(const ValueKey('toolbar-arrow'))).selected, isFalse);
      var model = canvasElement(tester, tester.widget<ArrowElementView>(find.byType(ArrowElementView)).data);
      expect(model.showControls, isTrue);
      expect(model.controls, const [Offset(100, 150), Offset(180, 110)]);
      expect(model.end, const Offset(260, 170));
      await tester.sendEventToBinding(pointer.up());
      await tester.pump();
      expect(find.byType(ArrowElementView), findsOneWidget);
      expect(find.byKey(const ValueKey('arrow-control-0-handle')), findsOneWidget);
      expect(find.byKey(const ValueKey('arrow-control-1-handle')), findsOneWidget);

      final paint = tester
          .widget<CustomPaint>(
            find.descendant(of: find.byType(ArrowElementView), matching: find.byType(CustomPaint)).last,
          )
          .painter!;
      final metric = model.localGeometry.shaftPath.computeMetrics().single;
      for (final fraction in [0.25, 0.5, 0.75]) {
        expect(paint.hitTest(metric.getTangentForOffset(metric.length * fraction)!.position), isTrue);
      }
      final original = model.controls;
      await tester.drag(
        find.byKey(const ValueKey('arrow-control-1-handle')),
        const Offset(40, 20),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(model.controls, [original[0], original[1] + const Offset(20, 10)]);
      await pumpPastSave(tester);
      expect((store.persisted!.elements.single as ArrowElementData).controls, model.controls);

      await pressCommand(tester, LogicalKeyboardKey.keyZ);
      model = canvasElement(tester, tester.widget<ArrowElementView>(find.byType(ArrowElementView)).data);
      expect(model.controls, original);
      await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
      model = canvasElement(tester, tester.widget<ArrowElementView>(find.byType(ArrowElementView)).data);
      expect(model.controls, [original[0], original[1] + const Offset(20, 10)]);

      final handles = find.byWidgetPredicate(
        (widget) => widget.key is ValueKey<String> && (widget.key! as ValueKey<String>).value.endsWith('-handle'),
      );
      final guides = find.byKey(const ValueKey('arrow-bezier-guides'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(model.showControls, isFalse);
      expect(handles, findsNothing);
      expect(guides, findsNothing);

      // Click the curve itself, away from its points.
      final shaft = model.localGeometry.shaftPath.computeMetrics().single;
      final onCurve = model.canvasPosition + shaft.getTangentForOffset(shaft.length / 2)!.position;
      await clickAt(tester, onCurve * controller.scale);
      expect(model.showControls, isTrue);
      for (final handle in ['start', 'control-0', 'control-1', 'end']) {
        expect(find.byKey(ValueKey('arrow-$handle-handle')), findsOneWidget, reason: handle);
      }
      expect(guides, findsOneWidget);

      final end = model.end;
      await tester.drag(
        find.byKey(const ValueKey('arrow-end-handle')),
        const Offset(40, 20),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(model.end, end + const Offset(20, 10));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(handles, findsNothing);
      expect(guides, findsNothing);

      final pan = await tester.startGesture(
        const Offset(600, 400),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await pan.moveBy(const Offset(40, 20));
      await pan.up();
      expect(controller.offset, isNot(Offset.zero));
    },
  );

  testWidgets('dragging or clicking an arrow selects it without lifting it', (
    tester,
  ) async {
    final store = TestLibraryStore(_arrowDocument());
    await pumpCanvas(tester, store);
    final model = canvasElement(tester, tester.widget<ArrowElementView>(find.byType(ArrowElementView)).data);
    final start = model.start;
    const delta = Offset(50, 30);
    final drag = await tester.startGesture(model.start, kind: PointerDeviceKind.mouse);
    await drag.moveBy(delta);
    await tester.pump();
    expect(model.selected, isTrue);
    await drag.up();
    await tester.pumpAndSettle();
    expect(model.selected, isTrue);
    expect(model.start, start + delta);
    model.setSelected(value: false);
    await tester.pumpAndSettle();
    await tester.tapAt(model.start, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.selected, isTrue);
    expect(tester.widget<LazyCanvas>(find.byType(LazyCanvas)).foregroundChildId, isNull);
  });

  testWidgets('empty space in an arrow box belongs to whatever is below, with or without Ctrl', (tester) async {
    final arrow = _arrowDocument().elements.single as ArrowElementData;
    final below = _box('below', const Offset(230, 150));
    await pumpCanvas(tester, TestLibraryStore(_arrowDocument().withElements((elements) => elements.insert(0, below))));
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    const onlyArrowBox = Offset(130, 235);
    const overShape = Offset(292, 175);
    expect(tester.getRect(find.byType(ArrowElementView)).contains(onlyArrowBox), isTrue);
    expect(tester.getRect(find.byType(ArrowElementView)).contains(overShape), isTrue);

    await controlClickAt(tester, onlyArrowBox);
    expect(session.selectedIds, isEmpty);
    await controlClickAt(tester, overShape);
    expect(session.selectedIds, {'below'});
    await controlClickAt(tester, arrow.start);
    expect(session.selectedIds, {'below', 'arrow'});
    await controlClickAt(tester, arrow.start);
    expect(session.selectedIds, {'below'});

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.dragFrom(arrow.start, const Offset(40, 30), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(session.selectedIds, {'below'});
    expect((session.element('arrow')! as ArrowElementData).start, arrow.start);

    await clickAt(tester, arrow.start);
    await clickAt(tester, overShape);
    expect(session.selectedIds, {'below'});
  });

  testWidgets('an arrow drag at zoom promotes, moves and joins a frame in one undo step', (tester) async {
    const frame = FrameElementData(
      id: 'frame',
      position: Offset(150, 100),
      size: Size(200, 200),
      color: defaultCanvasColor,
    );
    final arrow = ArrowElementData(
      id: 'arrow',
      start: const Offset(60, 140),
      controls: const [Offset(80, 140)],
      end: const Offset(100, 140),
      color: const ExactColor(0xff000000),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
    );
    final front = _box('front', const Offset(240, 220));
    final original = [frame, arrow, front];
    await pumpCanvas(
      tester,
      TestLibraryStore(
        CanvasDocument(
          background: CanvasBackgroundKind.plain,
          viewport: (offset: Offset.zero, scale: 2),
          elements: original,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    final view = find.byType(ArrowElementView);
    final origin = tester.getTopLeft(view);

    final drag = await tester.startGesture(tester.getCenter(view), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(1, 0));
    await tester.pump();
    expect(tester.getTopLeft(view), origin);
    await drag.moveBy(const Offset(99, 20));
    await tester.pump();
    expect(tester.getTopLeft(view), origin + const Offset(100, 20));
    await drag.moveBy(const Offset(100, 20));
    await tester.pump();
    expect(tester.getTopLeft(view), origin + const Offset(200, 40));
    await drag.up();
    await tester.pumpAndSettle();
    const delta = Offset(100, 20);
    expect(session.document.elements, [
      frame,
      front,
      arrow.copyWith(
        start: arrow.start + delta,
        controls: [arrow.controls.single + delta],
        end: arrow.end + delta,
        frameId: 'frame',
      ),
    ]);
    session.undo();
    expect(session.document.elements, original);
    await pumpPastSave(tester);
  });

  testWidgets('an arrow scrolled out of view during its drag leaves no drop feedback', (tester) async {
    const frame = FrameElementData(
      id: 'frame',
      position: Offset(100, 300),
      size: Size(400, 250),
      color: defaultCanvasColor,
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(_arrowDocument().withElements((elements) => elements.insert(0, frame))),
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    final input = tester.element(find.byType(LazyCanvas)).read<CanvasInput>();
    final arrow = session.element('arrow')! as ArrowElementData;
    final drag = await tester.startGesture(arrow.start, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(40, 180));
    await tester.pump();
    expect(input.moving, isNotEmpty);

    canvasController(tester).scrollBy(const Offset(5000, 5000));
    await tester.pumpAndSettle();
    expect(find.byType(ArrowElementView), findsNothing);
    expect(input.moving, isEmpty);
    expect(input.gesture, isNull);
    await drag.up();
    await tester.pumpAndSettle();
    final moved = session.element('arrow')! as ArrowElementData;
    expect(moved.start, arrow.start + const Offset(40, 180));
    expect(moved.frameId, isNull);
    await pumpPastSave(tester);
  });

  for (final cancel in [false, true]) {
    testWidgets(
      '${cancel ? 'canceling' : 'a session edit during'} an arrow drag keeps its movement but drops nothing',
      (
        tester,
      ) async {
        const frame = FrameElementData(
          id: 'frame',
          position: Offset(100, 300),
          size: Size(400, 250),
          color: defaultCanvasColor,
        );
        await pumpCanvas(
          tester,
          TestLibraryStore(_arrowDocument().withElements((elements) => elements.insert(0, frame))),
        );
        await tester.pumpAndSettle();
        final session = canvasSession(tester);
        final before = session.document.elements;
        final start = (before.last as ArrowElementData).start;
        ArrowElementData arrow() => session.element('arrow')! as ArrowElementData;

        const delta = Offset(40, 180);
        final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
        await drag.moveBy(delta);
        await tester.pump();
        if (cancel) {
          await drag.cancel();
        } else {
          session.finishOperation();
          await drag.moveBy(const Offset(50, 0));
          await drag.up();
        }
        await tester.pumpAndSettle();
        expect(arrow().start, start + delta);
        expect(arrow().frameId, isNull);

        final next = await tester.startGesture(start + delta, kind: PointerDeviceKind.mouse);
        await next.moveBy(const Offset(20, 0));
        await next.up();
        await tester.pumpAndSettle();
        expect(arrow().start, start + delta + const Offset(20, 0));
        expect(arrow().frameId, 'frame');
        session.undo();
        expect(arrow().start, start + delta);
        expect(arrow().frameId, isNull);
        session.undo();
        expect(session.document.elements, before);
        await pumpPastSave(tester);
      },
    );
  }

  testWidgets('changing the width of an arrow resizes its box around an unmoved line', (tester) async {
    await pumpCanvas(tester, TestLibraryStore(_arrowDocument()));
    final session = canvasSession(tester);
    final arrow = session.document.elements.single as ArrowElementData;
    final line = arrow.geometry.outlinePath.getBounds();
    for (final width in [arrowStrokeWidthMaximum, arrowStrokeWidthMinimum]) {
      session.editOption<ArrowElementData>(arrow.id, (arrow) => arrow.copyWith(strokeWidth: width));
      await tester.pumpAndSettle();
      final view = find.byType(ArrowElementView);
      expect(tester.getRect(view), rectMoreOrLessEquals(line.inflate(width / 2), epsilon: 0.001));
      // The grid places the box, and the margin reads its size.
      expect(canvasController(tester).getInfo(arrow.id).gsPosition, tester.getTopLeft(view));
    }
    await pumpPastSave(tester);
  });

  testWidgets('a dashed gap accepts a double-click without adding text, and secondary drags pan', (tester) async {
    final arrow = ArrowElementData(
      id: 'arrow',
      start: const Offset(120, 200),
      controls: const [Offset(210, 200)],
      end: const Offset(300, 200),
      color: const ExactColor(0xff000000),
      strokeStyle: ArrowStrokeStyle.dashed,
      strokeWidth: 1,
    );
    final front = _box('front', const Offset(400, 400));
    await pumpCanvas(
      tester,
      TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [arrow, front])),
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    // Dashes are 8 long with gaps of 6, so the fourth gap is centered 53 along the shaft.
    final gap = arrow.start + const Offset(53, 0);

    final pan = await tester.startGesture(gap, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await pan.moveBy(const Offset(40, 20));
    await pan.up();
    await tester.pumpAndSettle();
    expect(canvasController(tester).offset, const Offset(-40, -20));
    expect(session.document.elements, [arrow, front]);
    expect(session.controlsId, isNull);

    for (var click = 0; click < 2; click++) {
      await tester.tapAt(gap + const Offset(40, 20), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.pumpAndSettle();
    expect(session.controlsId, 'arrow');
    expect(session.editing, isNull);
    expect(session.document.elements, [front, arrow]);
    await pumpPastSave(tester);
  });

  for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
    testWidgets('$platform arrow menu dismissal preserves modifier selection and group dragging', (tester) async {
      var document = _arrowDocument();
      document = document.withElements(
        (elements) => elements.add(
          ArrowElementData(
            id: 'other',
            start: const Offset(480, 350),
            controls: const [Offset(550, 300)],
            end: const Offset(650, 390),
            color: const ExactColor(0xff000000),
            strokeStyle: ArrowStrokeStyle.solid,
            strokeWidth: 2,
          ),
        ),
      );
      await pumpCanvas(tester, TestLibraryStore(document), platform: platform);
      final models = tester
          .widgetList<ArrowElementView>(find.byType(ArrowElementView))
          .map((arrow) => canvasElement(tester, arrow.data))
          .toList();
      final first = models.first;
      final second = models.last;
      first.setSelected(value: true);
      second.setSelected(value: true);
      Future<void> openMenu() async {
        final click = await tester.startGesture(second.start, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
        await click.up();
        await tester.pumpAndSettle();
        expect(find.byType(MenuSurface), findsOneWidget);
      }

      await openMenu();
      await tester.tapAt(first.start, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.byType(MenuSurface), findsNothing);
      expect(first.selected, isTrue);
      expect(second.selected, isFalse);

      await openMenu();
      final modifier = platform == TargetPlatform.macOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.pump();
      await tester.tapAt(first.start, kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(find.byType(MenuSurface), findsNothing);
      expect(models.every((model) => model.selected && !model.showControls), isTrue);

      await openMenu();
      final starts = models.map((model) => model.start).toList();
      const delta = Offset(30, 20);
      await tester.dragFrom(first.start, delta, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.byType(MenuSurface), findsNothing);
      for (var index = 0; index < models.length; index++) {
        expect(models[index].start, starts[index] + delta);
        expect(models[index].selected, isTrue);
        expect(models[index].showControls, isFalse);
      }
    });
  }

  testWidgets('arrows place once, select by click and marquee, and move', (
    tester,
  ) async {
    await pumpElseplaneApp(tester);

    await tester.tap(find.byKey(const ValueKey('toolbar-arrow')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arrow-settings-panel')), findsOneWidget);
    Slider widthSlider() => tester.widget<Slider>(find.byKey(const ValueKey('discrete-slider')));
    await tester.tap(find.byKey(const ValueKey('arrow-style-dashed')));
    await tester.tap(find.byKey(const ValueKey('color-preset-Red')));
    widthSlider().onChanged!(widthSlider().min);
    await tester.pump();
    final firstDrag = await tester.startGesture(
      const Offset(120, 200),
      kind: PointerDeviceKind.mouse,
    );
    await firstDrag.moveTo(const Offset(300, 260));
    await tester.pump();
    expect(find.byKey(const ValueKey('arrow-preview')), findsOneWidget);
    expect(find.byType(ArrowElementView), findsNothing);
    await firstDrag.up();
    await tester.pump();

    expect(find.byType(ArrowElementView), findsOneWidget);
    final first = canvasElement(tester, tester.widget<ArrowElementView>(find.byType(ArrowElementView)).data);
    expect(first.start, const Offset(120, 200));
    expect(first.end, const Offset(300, 260));
    expect(first.data.strokeStyle, ArrowStrokeStyle.dashed);
    expect(
      first.data.color,
      const PresetColor(CanvasPreset.red),
    );
    expect(first.data.strokeWidth, arrowStrokeWidthMinimum);
    expect(find.byKey(const ValueKey('arrow-settings-panel')), findsOneWidget);
    widthSlider().onChanged!(widthSlider().max);
    await tester.pump();
    expect(first.data.strokeWidth, arrowStrokeWidthMaximum);
    await tester.tap(find.byKey(const ValueKey('arrow-style-solid')));
    await tester.pump();
    expect(first.data.strokeStyle, ArrowStrokeStyle.solid);
    final toolbar = find.byKey(const ValueKey('toolbar-arrow'));
    expect(tester.widget<ToolbarButton>(toolbar).selected, isFalse);

    final secondDrag = await tester.startGesture(
      const Offset(420, 200),
      kind: PointerDeviceKind.mouse,
    );
    await secondDrag.moveTo(const Offset(560, 260));
    await secondDrag.up();
    await tester.pump();
    expect(find.byType(ArrowElementView), findsOneWidget);

    final arrowFinder = find.byType(ArrowElementView).first;
    final arrowTopLeft = tester.getTopLeft(arrowFinder);
    final startPoint =
        arrowTopLeft +
        Offset(
          first.start.dx - first.bounds.left,
          first.start.dy - first.bounds.top,
        );
    await tester.tapAt(startPoint, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(first.selected, isTrue);
    expect(find.byKey(const ValueKey('arrow-block-handle')), findsWidgets);
    expect(find.byKey(const ValueKey('arrow-block-delete-control')), findsWidgets);
    expect(find.byKey(const ValueKey('arrow-block-rotate-control')), findsNothing);

    const moveDelta = Offset(40, 30);
    final move = await tester.startGesture(
      startPoint,
      kind: PointerDeviceKind.mouse,
    );
    await move.moveBy(moveDelta);
    await move.up();
    await tester.pump();
    expect(first.start, const Offset(160, 230));

    final marquee = await tester.startGesture(
      const Offset(80, 150),
      kind: PointerDeviceKind.mouse,
    );
    await marquee.moveTo(const Offset(350, 330));
    expect(first.selected, isFalse);
    await marquee.up();
    expect(first.selected, isTrue);
  });
}

CanvasDocument _arrowDocument() => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    ArrowElementData(
      id: 'arrow',
      start: const Offset(120, 200),
      controls: const [Offset(210, 160)],
      end: const Offset(300, 240),
      color: const ExactColor(0xff000000),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
    ),
  ],
);

ShapeElementData _box(String id, Offset position) => ShapeElementData(
  id: id,
  kind: ShapeKind.rectangle,
  position: position,
  size: const Size(100, 80),
  strokeColor: const ExactColor(0xff000000),
  fillColor: null,
  strokeWidth: 2,
);

class _DeferredAttachmentStore extends TestAttachmentStore {
  final image = Completer<Uint8List>();

  @override
  Future<Uint8List?> readIfExists(String path) => image.future;
}
