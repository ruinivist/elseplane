// Verifies pointer ownership, cancellation, and tool routing over canvas objects.
// Uses a measured viewport substitute and focused canvas integration.

import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/gestures/arrow_gesture.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/input/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/input/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late EditorSession session;
  late CanvasInput input;
  late TestInputViewport viewport;
  late List<Offset> menus;
  var openFieldPressed = false;
  var enabled = true;
  var inputDisposed = false;

  // What the gestures added to the two shapes that are there from the start.
  List<T> added<T extends CanvasElementData>() =>
      session.document.elements.whereType<T>().where((value) => value.id != 'a' && value.id != 'b').toList();

  setUp(() {
    session = EditorSession(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          ShapeElementData(
            id: 'a',
            position: Offset.zero,
            size: const Size(100, 100),
            kind: ShapeKind.rectangle,
            strokeColor: const ExactColor(0xff000000),
            strokeWidth: 2,
            fillColor: null,
          ),
          ShapeElementData(
            id: 'b',
            position: const Offset(200, 0),
            size: const Size(100, 100),
            kind: ShapeKind.rectangle,
            strokeColor: const ExactColor(0xff000000),
            strokeWidth: 2,
            fillColor: null,
          ),
        ],
      ),
    );
    viewport = TestInputViewport();
    menus = [];
    openFieldPressed = false;
    enabled = true;
    inputDisposed = false;
    input = CanvasInput(
      session: session,
      viewport: viewport,
      fontFamily: 'Inter',
      enabled: () => enabled && session.isLive,
      panSlop: (_) => 10,
      onCloseMenu: () {},
      onOpenMenu: (_, position) => menus.add(position),
      isOpenFieldAt: (_) => openFieldPressed,
      onMarquee: () {},
      onArrowEnd: () {},
    );
  });
  tearDown(() {
    if (!inputDisposed) input.dispose();
    session.dispose();
  });

  test('arrow ends snap in canvas coordinates at a fixed distance on screen', () {
    viewport.zoom = 2;
    input.chooseTool(CanvasTool.arrow);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    Offset end() => (input.gesture! as ArrowGesture).preview.geometry.end;
    input
      ..pointerDown(pointer.down(const Offset(390, 100), buttons: kPrimaryButton))
      ..pointerMove(pointer.move(const Offset(214, 100)));
    expect(end(), const Offset(107, 50), reason: '14 pixels away from the target on screen');
    input.pointerMove(pointer.move(const Offset(210, 100)));
    expect(end(), const Offset(100, 50));
    input.pointerUp(pointer.up());
    expect(added<ArrowElementData>().single.start, const Offset(200, 50));
    expect(
      added<ArrowElementData>().single.startAttachment,
      const ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left),
    );
    expect(
      added<ArrowElementData>().single.endAttachment,
      const ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.right),
    );
  });

  group('drawing gestures', () {
    const start = Offset(500, 300);
    const middle = Offset(600, 400);
    const last = Offset(700, 480);
    void expectDrawnTo(CanvasTool tool, Offset end) {
      expect(added(), hasLength(1));
      switch (tool) {
        case CanvasTool.pen:
          expect(added<PenElementData>().single.position + added<PenElementData>().single.points.last.position, end);
        case CanvasTool.arrow:
          expect(added<ArrowElementData>().single.end, end);
        case CanvasTool.shape:
          expect(
            added<ShapeElementData>().single.position & added<ShapeElementData>().single.size,
            Rect.fromPoints(start, end),
          );
        case _:
          final frame = added<FrameElementData>().single;
          expect(frame.position & frame.size, Rect.fromPoints(start, end));
      }
    }

    for (final tool in [CanvasTool.pen, CanvasTool.arrow, CanvasTool.shape, CanvasTool.frame]) {
      for (final (name, cancel) in <(String, void Function(TestPointer))>[
        ('a lost pointer', (pointer) => input.pointerCancel(pointer.cancel())),
        ('a tool change', (_) => input.chooseTool(CanvasTool.select)),
        ('undo', (_) => input.undo()),
        ('an interruption', (_) => input.interrupt()),
        ('the end of the session', (_) => session.endLifetime()),
      ]) {
        test('${tool.name} commits nothing after $name', () {
          input.chooseTool(tool);
          final pointer = TestPointer(1, PointerDeviceKind.mouse);
          input
            ..pointerDown(pointer.down(start))
            ..pointerMove(pointer.move(middle));
          expect(input.gesture, isNotNull);
          cancel(pointer);
          if (pointer.isDown) {
            input
              ..pointerMove(pointer.move(last))
              ..pointerUp(pointer.up());
          }
          expect(added(), isEmpty);

          if (!session.isLive) return;
          expect(input.gesture, isNull);
          input
            ..chooseTool(tool)
            ..pointerDown(pointer.down(start))
            ..pointerMove(pointer.move(last))
            ..pointerUp(pointer.up());
          expectDrawnTo(tool, last);
        });
      }

      test('${tool.name} commits once when the primary button is released before another one', () {
        input.chooseTool(tool);
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        input
          ..pointerDown(pointer.down(start))
          ..pointerMove(pointer.move(middle))
          ..pointerMove(pointer.move(middle, buttons: kPrimaryButton | kSecondaryButton));
        expect(added(), isEmpty);
        input.pointerMove(pointer.move(last, buttons: kSecondaryButton));
        expect(input.gesture, isNull);
        expectDrawnTo(tool, last);
        input
          ..pointerMove(pointer.move(const Offset(900, 600), buttons: kSecondaryButton))
          ..pointerUp(pointer.up());
        expectDrawnTo(tool, last);

        session.undo();
        expect(added(), isEmpty, reason: 'drawing is one undo step');
        input
          ..chooseTool(tool)
          ..pointerDown(pointer.down(start, buttons: kPrimaryButton))
          ..pointerMove(pointer.move(last))
          ..pointerUp(pointer.up());
        expectDrawnTo(tool, last);
      });

      testWidgets('${tool.name} ignores other pointers and secondary mouse presses', (tester) async {
        input.chooseTool(tool);
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        input
          ..pointerDown(pointer.down(start, buttons: kSecondaryButton))
          ..pointerMove(pointer.move(last))
          ..pointerUp(pointer.up());
        expect(input.gesture, isNull);
        expect(added(), isEmpty);

        final other = TestPointer(2, PointerDeviceKind.stylus);
        input
          ..pointerDown(pointer.down(start, buttons: kPrimaryButton))
          ..pointerDown(other.down(middle))
          ..pointerMove(other.move(const Offset(900, 600)))
          ..pointerUp(other.up());
        expect(added(), isEmpty);
        input
          ..pointerMove(pointer.move(last))
          ..pointerUp(pointer.up());
        expectDrawnTo(tool, last);
      });

      test('${tool.name} has let go of its gesture when it commits', () {
        input.chooseTool(tool);
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        final seen = <ActiveGesture?>[];
        input.addListener(() => seen.add(input.gesture));
        input.pointerDown(pointer.down(start));
        final gesture = input.gesture;
        input
          ..pointerMove(pointer.move(middle))
          ..pointerMove(pointer.move(last))
          ..pointerUp(pointer.up());
        expect(gesture, isNotNull);
        expect(seen.last, isNull);
        expect(seen.nonNulls, [gesture], reason: 'samples notify the gesture, not the whole canvas');
      });
    }

    for (final (tool, field, matches) in [
      (
        CanvasTool.text,
        EditorField.markdown,
        isA<TextElementData>()
            .having((a) => a.position, 'position', start / 2)
            .having((a) => a.size, 'size', const Size(420, 220))
            .having((a) => a.style.fontFamily, 'font', 'Inter')
            .having((a) => a.style.background, 'background', BlockBackgroundKind.glass),
      ),
      (
        CanvasTool.code,
        EditorField.source,
        isA<CodeElementData>()
            .having((a) => a.position, 'position', start / 2)
            .having((a) => a.size, 'size that fits the view', const Size(384, 284))
            .having((a) => a.background, 'background', BlockBackgroundKind.glass),
      ),
      (
        CanvasTool.media,
        EditorField.mediaUrl,
        isA<MediaElementData>().having((a) => a.position, 'position', start / 2).having((a) => a.width, 'width', 480),
      ),
    ]) {
      testWidgets('${tool.name} is placed on the press, open for typing and without a gesture', (tester) async {
        viewport.zoom = 2;
        input.chooseTool(tool);
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        input
          ..pointerDown(pointer.down(start, buttons: kSecondaryButton))
          ..pointerUp(pointer.up());
        expect(added(), isEmpty);
        input.pointerDown(pointer.down(start, buttons: kPrimaryButton));
        final placed = added().single;
        expect(placed, matches);
        expect(session.editing, (id: placed.id, field: field));
        expect(session.tool, CanvasTool.select);
        expect(input.gesture, isNull);
        input.pointerUp(pointer.up());
        expect(added(), [placed]);
        session.undo();
        expect(added(), isEmpty);
      });
    }

    test('a stylus draws with its side button held', () {
      input.chooseTool(CanvasTool.pen);
      final stylus = TestPointer(1, PointerDeviceKind.stylus);
      input
        ..pointerDown(stylus.down(start, buttons: kSecondaryStylusButton))
        ..pointerMove(stylus.move(last))
        ..pointerUp(stylus.up());
      expectDrawnTo(CanvasTool.pen, last);
    });

    test('leaving the canvas ends a stroke once, but no other drawing', () {
      for (final tool in [CanvasTool.pen, CanvasTool.shape]) {
        input.chooseTool(tool);
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        input
          ..pointerDown(pointer.down(start))
          ..pointerMove(pointer.move(middle))
          ..exit(const PointerExitEvent(pointer: 9, kind: PointerDeviceKind.mouse, position: last))
          ..exit(const PointerExitEvent(pointer: 1, kind: PointerDeviceKind.mouse, position: last));
        if (tool == CanvasTool.pen) {
          expect(input.gesture, isNull);
          expect(input.hasPointer(1), isTrue);
          expectDrawnTo(tool, last);
          input
            ..pointerMove(pointer.move(const Offset(900, 600)))
            ..exit(const PointerExitEvent(pointer: 1, kind: PointerDeviceKind.mouse, position: start))
            ..pointerUp(pointer.up());
          expectDrawnTo(tool, last);
          session.undo();
          input
            ..pointerDown(pointer.down(start))
            ..pointerUp(pointer.up());
          expectDrawnTo(tool, start);
          session.undo();
        } else {
          expect(added(), isEmpty);
          input
            ..pointerMove(pointer.move(last))
            ..pointerUp(pointer.up());
          expectDrawnTo(tool, last);
        }
      }
    });

    for (final canceled in [false, true]) {
      test('new pen options wait for the stroke after a ${canceled ? 'canceled' : 'finished'} one', () {
        input.chooseTool(CanvasTool.pen);
        final initial = session.defaults;
        final pointer = TestPointer(1, PointerDeviceKind.stylus);
        input.pointerDown(pointer.down(start));
        session.setDrawingDefaults(initial.copyWith(color: const ExactColor(0xfff44336), width: 8, streamline: 1));
        input
          ..pointerMove(pointer.move(last))
          ..pointerMove(pointer.move(middle));
        if (canceled) {
          input.pointerCancel(pointer.cancel());
          expect(added<PenElementData>(), isEmpty);
        } else {
          input.pointerUp(pointer.up());
          expect(added<PenElementData>().single.color, initial.color);
          expect(added<PenElementData>().single.width, initial.width);
          expect(added<PenElementData>().single.streamline, initial.streamline);
        }
        input
          ..pointerDown(pointer.down(start))
          ..pointerUp(pointer.up());
        expect(added<PenElementData>(), hasLength(canceled ? 1 : 2));
        expect(added<PenElementData>().last.color, const ExactColor(0xfff44336));
        expect(added<PenElementData>().last.width, 8);
        expect(added<PenElementData>().last.streamline, 1);
      });
    }

    test('RMB presses pin controls and LMB release commits while RMB remains held', () {
      const start = Offset(0, 200);
      input.chooseTool(CanvasTool.arrow);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      input.pointerDown(pointer.down(start));
      ArrowPreview preview() => (input.gesture! as ArrowGesture).preview;
      void move(Offset position, int buttons) => input.pointerMove(pointer.move(position, buttons: buttons));

      move(const Offset(50, 105), kPrimaryButton);
      move(const Offset(50, 105), kPrimaryButton | kSecondaryButton);
      final snapshot = preview().geometry;
      expect(snapshot.end, const Offset(50, 100));
      expect(snapshot.controls, const [Offset(50, 105)]);
      expect(preview().showControls, isTrue);
      move(const Offset(70, 180), kPrimaryButton | kSecondaryButton);
      expect(preview().geometry.controls, snapshot.controls);
      move(const Offset(70, 180), kPrimaryButton);
      expect(added<ArrowElementData>(), isEmpty);
      move(const Offset(70, 180), kPrimaryButton | kSecondaryButton);
      expect(preview().geometry.controls, const [Offset(50, 105), Offset(70, 180)]);
      expect(snapshot.controls, const [Offset(50, 105)]);
      move(const Offset(250, 108), kSecondaryButton);
      expect(input.gesture, isNull);
      expect(added<ArrowElementData>(), hasLength(1));
      expect(added<ArrowElementData>().single.end, const Offset(250, 100));
      expect(
        added<ArrowElementData>().single.endAttachment,
        const ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.bottom),
      );
      expect(added<ArrowElementData>().single.controls, const [Offset(50, 105), Offset(70, 180)]);
      move(const Offset(250, 150), kSecondaryButton);
      input.pointerUp(pointer.up());
      expect(added<ArrowElementData>(), hasLength(1));
      expect(added<ArrowElementData>().single.end, const Offset(250, 100));

      // The next arrow starts without the bends of the last one.
      input
        ..chooseTool(CanvasTool.arrow)
        ..pointerDown(pointer.down(start, buttons: kPrimaryButton))
        ..pointerMove(pointer.move(const Offset(0, 300)));
      expect(preview().showControls, isFalse);
      input.pointerUp(pointer.up());
      expect(added<ArrowElementData>().last.controls, [arrowControlPoint(start: start, end: const Offset(0, 300))]);
    });
  });

  group('a gesture left behind', () {
    test('by a widget that never reports its end gives way to the next press', () {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      for (final (tool, type) in [
        (CanvasTool.select, isA<MarqueeGesture>()),
        (CanvasTool.pen, isA<PenGesture>()),
      ]) {
        input
          ..chooseTool(CanvasTool.select)
          ..target('a').pointerDown(pointer.down(const Offset(30, 30)))
          ..pointerUp(pointer.up());
        expect(input.gesture, isA<WidgetGesture>(), reason: 'its recognizer may still report');
        session.chooseTool(tool);
        final next = TestPointer(2, PointerDeviceKind.mouse);
        input.pointerDown(next.down(const Offset(500, 300)));
        expect(input.gesture, type);
        input.pointerUp(next.up());
        expect(input.gesture, isNull);
      }
      expect(added<PenElementData>(), hasLength(1));
    });

    test('by a release while the canvas was blocked commits nothing and gives way', () {
      input.chooseTool(CanvasTool.shape);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      input
        ..pointerDown(pointer.down(const Offset(500, 300)))
        ..pointerMove(pointer.move(const Offset(600, 400)));
      enabled = false;
      input.pointerUp(pointer.up());
      enabled = true;
      expect(added<ShapeElementData>(), isEmpty);
      input
        ..pointerDown(pointer.down(const Offset(700, 300)))
        ..pointerMove(pointer.move(const Offset(800, 400)))
        ..pointerUp(pointer.up());
      expect(added<ShapeElementData>().single.position, const Offset(700, 300));
    });
  });

  test('a selection or erasing drag ends with its button even while another stays held', () {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(500, 300)))
      ..pointerMove(pointer.move(const Offset(600, 400), buttons: kPrimaryButton | kSecondaryButton))
      ..pointerMove(pointer.move(const Offset(620, 400), buttons: kSecondaryButton));
    expect(input.gesture, isNull);
    expect(session.selectedIds, {'b'});
    session.setSelection(const []);
    input
      ..pointerMove(pointer.move(const Offset(700, 400), buttons: kSecondaryButton))
      ..pointerUp(pointer.up());
    expect(session.selectedIds, isEmpty);

    viewport.hits = (position) => [if (position.dx < 100) 'a' else 'b'];
    input
      ..chooseTool(CanvasTool.eraser)
      ..pointerDown(pointer.down(const Offset(50, 50), buttons: kPrimaryButton))
      ..pointerMove(pointer.move(const Offset(50, 50), buttons: kPrimaryButton | kSecondaryButton))
      ..pointerMove(pointer.move(const Offset(250, 50), buttons: kSecondaryButton));
    expect(input.gesture, isNull);
    expect(session.document.elements, isEmpty);
    input
      ..pointerUp(pointer.up())
      ..undo();
    expect(session.document.elements, hasLength(2));
  });

  testWidgets('a secondary press in Select pans or opens the menu once, ending with that button', (tester) async {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(10, 10), buttons: kSecondaryButton))
      ..pointerMove(pointer.move(const Offset(12, 10)))
      ..pointerUp(pointer.up());
    expect(menus, [const Offset(12, 10)]);
    expect(viewport.deltas, isEmpty);

    input
      ..pointerDown(pointer.down(const Offset(10, 10), buttons: kSecondaryButton))
      ..pointerMove(pointer.move(const Offset(40, 10), buttons: kPrimaryButton | kSecondaryButton))
      ..pointerMove(pointer.move(const Offset(60, 10), buttons: kPrimaryButton));
    expect(viewport.ends, 1);
    final deltas = [...viewport.deltas];
    input
      ..pointerMove(pointer.move(const Offset(90, 10), buttons: kPrimaryButton))
      ..pointerUp(pointer.up());
    expect(viewport.deltas, deltas);
    expect(viewport.ends, 1);
    expect(menus, hasLength(1));
  });

  test('eraser delegates hits and groups its sweep into one undo operation', () {
    final arrow = ArrowElementData(
      id: 'arrow',
      start: const Offset(100, 50),
      end: const Offset(200, 50),
      controls: const [Offset(150, 40)],
      color: const ExactColor(0xff000000),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
      startAttachment: const ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.right),
      endAttachment: const ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left),
    );
    session.insert([arrow]);
    final snapshots = <List<String>>[];
    session.documentChanges.addListener(
      () => snapshots.add([for (final value in session.document.elements) value.id]),
    );
    viewport.hits = (position) => [if (position.dx < 100) 'a' else 'b'];
    input.chooseTool(CanvasTool.eraser);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(50, 50)))
      ..pointerMove(pointer.move(const Offset(250, 50)))
      ..pointerUp(pointer.up());
    expect(snapshots, [
      ['b', 'arrow'],
      ['arrow'],
    ]);
    final survivor = session.document.elements.single as ArrowElementData;
    expect(survivor.id, 'arrow');
    expect(survivor.startAttachment, isNull);
    expect(survivor.endAttachment, isNull);
    input.undo();
    expect(session.document.elements.map((element) => element.id), ['a', 'b', 'arrow']);
    expect(session.element('arrow'), arrow);
  });

  test('shape double-click requires one live target and preserves immediate taps', () {
    final pointer = TestPointer(41, PointerDeviceKind.mouse);
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 100);
    expect(session.controlsId, 'a');
    expect(session.editing, isNull);

    _rawTargetClick(input, pointer, 'b', const Offset(35, 35), 200);
    expect(session.editing, isNull);

    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 300);
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 400);
    expect(session.editing, (id: 'a', field: EditorField.markdown));
  });

  test('shape double-click is canceled by controls, modifiers, drags, and lifetimes', () {
    final pointer = TestPointer(42, PointerDeviceKind.mouse);

    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 100);
    final controlDown = pointer.down(const Offset(30, 30), timeStamp: const Duration(milliseconds: 200));
    // The handle, the element around it and the canvas all see one press.
    input
      ..target('a').pointerDown(controlDown, control: true)
      ..target('a').pointerDown(controlDown, onDoubleClick: () => fail('a control must not open its element'))
      ..pointerDown(controlDown)
      ..pointerUp(pointer.up(timeStamp: const Duration(milliseconds: 220)));
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 300);
    expect(session.editing, isNull);

    input.cancelDoubleClick();
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 400);
    input.modifierPressed.value = true;
    input.modifierPressed.value = false;
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 500);
    expect(session.editing, isNull);

    input.cancelDoubleClick();
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 600);
    final dragDown = pointer.down(const Offset(30, 30), timeStamp: const Duration(milliseconds: 700));
    input
      ..target('a').pointerDown(dragDown, onDoubleClick: () => fail('a drag must not open its element'))
      ..pointerDown(dragDown)
      ..pointerMove(pointer.move(const Offset(60, 30), timeStamp: const Duration(milliseconds: 710)))
      ..pointerUp(pointer.up(timeStamp: const Duration(milliseconds: 720)));
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 800);
    expect(session.editing, isNull);

    input.cancelDoubleClick();
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 900);
    final old = session.element('a')!;
    session
      ..delete(['a'])
      ..insert([old]);
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 1000);
    expect(session.editing, isNull);
  });

  for (final rejection in [
    null,
    'drag',
    'cancel',
    'navigation',
    'tool',
    'modifier',
    'timeout',
    'distance',
    'focused',
    'control',
    'object below',
  ]) {
    testWidgets(rejection == null ? 'quick text accepts a double-click' : 'quick text rejects $rejection', (
      tester,
    ) async {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      const position = Offset(500, 300);
      openFieldPressed = rejection == 'focused';
      if (rejection == 'object below') viewport.hits = (_) => ['a'];
      input.pointerDown(pointer.down(position, timeStamp: const Duration(milliseconds: 100)));
      if (rejection == 'drag') {
        input
          ..pointerMove(pointer.move(position + const Offset(30, 0)))
          ..pointerMove(pointer.move(position));
      }
      if (rejection == 'cancel') {
        input.pointerCancel(pointer.cancel());
      } else {
        input.pointerUp(pointer.up(timeStamp: const Duration(milliseconds: 120)));
      }
      viewport.hits = (_) => const [];
      if (rejection == 'navigation') input.cancelDoubleClick();
      if (rejection == 'tool') input.chooseTool(CanvasTool.pen);
      if (rejection == 'modifier') input.modifierPressed.value = true;
      if (rejection == 'control') {
        final control = TestPointer(3, PointerDeviceKind.mouse);
        input.target('a').pointerDown(control.down(Offset.zero), control: true);
        input.pointerUp(control.up());
      }
      final secondPosition = rejection == 'distance' ? position + const Offset(200, 0) : position;
      final time = rejection == 'timeout' ? 1000 : 200;
      input
        ..pointerDown(pointer.down(secondPosition, timeStamp: Duration(milliseconds: time)))
        ..pointerUp(pointer.up(timeStamp: Duration(milliseconds: time + 20)));
      expect(added<TextElementData>().map((value) => value.position), rejection == null ? [position] : isEmpty);
    });
  }

  test('a double-click adds text where the second press was', () {
    viewport.zoom = 2;
    for (final (time, position) in [(100, const Offset(500, 300)), (200, const Offset(520, 310))]) {
      final pointer = TestPointer(time, PointerDeviceKind.mouse);
      input
        ..pointerDown(pointer.down(position, timeStamp: Duration(milliseconds: time)))
        ..pointerUp(pointer.up(timeStamp: Duration(milliseconds: time + 20)));
    }
    final text = added<TextElementData>().single;
    expect(text.position, const Offset(260, 155));
    expect(text.style.background, BlockBackgroundKind.transparent);
    expect(session.editing, (id: text.id, field: EditorField.markdown));
  });

  for (final surface in ['empty', 'shape', 'text', 'code', 'media', 'arrow', 'pen']) {
    testWidgets('mouse quick text over $surface follows target routing', (tester) async {
      final elements = <CanvasElementData>[
        if (surface == 'shape') session.document.elements.first,
        if (surface == 'text')
          TextElementData(
            id: 'existing',
            position: Offset.zero,
            size: const Size(300, 240),
            markdown: 'Existing text',
            style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
          ),
        if (surface == 'code')
          CodeElementData(
            id: 'existing',
            position: Offset.zero,
            size: const Size(300, 240),
            language: CodeLanguage.dart,
            source: 'final value = 1;',
            title: '',
            showLineNumbers: false,
          ),
        if (surface == 'media')
          MediaElementData(
            id: 'existing',
            position: Offset.zero,
            width: 300,
            url: '',
          ),
        if (surface == 'arrow')
          ArrowElementData(
            id: 'existing',
            start: const Offset(20, 40),
            controls: const [Offset(60, 40)],
            end: const Offset(100, 40),
            color: const ExactColor(0xff000000),
            strokeStyle: ArrowStrokeStyle.solid,
            strokeWidth: 3,
          ),
        if (surface == 'pen') ...[
          PenElementData(
            id: 'stroke',
            position: Offset.zero,
            color: const ExactColor(0xff000000),
            width: 3,
            points: const [
              PenPointData(Offset(10, 50), pressure: 1),
              PenPointData(Offset(110, 50), pressure: 1),
            ],
          ),
          ShapeElementData(
            id: 'behind',
            position: const Offset(300, 0),
            size: const Size(100, 100),
            kind: ShapeKind.rectangle,
            strokeColor: const ExactColor(0xff000000),
            strokeWidth: 2,
            fillColor: null,
          ),
        ],
      ];
      await pumpCanvas(
        tester,
        TestLibraryStore(
          CanvasDocument(
            background: CanvasBackgroundKind.plain,
            elements: elements,
          ),
        ),
      );
      final editor = canvasSession(tester);
      final canvas = canvasController(tester)
        ..updateScalebyDelta(0.25, focalPoint: Offset.zero)
        ..scrollBy(const Offset(-160, -180));
      await tester.pumpAndSettle();
      final canvasPosition = switch (surface) {
        'arrow' => const Offset(60, 40),
        'pen' => const Offset(60, 50),
        _ => const Offset(40, 40),
      };
      final position = surface == 'empty' ? const Offset(520, 400) : (canvasPosition - canvas.offset) * canvas.scale;
      await _doubleClick(tester, position, PointerDeviceKind.mouse);
      if (surface == 'empty') {
        expect(editor.document.elements.length, elements.length + 1);
        final value = editor.document.elements.last as TextElementData;
        expect(value.position, canvas.offset + position / canvas.scale);
        expect(value.style.background, BlockBackgroundKind.transparent);
        expect(editor.controlsId, value.id);
        expect(editor.editing, (id: value.id, field: EditorField.markdown));
        final view = tester
            .widgetList<TextElementView>(find.byType(TextElementView))
            .firstWhere((view) => view.data.id == value.id);
        expect(view.resources.field.focusNode.hasFocus, isTrue);
        await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'Quick text');
        editor
          ..endTyping()
          ..undo();
        expect((editor.element(value.id)! as TextElementData).markdown, '');
        editor.undo();
        expect(editor.element(value.id), isNull);
        editor.redo();
        expect((editor.element(value.id)! as TextElementData).style.background, BlockBackgroundKind.transparent);
      } else {
        expect(editor.document.elements, hasLength(elements.length));
        expect(editor.document.elements.map((element) => element.id).toSet(), {
          for (final element in elements) element.id,
        });
        if (surface == 'pen') {
          expect(editor.selectedIds, {'stroke'});
          expect(editor.document.elements.map((element) => element.id), ['behind', 'stroke']);
        } else {
          final id = surface == 'shape' ? 'a' : 'existing';
          expect(editor.controlsId, id);
        }
        if (surface == 'text') {
          expect(editor.editing, (id: 'existing', field: EditorField.markdown));
          expect((editor.element('existing')! as TextElementData).markdown, 'Existing text');
        }
        if (surface == 'shape') {
          expect(editor.editing, (id: 'a', field: EditorField.markdown));
          final shape = tester.widget<ShapeElementView>(find.byType(ShapeElementView));
          expect(shape.resources.field.focusNode.hasFocus, isTrue);
        }
        if (surface == 'code') {
          expect((editor.element('existing')! as CodeElementData).source, 'final value = 1;');
        }
      }
    });
  }

  for (final objectFirst in [true, false]) {
    testWidgets('mixed ${objectFirst ? 'object-empty' : 'empty-object'} clicks do not insert text', (
      tester,
    ) async {
      await pumpCanvas(
        tester,
        TestLibraryStore(
          CanvasDocument(
            background: CanvasBackgroundKind.plain,
            elements: [session.document.elements.first],
          ),
        ),
      );
      final editor = canvasSession(tester);
      final canvas = canvasController(tester)
        ..updateScalebyDelta(0.25, focalPoint: Offset.zero)
        ..scrollBy(const Offset(-160, -180));
      await tester.pumpAndSettle();
      final objectPosition = (const Offset(95, 50) - canvas.offset) * canvas.scale;
      final emptyPosition = (const Offset(110, 50) - canvas.offset) * canvas.scale;
      expect((objectPosition - emptyPosition).distance, lessThanOrEqualTo(kDoubleTapSlop));
      await _doubleClick(
        tester,
        objectFirst ? objectPosition : emptyPosition,
        PointerDeviceKind.mouse,
        secondPosition: objectFirst ? emptyPosition : objectPosition,
      );
      expect(editor.document.elements, hasLength(1));
      expect(editor.document.elements.single, isA<ShapeElementData>());
      expect(editor.controlsId, objectFirst ? isNull : 'a');
      expect(editor.editing, isNull);
    });
  }

  testWidgets('a placed block takes typing, although its press lasts some frames', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    final editor = canvasSession(tester);
    for (final tool in [CanvasTool.text, CanvasTool.code, CanvasTool.media]) {
      editor.chooseTool(tool);
      await tester.pump();
      expect(tester.testTextInput.hasAnyClients, isFalse);
      final press = await tester.startGesture(const Offset(120, 200), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await press.up();
      await tester.pumpAndSettle();
      expect(editor.editing?.id, editor.document.elements.last.id, reason: '$tool');
      expect(tester.testTextInput.hasAnyClients, isTrue, reason: '$tool');
    }
  });

  testWidgets('focused editors keep double-click selection', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    await _doubleClick(tester, const Offset(120, 200), PointerDeviceKind.mouse);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'hello world');
    final editor = canvasSession(tester);
    final field = find.byKey(const ValueKey('text-markdown-editor'));
    await _doubleClick(tester, tester.getTopLeft(field) + const Offset(45, 36), PointerDeviceKind.mouse, start: 1000);
    expect(editor.document.elements, hasLength(1));
    final view = tester.widget<TextElementView>(find.byType(TextElementView));
    expect(view.resources.field.focusNode.hasFocus, isTrue);
    expect(view.resources.field.controller.selection.isCollapsed, isFalse);
  });

  for (final field in ['code', 'title', 'media']) {
    testWidgets('focused $field field keeps double-click gestures', (tester) async {
      await pumpCanvas(tester, TestLibraryStore());
      final editor = canvasSession(tester)..chooseTool(field == 'media' ? CanvasTool.media : CanvasTool.code);
      await clickAt(tester, const Offset(120, 200));
      if (field == 'title') await doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('code-title-tab'))));
      final finder = find.byKey(
        ValueKey(switch (field) {
          'code' => 'code-block-preview-surface',
          'title' => 'code-title-input',
          _ => 'media-url-field',
        }),
      );
      final position = field == 'title' ? tester.getCenter(finder) : tester.getTopLeft(finder) + const Offset(45, 20);
      await clickAt(tester, position);
      final focus = FocusManager.instance.primaryFocus;
      await _doubleClick(tester, position, PointerDeviceKind.mouse, start: 1000);
      expect(editor.document.elements, hasLength(1));
      expect(FocusManager.instance.primaryFocus, same(focus));
    });
  }

  for (final type in ['text', 'code', 'shape', 'media']) {
    testWidgets('$type resize handle rejects mouse quick text', (tester) async {
      const position = Offset(120, 200);
      final element = switch (type) {
        'text' => TextElementData(
          id: 'existing',
          position: position,
          size: const Size(240, 220),
          markdown: 'Existing',
          style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
        ),
        'code' => CodeElementData(
          id: 'existing',
          position: position,
          size: const Size(300, 260),
          language: CodeLanguage.dart,
          source: 'final value = 1;',
          title: '',
          showLineNumbers: false,
        ),
        'media' => MediaElementData(
          id: 'existing',
          position: position,
          width: 240,
          url: 'attachments/00000000-0000-4000-8000-000000000000.png',
        ),
        _ => (session.document.elements.first as ShapeElementData).copyWith(id: 'existing', position: position),
      };
      await pumpCanvas(
        tester,
        TestLibraryStore(
          CanvasDocument(
            background: CanvasBackgroundKind.plain,
            elements: [element],
          ),
        ),
        attachmentStore: TestAttachmentStore({
          'attachments/00000000-0000-4000-8000-000000000000.png': onePixelPngBytes,
        }),
      );
      final editor = canvasSession(tester)..setSelection(['existing']);
      await tester.pumpAndSettle();
      if (type == 'media') {
        await pumpUntil(tester, () => find.byKey(const ValueKey('media-resize-handle')).evaluate().isNotEmpty);
      }
      final handle = find.byKey(
        ValueKey(
          type == 'text' || type == 'code' ? '$type-block-resize-handle' : '$type-resize-handle',
        ),
      );
      await _doubleClick(tester, tester.getCenter(handle), PointerDeviceKind.mouse);
      expect(editor.document.elements, [element]);
      expect(editor.editing, isNull);
      final drag = await tester.startGesture(tester.getCenter(handle), kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(30, 20));
      await drag.moveBy(const Offset(30, 20));
      await drag.up();
      await tester.pumpAndSettle();
      expect(editor.document.elements, hasLength(1));
      expect(editor.document.elements.single, isNot(element));
    });
  }

  testWidgets('clicking the resize handle keeps a text block size, dragging sets it in one step', (
    tester,
  ) async {
    final element = TextElementData(
      id: 'text',
      position: const Offset(120, 200),
      size: const Size(240, 120),
      markdown: 'Existing',
      style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [element])),
    );
    final editor = canvasSession(tester)
      ..setBackground(CanvasBackgroundKind.dotGrid)
      ..finishOperation()
      ..setSelection(['text']);
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('text-block-resize-handle'));
    await clickAt(tester, tester.getCenter(handle));
    expect(editor.document.elements, [element]);
    editor.undo();
    expect(editor.document.background, CanvasBackgroundKind.plain, reason: 'the click adds no undo step');
    editor
      ..redo()
      ..setSelection(['text']);
    await tester.pumpAndSettle();

    await tester.drag(handle, const Offset(80, 60), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final resized = editor.element('text')! as TextElementData;
    expect(resized.size, const Size(320, 180));
    editor.undo();
    expect(editor.document.elements, [element]);
    expect(editor.document.background, CanvasBackgroundKind.dotGrid);
  });

  test('tool changes reject stale callbacks before a new target gesture', () {
    final first = TestPointer(1, PointerDeviceKind.mouse);
    final oldTarget = input.target('a')
      ..pointerDown(first.down(const Offset(30, 30)), control: true)
      ..transform(() => session.move(['a'], const Offset(10, 0)));
    input
      ..chooseTool(CanvasTool.pen)
      ..pointerUp(first.up());
    oldTarget.transform(() => session.move(['a'], const Offset(100, 0)));
    input.chooseTool(CanvasTool.select);
    final second = TestPointer(2, PointerDeviceKind.mouse);
    final current = input.target('a')..pointerDown(second.down(const Offset(40, 30)), control: true);
    oldTarget.transform(() => session.move(['a'], const Offset(100, 0)));
    current.transform(() => session.move(['a'], const Offset(20, 0)));
    input.pointerUp(second.up());
    current.finish();
    expect((session.element('a')! as ShapeElementData).position, const Offset(30, 0));
    session.undo();
    expect((session.element('a')! as ShapeElementData).position, const Offset(10, 0));
    current.move(const Offset(100, 0));
    expect((session.element('a')! as ShapeElementData).position, const Offset(10, 0));
  });

  test('press bindings reject old updates and completion during a replacement gesture', () {
    final first = TestPointer(1, PointerDeviceKind.mouse);
    final second = TestPointer(2, PointerDeviceKind.mouse);
    final position = (session.element('a')! as ShapeElementData).position;
    input.target('a').pointerDown(first.down(const Offset(30, 30)));
    final retired = input.bindObjectPress('a', first.pointer)!..move(const Offset(10, 0));
    input.pointerCancel(first.cancel());

    input.target('a').pointerDown(second.down(const Offset(30, 30)));
    final current = input.bindObjectPress('a', second.pointer)!;
    expect(input.bindObjectPress('a', first.pointer), isNull);
    retired
      ..move(const Offset(100, 0))
      ..finish();
    current.move(const Offset(20, 0));
    input.pointerUp(second.up());
    current.finish();
    expect((session.element('a')! as ShapeElementData).position, position + const Offset(30, 0));
    session.undo();
    expect((session.element('a')! as ShapeElementData).position, position + const Offset(10, 0));
  });

  for (final releaseFirst in [false, true]) {
    test('each click selects and promotes in its own undo step with raw release first $releaseFirst', () {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      for (final id in ['a', 'b']) {
        final target = input.target(id)..pointerDown(pointer.down(const Offset(30, 30)));
        if (releaseFirst) input.pointerUp(pointer.up());
        target.activate();
        if (!releaseFirst) input.pointerUp(pointer.up());
        expect(session.selectedIds, {id});
      }
      expect(session.document.elements.map((value) => value.id), ['a', 'b']);
      session.undo();
      expect(session.document.elements.map((value) => value.id), ['b', 'a']);
      session.undo();
      expect(session.document.elements.map((value) => value.id), ['a', 'b']);
    });
  }

  test('a click reports a reselection only if its element was the only selected one before the press', () {
    var opened = 0;
    void click(String id) {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final target = input.target(id)..pointerDown(pointer.down(const Offset(30, 30)));
      input.pointerUp(pointer.up());
      target.activate(onReselect: () => opened++);
      expect(session.selectedIds, {id});
    }

    click('a');
    expect(opened, 0);
    click('a');
    expect(opened, 1);
    session.setSelection(['a', 'b']);
    click('a');
    expect(opened, 1);
    session.editField((id: 'a', field: EditorField.markdown));
    click('a');
    expect(opened, 1);

    void activateFromKeyboard() => input.target('b').activateWithoutPress(onReselect: () => opened++);
    activateFromKeyboard();
    expect(session.selectedIds, {'b'});
    expect(opened, 1);
    activateFromKeyboard();
    expect(opened, 2);
  });

  test('a click needs its own accepted press on the object, without a drag', () {
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final canceled = input.target('a')..pointerDown(mouse.down(const Offset(30, 30)));
    input.pointerCancel(mouse.cancel());
    canceled.activate();
    expect(session.selectedIds, isEmpty);

    final control = input.target('a')..pointerDown(mouse.down(const Offset(30, 30)), control: true);
    input.pointerUp(mouse.up());
    control.activate();
    expect(session.selectedIds, isEmpty);

    final dragged = input.target('b')
      ..pointerDown(mouse.down(const Offset(230, 30)))
      ..move(const Offset(20, 0));
    session.setSelection(const []);
    dragged.activate();
    expect(session.selectedIds, isEmpty);
    input.pointerUp(mouse.up());
    dragged.finish();
  });

  test('a click does nothing while blocked, in another tool, or for a retired target', () {
    void expectIgnored(CanvasInputTarget target) {
      target.activate(onReselect: () => fail('a rejected click must not open anything'));
      expect(session.selectedIds, isEmpty);
    }

    enabled = false;
    expectIgnored(input.target('a'));
    enabled = true;
    input.chooseTool(CanvasTool.pen);
    expectIgnored(input.target('a'));
    input.chooseTool(CanvasTool.select);

    final removed = input.target('a');
    final element = session.element('a')!;
    session
      ..delete(['a'])
      ..insert([element]);
    expectIgnored(removed);

    final restored = input.target('b');
    session
      ..setBackground(CanvasBackgroundKind.dotGrid)
      ..finishOperation()
      ..undo();
    expectIgnored(restored);

    final disposed = input.target('a');
    input.dispose();
    inputDisposed = true;
    expectIgnored(disposed);
  });

  group('a press', () {
    const field = (id: 'a', field: EditorField.markdown);
    final typing = Typing(field);
    late TestPointer pointer;
    setUp(() => pointer = TestPointer(1, PointerDeviceKind.mouse));

    Offset position(String id) => (session.element(id)! as ShapeElementData).position;
    void start(CanvasInteraction before) => switch (before) {
      Selection(:final ids) => session.setSelection(ids),
      Typing(:final field) => session.editField(field),
    };

    for (final (name, before) in [
      ('nothing', Selection()),
      ('a selection', Selection(['a', 'b'])),
      ('typing', typing),
    ]) {
      test('changes $name only once it becomes a click or drag', () {
        start(before);
        final unchanged = session.interaction;
        final document = session.document;
        final target = input.target('b');
        for (final press in <void Function(PointerDownEvent)>[
          target.pointerDown,
          (down) => target.pointerDown(down, control: true),
          input.pointerDown,
          (down) {
            input.modifierPressed.value = true;
            target.pointerDown(down);
          },
        ]) {
          press(pointer.down(Offset.zero));
          expect(session.interaction, same(unchanged));
          input.pointerCancel(pointer.cancel());
          expect(session.interaction, same(unchanged));
          expect(session.document, same(document));
        }
      });
    }

    test('dragging a selected object moves the whole selection, and clicking it keeps only that object', () {
      session.setSelection(['a', 'b']);
      final dragged = input.target('a')
        ..pointerDown(pointer.down(Offset.zero))
        ..move(const Offset(20, 0));
      input.pointerUp(pointer.up());
      dragged.finish();
      expect(session.selectedIds, {'a', 'b'});
      expect((position('a'), position('b')), (const Offset(20, 0), const Offset(220, 0)));

      final clicked = input.target('a')..pointerDown(pointer.down(Offset.zero));
      input.pointerUp(pointer.up());
      clicked.activate();
      expect(session.selectedIds, {'a'});
    });

    for (final (name, before) in [
      ('another selection', Selection(['a'])),
      ('typing elsewhere', typing),
    ]) {
      test('dragging an unselected object after $name selects and moves only that object', () {
        start(before);
        final dragged = input.target('b')
          ..pointerDown(pointer.down(Offset.zero))
          ..move(const Offset(20, 0));
        expect(session.selectedIds, {'b'});
        input.pointerUp(pointer.up());
        dragged.finish();
        expect(session.selectedIds, {'b'});
        expect((position('a'), position('b')), (Offset.zero, const Offset(220, 0)));
      });
    }

    test('using a handle ends typing and selects its object, dragged or not', () {
      for (final dragged in [true, false]) {
        session.editField(field);
        final handle = input.target('a')..pointerDown(pointer.down(Offset.zero), control: true);
        if (dragged) handle.resize(const Offset(10, 0));
        input.pointerUp(pointer.up());
        handle.finish();
        expect(session.editing, isNull);
        expect(session.selectedIds, {'a'});
      }
      expect((session.element('a')! as ShapeElementData).size, const Size(110, 100));
    });

    test('in the open field belongs to the field', () {
      session.editField(field);
      final down = pointer.down(Offset.zero);
      final target = input.target('a')
        ..pointerDown(down, field: EditorField.markdown)
        // The element around the field sees the same press.
        ..pointerDown(down);
      expect(target.bindPress(1), isNull);
      input
        ..pointerDown(down)
        ..pointerMove(pointer.move(const Offset(60, 0)))
        ..pointerUp(pointer.up());
      expect(session.editing, field);
      expect(input.gesture, isNull);
    });

    test('on the object being typed in, but outside its field, selects it when clicked', () {
      session.editField(field);
      final target = input.target('a')..pointerDown(pointer.down(Offset.zero));
      input.pointerUp(pointer.up());
      target.activate();
      expect(session.editing, isNull);
      expect(session.selectedIds, {'a'});
    });

    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.stylus]) {
      test('on empty canvas clears the state on a ${kind.name} release', () {
        final pointer = TestPointer(1, kind);
        for (final before in [
          Selection(['a', 'b']),
          typing,
        ]) {
          start(before);
          input
            ..pointerDown(pointer.down(const Offset(500, 300)))
            ..pointerUp(pointer.up());
          expect(session.editing, isNull);
          expect(session.selectedIds, isEmpty);
        }
      });
    }

    test('on empty canvas ends typing once it becomes a drag', () {
      session.editField(field);
      input
        ..pointerDown(pointer.down(const Offset(500, 300)))
        ..pointerMove(pointer.move(const Offset(505, 300)));
      expect(session.editing, field);
      input.pointerMove(pointer.move(const Offset(600, 400)));
      expect(session.editing, isNull);
      expect(session.selectedIds, isEmpty);
      expect((input.gesture! as MarqueeGesture).ids, {'b'});
    });
  });

  group('a resize', () {
    late TestPointer pointer;
    setUp(() {
      pointer = TestPointer(1, PointerDeviceKind.mouse);
      session.insert([
        const FrameElementData(
          id: 'frame',
          position: Offset(400, 0),
          size: Size(300, 200),
          color: ExactColor(0xff000000),
        ),
        (session.element('a')! as ShapeElementData).copyWith(
          id: 'turned',
          position: const Offset(0, 300),
          rotation: math.pi / 2,
        ),
        MediaElementData(
          id: 'image',
          position: const Offset(400, 300),
          width: 400,
          url: 'https://example.com/image.png',
        ),
      ]);
    });

    Rect body(String id) => session.layout.body(session.element(id)!);
    CanvasInputTarget press(String id) => input.target(id)..pointerDown(pointer.down(Offset.zero), control: true);
    void release(CanvasInputTarget handle) {
      input.pointerUp(pointer.up());
      handle.finish();
    }

    // Each ends with its handle 40 to the right and 30 below where it was.
    for (final (id, resized) in [
      ('a', const Rect.fromLTWH(0, 0, 140, 130)),
      ('frame', const Rect.fromLTWH(400, 0, 340, 230)),
      // Turned by 90 degrees, its width points down and its height to the left. Its top right corner stays.
      ('turned', Rect.fromCenter(center: const Offset(70, 365), width: 130, height: 60)),
      // At 4:3, a handle moved by (40, 30) is on the diagonal.
      ('image', const Rect.fromLTWH(400, 300, 440, 330)),
    ]) {
      test('of $id past its minimum brings the corner back under the pointer after a zoom', () {
        final handle = press(id)
          ..resize(const Offset(-500, -500))
          ..resize(const Offset(-100, 200));
        viewport.zoom = 2;
        handle.resize(const Offset(1280, 660));
        release(handle);
        expect(body(id), rectMoreOrLessEquals(resized, epsilon: 1e-9));
      });
    }

    test('keeps the shape of an image that loads meanwhile, also after Escape', () {
      final before = body('image');
      final handle = press('image')..resize(const Offset(40, 30));
      session.setMediaAspectRatio('image', 2);
      handle.resize(const Offset(40, 10));
      expect(body('image'), rectMoreOrLessEquals(const Rect.fromLTWH(400, 300, 480, 240), epsilon: 1e-9));

      input.cancelGesture();
      expect(body('image'), before.topLeft & const Size(400, 200));
      expect((session.element('image')! as MediaElementData).aspectRatio, 2);
      session.undo();
      expect(session.element('image'), isNull, reason: 'the canceled drag left no step');
    });
  });

  test('a dragged arrow end lets go of an image whose loaded shape moves the point it snapped to', () {
    session.insert([
      MediaElementData(
        id: 'image',
        position: const Offset(400, 300),
        width: 400,
        url: 'https://example.com/image.png',
      ),
      ArrowElementData(
        id: 'arrow',
        start: const Offset(0, 600),
        controls: const [Offset(100, 600)],
        end: const Offset(200, 600),
        color: const ExactColor(0xff000000),
        strokeStyle: ArrowStrokeStyle.solid,
        strokeWidth: 2,
      ),
    ]);
    const release = Offset(600, 605);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final tip = input.target('arrow')
      ..pointerDown(pointer.down(const Offset(200, 600)), control: true)
      ..dragArrowPoint(2, release);
    final drag = (input.gesture! as WidgetGesture).arrowEnd!;
    expect(drag.snapPoint, const Offset(600, 600));
    session.setMediaAspectRatio('image', 2);
    expect(drag.snapPoint, isNull);

    input.pointerUp(pointer.up());
    tip.finish();
    final arrow = session.element('arrow')! as ArrowElementData;
    expect(arrow.endAttachment, isNull);
    expect(arrow.end, release);
  });

  group('a Ctrl-click', () {
    const field = (id: 'a', field: EditorField.markdown);
    late TestPointer pointer;
    setUp(() {
      pointer = TestPointer(1, PointerDeviceKind.mouse);
      input.modifierPressed.value = true;
    });

    void ctrlClick(String id, {bool control = false, Offset drag = Offset.zero}) {
      final down = pointer.down(Offset.zero);
      input
        ..target(id).pointerDown(down, control: control)
        ..pointerDown(down)
        ..pointerMove(pointer.move(drag))
        ..pointerMove(pointer.move(Offset.zero))
        ..pointerUp(pointer.up());
    }

    test('adds and removes on release, also on a handle', () {
      ctrlClick('a');
      expect(session.selectedIds, {'a'});
      ctrlClick('b', control: true);
      expect(session.selectedIds, {'a', 'b'});
      ctrlClick('a');
      expect(session.selectedIds, {'b'});
    });

    test('raises only an object that it adds, as one undo step', () {
      ctrlClick('a');
      expect(session.document.elements.map((value) => value.id), ['b', 'a']);
      ctrlClick('b');
      expect(session.document.elements.map((value) => value.id), ['a', 'b']);
      ctrlClick('a');
      expect(session.document.elements.map((value) => value.id), ['a', 'b']);
      input.undo();
      expect(session.document.elements.map((value) => value.id), ['b', 'a']);
    });

    test('counts the object being typed in as selected', () {
      for (final (id, selected) in [
        ('b', {'a', 'b'}),
        ('a', {'a'}),
      ]) {
        session.editField(field);
        ctrlClick(id);
        expect(session.editing, isNull);
        expect(session.selectedIds, selected);
      }
    });

    test('that turns into a drag does nothing, even if the pointer returns', () {
      session.editField(field);
      final document = session.document;
      for (final control in [false, true]) {
        ctrlClick('b', control: control, drag: const Offset(40, 0));
      }
      expect(session.editing, field);
      expect(session.document, same(document));
    });

    test('on empty canvas keeps the selection, or selects the object being typed in', () {
      for (final (before, selected) in [
        (() => session.setSelection(['a', 'b']), {'a', 'b'}),
        (() => session.editField(field), {'a'}),
      ]) {
        before();
        input
          ..pointerDown(pointer.down(const Offset(500, 300)))
          ..pointerUp(pointer.up());
        expect(session.editing, isNull);
        expect(session.selectedIds, selected);
      }
    });
  });

  test('Alt-drag leaves the state alone until release, then selects the copies', () async {
    await simulateKeyDownEvent(LogicalKeyboardKey.altLeft);
    addTearDown(() => simulateKeyUpEvent(LogicalKeyboardKey.altLeft));
    for (final before in [
      ['a', 'b'],
      ['b'],
    ]) {
      session.setSelection(before);
      final originals = session.document.elements.map((value) => value.id).toSet();
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final target = input.target('a')
        ..pointerDown(pointer.down(Offset.zero))
        ..move(const Offset(30, 0));
      final copies = session.document.elements.map((value) => value.id).toSet().difference(originals);
      expect(copies, hasLength(before.contains('a') ? 2 : 1));
      expect(session.selectedIds, before.toSet());
      input.pointerUp(pointer.up());
      target.finish();
      expect(session.selectedIds, copies);
      expect((session.element('a')! as ShapeElementData).position, Offset.zero);
    }
  });

  for (final interrupt in [true, false]) {
    test('${interrupt ? 'an interrupted' : 'a replaced'} press cannot drop into a later gesture', () {
      session.insert([
        const FrameElementData(
          id: 'frame',
          position: Offset(-500, -500),
          size: Size(2000, 2000),
          color: ExactColor(0xff000000),
        ),
      ]);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final old = input.target('a')
        ..pointerDown(pointer.down(Offset.zero))
        ..move(const Offset(10, 0));
      expect(input.moving, {'a'});
      if (interrupt) {
        session.finishOperation();
        expect(input.moving, isEmpty);
        old.move(const Offset(100, 0));
      }
      input.pointerUp(pointer.up());
      final next = input.target('b')
        ..pointerDown(pointer.down(const Offset(200, 0)))
        ..move(const Offset(10, 0));
      old.finish();
      expect(input.moving, {'b'});
      input.pointerUp(pointer.up());
      next.finish();
      expect(session.members('frame').map((value) => value.id), ['b']);
      expect((session.element('a')! as ShapeElementData).position, const Offset(10, 0));
    });
  }

  test('an old completion cannot split a newer target transform', () {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final old = input.target('a')
      ..pointerDown(pointer.down(const Offset(30, 30)), control: true)
      ..transform(() => session.move(['a'], const Offset(10, 0)));
    input.pointerUp(pointer.up());
    old.finish();
    final current = input.target('b')
      ..pointerDown(pointer.down(const Offset(230, 30)), control: true)
      ..transform(() => session.move(['b'], const Offset(10, 0)));
    old.finish();
    current.transform(() => session.move(['b'], const Offset(20, 0)));
    input.pointerUp(pointer.up());
    current.finish();
    session.undo();
    expect((session.element('b')! as ShapeElementData).position, const Offset(200, 0));
    expect((session.element('a')! as ShapeElementData).position, const Offset(10, 0));
  });

  test('one finger does not steal a stylus stroke', () {
    input.chooseTool(CanvasTool.pen);
    final stylus = TestPointer(1, PointerDeviceKind.stylus);
    final touch = TestPointer(2);
    input
      ..pointerDown(stylus.down(const Offset(10, 10)))
      ..pointerDown(touch.down(const Offset(200, 200)))
      ..pointerMove(stylus.move(const Offset(40, 30)));
    expect((input.gesture! as PenGesture).points.last.position, const Offset(40, 30));
    input
      ..pointerUp(touch.up())
      ..pointerUp(stylus.up());
    expect(input.gesture, isNull);
    expect(added<PenElementData>(), hasLength(1));
  });

  testWidgets('finger gestures leave canvas edits to Grid navigation', (tester) async {
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        PenElementData(
          id: 'pen',
          position: const Offset(100, 250),
          color: const ExactColor(0xff000000),
          width: 3,
          points: const [PenPointData(Offset(0, 50), pressure: 0.5), PenPointData(Offset(100, 50), pressure: 0.5)],
        ),
        CodeElementData(
          id: 'code',
          position: const Offset(250, 220),
          size: const Size(280, 240),
          language: CodeLanguage.dart,
          source: 'value',
          title: 'title',
          showLineNumbers: true,
        ),
      ],
    );
    await pumpCanvas(tester, TestLibraryStore(document));
    final editor = canvasSession(tester);
    final canvas = canvasController(tester);
    const touch = PointerDeviceKind.touch;

    final navigation = await tester.startGesture(const Offset(650, 450));
    await navigation.moveBy(const Offset(60, 30));
    await navigation.up();
    await tester.pumpAndSettle();
    expect(canvas.offset, isNot(Offset.zero));

    for (final tool in [CanvasTool.pen, CanvasTool.arrow, CanvasTool.shape]) {
      editor.chooseTool(tool);
      final draw = await tester.startGesture(const Offset(650, 450));
      await draw.moveBy(const Offset(60, 30));
      await draw.up();
      await tester.pumpAndSettle();
      expect(editor.document.elements.map((element) => element.id), ['pen', 'code']);
    }

    for (final tool in [CanvasTool.text, CanvasTool.code, CanvasTool.media]) {
      editor.chooseTool(tool);
      await tester.tapAt(const Offset(650, 450));
      await tester.pumpAndSettle();
      expect(editor.document.elements.map((element) => element.id), ['pen', 'code']);
    }

    editor.chooseTool(CanvasTool.select);
    await _doubleClick(tester, const Offset(650, 450), touch);
    expect(editor.document.elements.map((element) => element.id), ['pen', 'code']);

    final position = (editor.element('code')! as CodeElementData).position;
    final move = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('code-block-preview-surface'))),
    );
    await move.moveBy(const Offset(60, 30));
    await move.up();
    await tester.pumpAndSettle();
    expect((editor.element('code')! as CodeElementData).position, position);

    editor.setSelection(['code']);
    await tester.pumpAndSettle();
    final size = (editor.element('code')! as CodeElementData).size;
    final resize = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('code-block-resize-handle'))),
    );
    await resize.moveBy(const Offset(60, 30));
    await resize.up();
    await tester.pumpAndSettle();
    expect((editor.element('code')! as CodeElementData).size, size);

    editor.chooseTool(CanvasTool.eraser);
    final erase = await tester.startGesture(tester.getCenter(find.byType(PenElementView)));
    await erase.moveBy(const Offset(60, 30));
    await erase.up();
    await tester.pumpAndSettle();
    expect(editor.document.elements.map((element) => element.id), ['pen', 'code']);
  });

  testWidgets('mouse and stylus still draw strokes', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    final editor = canvasSession(tester)..chooseTool(CanvasTool.pen);

    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.stylus]) {
      final start = Offset(200 + editor.document.elements.length * 100, 300);
      final draw = await tester.startGesture(start, kind: kind);
      await draw.moveBy(const Offset(60, 30));
      await draw.up();
      await tester.pumpAndSettle();
    }
    expect(editor.document.elements.whereType<PenElementData>(), hasLength(2));
  });

  test('a toggling marquee skips an element that is deleted meanwhile', () {
    session.setSelection(['a', 'b']);
    input.modifierPressed.value = true;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(400, 400)))
      ..pointerMove(pointer.move(const Offset(450, 450)));
    // The marquee covers only b.
    expect((input.gesture! as MarqueeGesture).ids, {'a'});
    session.delete(['a']);
    input.pointerUp(pointer.up());
    expect(session.selectedIds, isEmpty);
    expect(input.gesture, isNull);
  });

  for (final (name, drop) in <(String, void Function(TestPointer))>[
    ('a lost pointer', (pointer) => input.pointerCancel(pointer.cancel())),
    ('an interruption', (_) => input.interrupt()),
    ('Escape', (_) => input.cancelGesture()),
  ]) {
    testWidgets('$name during a pan keeps the open field and its typing in one undo step', (tester) async {
      const field = (id: 'a', field: EditorField.markdown);
      String text() => (session.element('a')! as ShapeElementData).text;
      session
        ..editField(field)
        ..setMarkdown('a', 'one');
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      input
        ..pointerDown(pointer.down(const Offset(500, 300), buttons: kSecondaryButton))
        ..pointerMove(pointer.move(const Offset(560, 300)));
      expect(viewport.deltas, isNotEmpty);
      drop(pointer);
      expect(input.gesture, isNull);
      expect(session.editing, field);
      expect(text(), 'one');
      session
        ..setMarkdown('a', 'one two')
        ..undo();
      expect(text(), isEmpty);
    });
  }

  test('canceling a drag keeps an edit that landed before its press', () {
    // A slow link paste ends no operation, because a drag may be running when it lands.
    session.setMarkdown('a', 'late');
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(500, 300)))
      ..pointerMove(pointer.move(const Offset(600, 400)))
      ..cancelGesture();
    expect((session.element('a')! as ShapeElementData).text, 'late');
  });

  group('a press on the options panel', () {
    const field = (id: 'a', field: EditorField.markdown);
    late TestPointer pointer;
    late double width;
    ShapeElementData shape() => session.element('a')! as ShapeElementData;
    void press() => input.optionsPointerDown(pointer.down(const Offset(900, 100)));
    void release() => input.pointerUp(pointer.up());
    void setWidth(double value) =>
        input.editOption<ShapeElementData>('a', (shape) => shape.copyWith(strokeWidth: value));
    setUp(() {
      pointer = TestPointer(1, PointerDeviceKind.mouse);
      width = shape().strokeWidth;
    });

    for (final (name, end) in <(String, void Function())>[
      ('a release', release),
      ('a lost pointer', () => input.pointerCancel(pointer.cancel())),
      ('an interruption', () => input.interrupt()),
    ]) {
      test('is one step that $name finishes, apart from the typing before and after it', () {
        session
          ..editField(field)
          ..setMarkdown('a', 'one');
        press();
        expect(input.pressing, isTrue);
        setWidth(4);
        setWidth(6);
        end();
        expect(input.gesture, isNull);
        expect(session.editing, field);
        session
          ..setMarkdown('a', 'one two')
          ..undo();
        expect((shape().text, shape().strokeWidth), ('one', 6));
        session.undo();
        expect((shape().text, shape().strokeWidth), ('one', width));
        session.undo();
        expect((shape().text, shape().strokeWidth), ('', width));
      });
    }

    test('without a real change neither splits the typing nor clears Redo', () {
      for (final escape in [false, true]) {
        void end() {
          if (escape) input.cancelGesture();
          release();
        }

        setWidth(4);
        session.undo();
        press();
        setWidth(width);
        end();
        session.redo();
        expect(shape().strokeWidth, 4);
        session
          ..undo()
          ..editField(field)
          ..setMarkdown('a', 'one');
        press();
        setWidth(width);
        end();
        expect((session.editing, shape().text), (field, 'one'));
        session
          ..setMarkdown('a', 'one two')
          ..undo();
        expect(shape().text, '');
      }
    });

    test('returns to its start with Escape, keeps typing and ignores what it reports until the release', () async {
      session
        ..editField(field)
        ..setMarkdown('a', 'one');
      final start = session.document;
      final defaults = session.defaults;
      void expectStart() => expect((session.document, session.defaults, session.editing), (start, defaults, field));
      press();
      setWidth(6);
      session.setDrawingDefaults(defaults.copyWith(width: 8));
      input.cancelGesture();
      expectStart();
      setWidth(8);
      expectStart();
      release();
      expectStart();
      await null;
      session.undo();
      expect(shape().text, '');
      setWidth(8);
      expect(shape().strokeWidth, 8, reason: 'the release ends the press');
    });

    test('ends when another edit finishes the operation', () {
      press();
      setWidth(4);
      session.insert([shape().copyWith(id: 'pasted')]);
      expect(input.gesture, isNull);
      setWidth(6);
      expect(shape().strokeWidth, 4);
    });
  });

  test('a removed and reinserted ID does not revive its old input binding', () {
    final value = session.element('a')!;
    final oldTarget = input.target('a');
    session
      ..delete(['a'])
      ..insert([value]);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    oldTarget
      ..pointerDown(pointer.down(const Offset(30, 30)))
      ..activate()
      ..move(const Offset(100, 0));
    expect(session.controlsId, isNull);
    expect((session.element('a')! as ShapeElementData).position, Offset.zero);
  });

  testWidgets('pan cancellation keeps full initial displacement and never flings', (tester) async {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(10, 10), buttons: kSecondaryButton))
      ..pointerMove(pointer.move(const Offset(13, 10)));
    expect(viewport.deltas, isEmpty);
    input.pointerMove(pointer.move(const Offset(30, 10)));
    expect(viewport.deltas, [const Offset(20, 0)]);
    input.pointerCancel(pointer.cancel());
    expect(viewport.ends, 0);
  });

  testWidgets('drawing tools receive drags started over text blocks', (
    tester,
  ) async {
    const style = TextNodeStyle(
      fontFamily: 'Source Serif 4',
      color: ExactColor(0xff201C1A),
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(
        CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [
            TextElementData(
              id: 'drawing-surface',
              position: const Offset(100, 160),
              size: const Size(240, 300),
              markdown: 'Drawing surface',
              style: style,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('toolbar-arrow')));
    await tester.pump();
    final arrowDrag = await tester.startGesture(
      const Offset(140, 200),
      kind: PointerDeviceKind.mouse,
    );
    await arrowDrag.moveTo(const Offset(300, 240));
    await tester.pump();
    expect(find.byKey(const ValueKey('arrow-preview')), findsOneWidget);
    await arrowDrag.up();
    await tester.pump();
    expect(find.byType(ArrowElementView), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toolbar-shape')));
    await tester.pump();
    final shapeDrag = await tester.startGesture(
      const Offset(140, 380),
      kind: PointerDeviceKind.mouse,
    );
    await shapeDrag.moveTo(const Offset(300, 420));
    await tester.pump();
    expect(find.byKey(const ValueKey('shape-preview')), findsOneWidget);
    await shapeDrag.up();
    await tester.pump();
    expect(find.byType(ShapeElementView), findsOneWidget);
  });
}

void _rawTargetClick(CanvasInput input, TestPointer pointer, String id, Offset position, int time) {
  final target = input.target(id);
  final down = pointer.down(position, timeStamp: Duration(milliseconds: time));
  target.pointerDown(down, onDoubleClick: () => target.activate(edit: EditorField.markdown));
  final press = target.bindPress(pointer.pointer);
  input
    ..pointerDown(down)
    ..pointerUp(pointer.up(timeStamp: Duration(milliseconds: time + 20)));
  // A recognizer reports the click after the raw release, if its press still counts.
  if (press?.current == true) target.activate();
}

Future<void> _doubleClick(
  WidgetTester tester,
  Offset position,
  PointerDeviceKind kind, {
  int start = 100,
  Offset? secondPosition,
}) async {
  final first = await tester.createGesture(kind: kind);
  await first.down(position, timeStamp: Duration(milliseconds: start));
  await first.up(timeStamp: Duration(milliseconds: start + 20));
  await tester.pump(const Duration(milliseconds: 80));
  final second = await tester.createGesture(kind: kind);
  await second.down(secondPosition ?? position, timeStamp: Duration(milliseconds: start + 100));
  await second.up(timeStamp: Duration(milliseconds: start + 120));
  await tester.pumpAndSettle();
}
