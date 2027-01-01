// Verifies arrow previews, snapping, bends and minimum length.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/input/gestures/arrow_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers.dart';

EditorSession _session([List<CanvasElementData> elements = const []]) =>
    testSession(CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements));

List<ArrowElementData> _arrows(EditorSession session) =>
    session.document.elements.whereType<ArrowElementData>().toList();

ShapeElementData _box(String id, Rect rect) => ShapeElementData(
  id: id,
  kind: ShapeKind.rectangle,
  position: rect.topLeft,
  size: rect.size,
  strokeColor: defaultCanvasColor,
  fillColor: null,
  strokeWidth: 2,
);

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
    final session = _session();
    session.setDrawingDefaults(
      session.defaults.copyWith(
        arrowColor: const ExactColor(0xffd85b5b),
        arrowStyle: ArrowStrokeStyle.dashed,
        arrowWidth: 3,
      ),
    );
    ArrowGesture press(PointerDownEvent down) =>
        ArrowGesture(testSample(down), session: session, viewport: TestInputViewport());
    final pointer = TestPointer(1, PointerDeviceKind.mouse);

    final gesture = press(pointer.down(const Offset(10, 20)));
    expect(gesture.preview.geometry.start, const Offset(10, 20));
    expect(gesture.preview.geometry.end, const Offset(10, 20));
    gesture.move(testSample(pointer.move(const Offset(120, 80))));
    final preview = gesture.preview;
    expect(preview.geometry.start, const Offset(10, 20));
    expect(preview.geometry.end, const Offset(120, 80));
    expect(preview.color, const ExactColor(0xffd85b5b));
    expect(preview.strokeStyle, ArrowStrokeStyle.dashed);
    expect(preview.strokeWidth, 3);
    expect(preview.showControls, isFalse);
    expect(preview.geometry.controls, [
      arrowControlPoint(start: const Offset(10, 20), end: const Offset(120, 80)),
    ]);
    expect(_arrows(session), isEmpty);

    gesture.end(testSample(pointer.up()));
    expect(_arrows(session), hasLength(1));
    expect(_arrows(session).single.start, const Offset(10, 20));
    expect(_arrows(session).single.end, const Offset(120, 80));
    expect(_arrows(session).single.color, const ExactColor(0xffd85b5b));
    expect(_arrows(session).single.strokeStyle, ArrowStrokeStyle.dashed);
    expect(_arrows(session).single.strokeWidth, 3);
    expect(_arrows(session).single.controls, preview.geometry.controls);

    final tinyPointer = TestPointer(2, PointerDeviceKind.mouse);
    press(tinyPointer.down(const Offset(200, 200))).end(testSample(tinyPointer.up(), const Offset(202, 201)));
    expect(_arrows(session), hasLength(1));
  });

  test('snaps endpoints, keeping the start fixed and previewing the automatic bend', () {
    const start = (attachment: ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.right), position: Offset(10, 0));
    const end = (attachment: ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left), position: Offset(90, 0));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final session = _session([
      _box('a', const Offset(-90, -50) & const Size(100, 100)),
      _box('b', const Offset(90, -50) & const Size(100, 100)),
    ]);
    final gesture = ArrowGesture(
      testSample(pointer.down(Offset.zero)),
      session: session,
      viewport: TestInputViewport(),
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
    expect(_arrows(session).single.start, start.position);
    expect(_arrows(session).single.startAttachment, start.attachment);
    expect(_arrows(session).single.end, end.position);
    expect(_arrows(session).single.endAttachment, end.attachment);
    expect(_arrows(session).single.controls, preview.geometry.controls);
  });

  test('snapped arrows still require both raw displacement and resolved length', () {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final session = _session([
      _box('a', const Offset(-100, -50) & const Size(100, 100)),
      _box('b', const Offset(20, -100) & const Size(200, 200)),
    ]);
    void drag(Offset start, Offset end) {
      final gesture = ArrowGesture(
        testSample(pointer.down(start)),
        session: session,
        viewport: TestInputViewport(),
      )..move(testSample(pointer.move(end)));
      expect(gesture.preview.snapPoints, [const Offset(20, 0)]);
      gesture.end(testSample(pointer.up()));
    }

    // From the right of a to the left of b, then from the left of b back to it.
    drag(const Offset(9, 0), const Offset(11, 0));
    drag(const Offset(30, 0), const Offset(90, 0));
    expect(_arrows(session), isEmpty);
  });

  test('the drawing preview and saved bend use live anchors after layout and viewport changes', () {
    const start = ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.bottom);
    final session = _session([
      _box('a', const Offset(0, -60) & const Size(60, 100)),
      _box('b', const Offset(140, 0) & const Size(40, 100)),
    ]);
    final viewport = TestInputViewport();
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    const cursor = Offset(145, 50);
    final gesture = ArrowGesture(
      testSample(pointer.down(const Offset(30, 30))),
      session: session,
      viewport: viewport,
    )..move(testSample(pointer.move(cursor)));
    expect(gesture.preview.snapPoints, const [Offset(140, 50)]);
    session.move(['a'], const Offset(0, 40));
    viewport.offset = const Offset(50, 0);
    final preview = gesture.preview;
    expect(preview.snapPoints, isEmpty);
    expect(preview.geometry.start, const Offset(30, 80));
    expect(preview.geometry.end, cursor + viewport.offset);
    gesture.end(testSample(pointer.up(), cursor + viewport.offset));
    expect(_arrows(session).single.startAttachment, start);
    expect(_arrows(session).single.start, preview.geometry.start);
    expect(_arrows(session).single.endAttachment, isNull);
    expect(_arrows(session).single.end, preview.geometry.end);
    expect(_arrows(session).single.controls, preview.geometry.controls);
  });

  test('panning alone does not turn a click into an arrow', () {
    final session = _session();
    final viewport = TestInputViewport();
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final gesture = ArrowGesture(
      testSample(pointer.down(Offset.zero)),
      session: session,
      viewport: viewport,
    );
    viewport.offset = const Offset(200, 0);
    gesture.end(testSample(pointer.up(), viewport.offset));
    expect(_arrows(session), isEmpty);
  });

  test('an arrow whose start was removed meanwhile is dropped', () {
    final session = _session([_box('box', const Rect.fromLTWH(0, 0, 100, 80))]);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final gesture = ArrowGesture(
      testSample(pointer.down(const Offset(98, 40))),
      session: session,
      viewport: TestInputViewport(),
    )..move(testSample(pointer.move(const Offset(300, 40))));
    session.delete(['box']);
    gesture.end(testSample(pointer.up()));
    expect(session.document.elements, isEmpty);
  });
}
