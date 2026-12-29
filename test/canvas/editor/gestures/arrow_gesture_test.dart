// Verifies arrow previews, snapping, bends and minimum length.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/gestures/arrow_gesture.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('arrow bends continuously toward the visual counterclockwise side', () {
    const directions = [
      (start: Offset.zero, end: Offset(100, 0), side: Offset(0, -1)),
      (start: Offset(100, 0), end: Offset.zero, side: Offset(0, 1)),
      (start: Offset(0, 100), end: Offset.zero, side: Offset(-1, 0)),
      (start: Offset.zero, end: Offset(0, 100), side: Offset(1, 0)),
    ];

    Offset bend(Offset start, Offset end) {
      final vector = end - start;
      final control = arrowControlPoint(start: start, end: end);
      return control - (start + vector * 0.5);
    }

    for (final direction in directions) {
      final offset = bend(direction.start, direction.end);
      expect(
        offset.dx * direction.side.dx + offset.dy * direction.side.dy,
        greaterThan(0),
      );
    }

    const start = Offset(40, 80);
    const firstEnd = Offset(340, 180);
    const secondEnd = Offset(340.1, 180.1);
    final firstBend = bend(start, firstEnd);
    final secondBend = bend(start, secondEnd);
    expect((secondBend - firstBend).distance, lessThan(0.1));
    expect(
      firstBend.dx * secondBend.dx + firstBend.dy * secondBend.dy,
      greaterThan(0),
    );
  });

  test('arrow previews, commits on release, and discards tiny drags', () {
    final committed = <ArrowElementData>[];
    ArrowGesture press(PointerDownEvent down) => ArrowGesture(
      testSample(down),
      defaults: testDrawingDefaults().copyWith(
        arrowColor: const Color(0xffd85b5b),
        arrowStyle: ArrowStrokeStyle.dashed,
        arrowWidth: 3,
      ),
      screenToCanvas: (position) => position,
      onArrow: committed.add,
    );
    final pointer = TestPointer(1, PointerDeviceKind.mouse);

    final gesture = press(pointer.down(const Offset(10, 20)));
    expect(gesture.preview.geometry.start, const Offset(10, 20));
    expect(gesture.preview.geometry.end, const Offset(10, 20));
    gesture.move(testSample(pointer.move(const Offset(120, 80))));
    final preview = gesture.preview;
    expect(preview.geometry.start, const Offset(10, 20));
    expect(preview.geometry.end, const Offset(120, 80));
    expect(preview.color, const Color(0xffd85b5b));
    expect(preview.strokeStyle, ArrowStrokeStyle.dashed);
    expect(preview.strokeWidth, 3);
    expect(preview.showControls, isFalse);
    expect(preview.geometry.controls, [
      arrowControlPoint(start: const Offset(10, 20), end: const Offset(120, 80)),
    ]);
    expect(committed, isEmpty);

    gesture.end(testSample(pointer.up()));
    expect(committed, hasLength(1));
    expect(committed.single.start, const Offset(10, 20));
    expect(committed.single.end, const Offset(120, 80));
    expect(committed.single.color, const Color(0xffd85b5b));
    expect(committed.single.strokeStyle, ArrowStrokeStyle.dashed);
    expect(committed.single.strokeWidth, 3);
    expect(committed.single.controls, preview.geometry.controls);
    final resource = testArrowFixture(committed.single);
    final bounds = resource.bounds;
    resource.session.editOption<ArrowElementData>(
      resource.id,
      (arrow) => arrow.copyWith(strokeWidth: arrowStrokeWidthMaximum),
    );
    expect(resource.bounds, bounds);

    final tinyPointer = TestPointer(2, PointerDeviceKind.mouse);
    press(tinyPointer.down(const Offset(200, 200))).end(testSample(tinyPointer.up(), const Offset(202, 201)));
    expect(committed, hasLength(1));
  });

  test('snaps endpoints, keeping the start fixed and previewing the automatic bend', () {
    const start = (attachment: ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.right), position: Offset(10, 0));
    const end = (attachment: ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left), position: Offset(90, 0));
    final committed = <ArrowElementData>[];
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final gesture = ArrowGesture(
      testSample(pointer.down(Offset.zero)),
      defaults: testDrawingDefaults(),
      screenToCanvas: (position) => position,
      onArrow: committed.add,
      snapArrow: (position) => switch (position.dx) {
        < 20 => start,
        > 80 => end,
        _ => null,
      },
    );
    expect(gesture.preview.snapPoints, [start.position]);
    gesture.move(testSample(pointer.move(const Offset(15, 0))));
    expect(gesture.preview.snapPoints, [start.position]);
    gesture.move(testSample(pointer.move(const Offset(50, 0))));
    expect(gesture.preview.snapPoints, isEmpty);
    expect(gesture.preview.geometry.start, start.position);
    expect(gesture.preview.geometry.end, const Offset(50, 0));
    gesture.move(testSample(pointer.move(const Offset(100, 0))));
    final preview = gesture.preview;
    expect(preview.snapPoints, [end.position]);
    expect(preview.geometry.controls, [arrowControlPoint(start: start.position, end: end.position)]);
    gesture.end(testSample(pointer.up()));
    expect(committed.single.start, start.position);
    expect(committed.single.startAttachment, start.attachment);
    expect(committed.single.end, end.position);
    expect(committed.single.endAttachment, end.attachment);
    expect(committed.single.controls, preview.geometry.controls);
  });

  test('snapped arrows still require both raw displacement and resolved length', () {
    final committed = <ArrowElementData>[];
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    void drag(Offset start, Offset end) {
      ArrowGesture(
          testSample(pointer.down(start)),
          defaults: testDrawingDefaults(),
          screenToCanvas: (position) => position,
          onArrow: committed.add,
          snapArrow: (position) => (
            attachment: const ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.left),
            position: position.dx < 1 ? Offset.zero : const Offset(100, 0),
          ),
        )
        ..move(testSample(pointer.move(end)))
        ..end(testSample(pointer.up()));
    }

    drag(Offset.zero, const Offset(2, 0));
    drag(const Offset(20, 0), const Offset(70, 0));
    expect(committed, isEmpty);
  });

  test('the drawing preview and saved bend use live anchors after layout and viewport changes', () {
    const start = ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.bottom);
    const end = ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left);
    var startPoint = const Offset(30, 40);
    var viewportOffset = Offset.zero;
    final committed = <ArrowElementData>[];
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    const initial = Offset(30, 30);
    const cursor = Offset(145, 50);
    final gesture = ArrowGesture(
      testSample(pointer.down(initial)),
      defaults: testDrawingDefaults(),
      onArrow: committed.add,
      screenToCanvas: (position) => position + viewportOffset,
      resolveAnchor: (_) => startPoint,
      snapArrow: (position) => switch (position.dx) {
        < 60 => (attachment: start, position: startPoint),
        < 160 => (attachment: end, position: const Offset(140, 50)),
        _ => null,
      },
    )..move(testSample(pointer.move(cursor)));
    expect(gesture.preview.snapPoints, const [Offset(140, 50)]);
    startPoint = const Offset(30, 80);
    viewportOffset = const Offset(50, 0);
    final preview = gesture.preview;
    expect(preview.snapPoints, isEmpty);
    expect(preview.geometry.start, startPoint);
    expect(preview.geometry.end, cursor + viewportOffset);
    gesture.end(testSample(pointer.up(), cursor + viewportOffset));
    expect(committed.single.startAttachment, start);
    expect(committed.single.start, preview.geometry.start);
    expect(committed.single.endAttachment, isNull);
    expect(committed.single.end, preview.geometry.end);
    expect(committed.single.controls, preview.geometry.controls);
  });

  test('panning alone does not turn a click into an arrow', () {
    final committed = <ArrowElementData>[];
    var viewportOffset = Offset.zero;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final gesture = ArrowGesture(
      testSample(pointer.down(Offset.zero)),
      defaults: testDrawingDefaults(),
      screenToCanvas: (position) => position + viewportOffset,
      onArrow: committed.add,
    );
    viewportOffset = const Offset(200, 0);
    gesture.end(testSample(pointer.up(), viewportOffset));
    expect(committed, isEmpty);
  });
}
