// Verifies pointer ownership, cancellation, and tool routing over canvas objects.
// Uses a measured viewport substitute and focused canvas integration.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/canvas_input_viewport.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/gestures/arrow_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/editor/gestures/pen_gesture.dart';
import 'package:elseplane/canvas/geometry/arrow_anchor_geometry.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late EditorSession session;
  late CanvasInput input;
  late _Viewport viewport;
  late List<Set<String>> drops;
  late List<Offset> addedText;
  late List<Offset> snapSamples;
  late List<List<String>> removalBatches;
  late List<RawPenStroke> strokes;
  late List<ArrowElementData> arrows;
  late List<ShapeElementData> shapes;
  late List<Rect> frames;
  late List<Offset> menus;
  late List<Offset> placed;
  late ArrowSnap? Function(Offset) snapArrow;
  var focusedEditor = false;
  var enabled = true;
  var inputDisposed = false;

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
            strokeColor: const Color(0xff000000),
            strokeWidth: 2,
            fillColor: null,
          ),
          ShapeElementData(
            id: 'b',
            position: const Offset(200, 0),
            size: const Size(100, 100),
            kind: ShapeKind.rectangle,
            strokeColor: const Color(0xff000000),
            strokeWidth: 2,
            fillColor: null,
          ),
        ],
      ),
      initialColor: const Color(0xff000000),
    );
    viewport = _Viewport();
    drops = [];
    addedText = [];
    snapSamples = [];
    removalBatches = [];
    strokes = [];
    arrows = [];
    shapes = [];
    frames = [];
    menus = [];
    placed = [];
    snapArrow = (_) => null;
    focusedEditor = false;
    enabled = true;
    inputDisposed = false;
    input = CanvasInput(
      session: session,
      viewport: viewport,
      enabled: () => enabled && session.isLive,
      panSlop: (_) => 10,
      onCloseMenu: () {},
      onOpenMenu: (_, position) => menus.add(position),
      onEndEditing: ({commitMediaDraft = true, keepActive = false}) {
        session.editField(null);
        if (!keepActive) session.setActive(null);
      },
      onFocusElement: (id, {edit = false}) {
        if (edit) session.editField((id: id, field: EditorField.shapeText));
      },
      onPlace: placed.add,
      onAddText: addedText.add,
      onDrop: drops.add,
      isFocusedEditorAt: (_) => focusedEditor,
      onStroke: strokes.add,
      onArrow: arrows.add,
      resolveArrow: (arrow) => arrow.geometry,
      onShape: shapes.add,
      onFrame: frames.add,
      snapArrow: (position) {
        snapSamples.add(position);
        return snapArrow(position);
      },
      removeElements: (ids) {
        final batch = ids.toList();
        removalBatches.add(batch);
        session.remove(batch);
      },
    );
  });
  tearDown(() {
    if (!inputDisposed) input.dispose();
    session.dispose();
  });

  testWidgets('arrow snapping receives only accepted samples in canvas coordinates', (tester) async {
    viewport.zoom = 2;
    input.chooseTool(CanvasTool.arrow);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(50, 60), buttons: kSecondaryButton))
      ..pointerUp(pointer.up())
      ..pointerDown(pointer.down(const Offset(50, 60), buttons: kPrimaryButton))
      ..pointerMove(pointer.move(const Offset(100, 80)));
    expect((input.gesture! as ArrowGesture).preview.geometry.end, const Offset(50, 40));
    input.pointerUp(pointer.up());
    expect(snapSamples, const [Offset(25, 30), Offset(50, 40), Offset(50, 40)]);
  });

  group('drawing gestures', () {
    const start = Offset(500, 300);
    const middle = Offset(600, 400);
    const last = Offset(700, 480);
    int results() => strokes.length + arrows.length + shapes.length + frames.length;
    void expectDrawnTo(CanvasTool tool, Offset end) {
      expect(results(), 1);
      switch (tool) {
        case CanvasTool.pen:
          expect(strokes.single.points.last.position, end);
        case CanvasTool.arrow:
          expect(arrows.single.end, end);
        case CanvasTool.shape:
          expect(shapes.single.position & shapes.single.size, Rect.fromPoints(start, end));
        case _:
          expect(frames.single, Rect.fromPoints(start, end));
      }
    }

    void clearResults() {
      strokes.clear();
      arrows.clear();
      shapes.clear();
      frames.clear();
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
          expect(results(), 0);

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
        expect(results(), 0);
        input.pointerMove(pointer.move(last, buttons: kSecondaryButton));
        expect(input.gesture, isNull);
        expectDrawnTo(tool, last);
        input
          ..pointerMove(pointer.move(const Offset(900, 600), buttons: kSecondaryButton))
          ..pointerUp(pointer.up());
        expectDrawnTo(tool, last);

        clearResults();
        input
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
        expect(results(), 0);

        final other = TestPointer(2, PointerDeviceKind.stylus);
        input
          ..pointerDown(pointer.down(start, buttons: kPrimaryButton))
          ..pointerDown(other.down(middle))
          ..pointerMove(other.move(const Offset(900, 600)))
          ..pointerUp(other.up());
        expect(results(), 0);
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
        expect(seen, [gesture, null], reason: 'samples notify the gesture, not the whole canvas');
      });
    }

    testWidgets('placing happens on the press and starts no gesture', (tester) async {
      viewport.zoom = 2;
      for (final tool in [CanvasTool.text, CanvasTool.code, CanvasTool.media]) {
        input.chooseTool(tool);
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        input
          ..pointerDown(pointer.down(start, buttons: kSecondaryButton))
          ..pointerUp(pointer.up());
        expect(placed, isEmpty);
        input.pointerDown(pointer.down(start, buttons: kPrimaryButton));
        expect(placed, [start / 2]);
        expect(input.gesture, isNull);
        input.pointerUp(pointer.up());
        expect(placed, hasLength(1));
        placed.clear();
      }
    });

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
          clearResults();
          input
            ..pointerDown(pointer.down(start))
            ..pointerUp(pointer.up());
          expectDrawnTo(tool, start);
          clearResults();
        } else {
          expect(results(), 0);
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
        session.setDrawingDefaults(initial.copyWith(color: const Color(0xfff44336), width: 8, streamline: 1));
        input
          ..pointerMove(pointer.move(last))
          ..pointerMove(pointer.move(middle));
        if (canceled) {
          input.pointerCancel(pointer.cancel());
          expect(strokes, isEmpty);
        } else {
          input.pointerUp(pointer.up());
          expect(strokes.single.color, initial.color);
          expect(strokes.single.width, initial.width);
          expect(strokes.single.streamline, initial.streamline);
        }
        input
          ..pointerDown(pointer.down(start))
          ..pointerUp(pointer.up());
        expect(strokes, hasLength(canceled ? 1 : 2));
        expect(strokes.last.color, const Color(0xfff44336));
        expect(strokes.last.width, 8);
        expect(strokes.last.streamline, 1);
      });
    }

    test('RMB presses pin controls and LMB release commits while RMB remains held', () {
      const snap = (attachment: ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.left), position: Offset(30, 0));
      const releaseSnap = (
        attachment: ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left),
        position: Offset(90, 0),
      );
      snapArrow = (position) => switch (position.dx) {
        0 => null,
        > 100 => releaseSnap,
        _ => snap,
      };
      input.chooseTool(CanvasTool.arrow);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      input.pointerDown(pointer.down(Offset.zero));
      ArrowPreview preview() => (input.gesture! as ArrowGesture).preview;
      void move(Offset position, int buttons) => input.pointerMove(pointer.move(position, buttons: buttons));

      move(const Offset(40, 60), kPrimaryButton);
      move(const Offset(40, 60), kPrimaryButton | kSecondaryButton);
      final snapshot = preview().geometry;
      expect(snapshot.end, snap.position);
      expect(snapshot.controls, const [Offset(40, 60)]);
      expect(preview().showControls, isTrue);
      move(const Offset(70, 80), kPrimaryButton | kSecondaryButton);
      expect(preview().geometry.controls, snapshot.controls);
      move(const Offset(70, 80), kPrimaryButton);
      expect(arrows, isEmpty);
      move(const Offset(70, 80), kPrimaryButton | kSecondaryButton);
      expect(preview().geometry.controls, const [Offset(40, 60), Offset(70, 80)]);
      expect(snapshot.controls, const [Offset(40, 60)]);
      move(const Offset(120, 20), kSecondaryButton);
      expect(input.gesture, isNull);
      expect(arrows, hasLength(1));
      expect(arrows.single.end, releaseSnap.position);
      expect(arrows.single.endAttachment, releaseSnap.attachment);
      expect(arrows.single.controls, const [Offset(40, 60), Offset(70, 80)]);
      move(const Offset(150, 20), kSecondaryButton);
      input.pointerUp(pointer.up());
      expect(arrows, hasLength(1));
      expect(arrows.single.end, releaseSnap.position);

      // The next arrow starts without the bends of the last one.
      input
        ..pointerDown(pointer.down(Offset.zero, buttons: kPrimaryButton))
        ..pointerMove(pointer.move(const Offset(0, 100)));
      expect(preview().showControls, isFalse);
      input.pointerUp(pointer.up());
      expect(arrows.last.controls, [arrowControlPoint(start: Offset.zero, end: const Offset(0, 100))]);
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
          ..modifierPressed.value = true
          ..target('a').pointerDown(pointer.down(const Offset(30, 30)))
          ..pointerUp(pointer.up())
          ..modifierPressed.value = false;
        expect(input.gesture, isA<WidgetGesture>(), reason: 'its recognizer may still report');
        session.chooseTool(tool);
        final next = TestPointer(2, PointerDeviceKind.mouse);
        input.pointerDown(next.down(const Offset(500, 300)));
        expect(input.gesture, type);
        input.pointerUp(next.up());
        expect(input.gesture, isNull);
      }
      expect(strokes, hasLength(1));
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
      expect(shapes, isEmpty);
      input
        ..pointerDown(pointer.down(const Offset(700, 300)))
        ..pointerMove(pointer.move(const Offset(800, 400)))
        ..pointerUp(pointer.up());
      expect(shapes.single.position, const Offset(700, 300));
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
      color: const Color(0xff000000),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
      startAttachment: const ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.right),
      endAttachment: const ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left),
    );
    session.insert([arrow]);
    viewport.hits = (position) => [if (position.dx < 100) 'a' else 'b'];
    input.chooseTool(CanvasTool.eraser);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(50, 50)))
      ..pointerMove(pointer.move(const Offset(250, 50)))
      ..pointerUp(pointer.up());
    expect(removalBatches, [
      ['a'],
      ['b'],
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
    expect(session.activeId, 'a');
    expect(session.editing, isNull);

    _rawTargetClick(input, pointer, 'b', const Offset(35, 35), 200);
    expect(session.editing, isNull);

    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 300);
    _rawTargetClick(input, pointer, 'a', const Offset(30, 30), 400);
    expect(session.editing, (id: 'a', field: EditorField.shapeText));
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
      ..remove(['a'])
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
      focusedEditor = rejection == 'focused';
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
      expect(addedText, rejection == null ? [position] : isEmpty);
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
    expect(addedText, [const Offset(260, 155)]);
  });

  for (final surface in ['empty', 'shape', 'text', 'code', 'media', 'arrow', 'pen']) {
    testWidgets('mouse quick text over $surface follows target routing', (tester) async {
      final elements = <CanvasElementData>[
        if (surface == 'shape') session.document.elements.first,
        if (surface == 'text')
          TextElementData(
            id: 'existing',
            position: Offset.zero,
            width: 300,
            height: 240,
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
            color: const Color(0xff000000),
            strokeStyle: ArrowStrokeStyle.solid,
            strokeWidth: 3,
          ),
        if (surface == 'pen') ...[
          PenElementData(
            id: 'stroke',
            position: Offset.zero,
            size: const Size(120, 100),
            hitSlop: 8,
            color: const Color(0xff000000),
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
            strokeColor: const Color(0xff000000),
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
        expect(editor.activeId, value.id);
        expect(editor.editing, (id: value.id, field: EditorField.markdown));
        final view = tester
            .widgetList<TextElementView>(find.byType(TextElementView))
            .firstWhere((view) => view.data.id == value.id);
        expect(view.resources.focusNode.hasFocus, isTrue);
        await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'Quick text');
        editor
          ..editField(null)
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
          expect(editor.activeId, isNull);
          expect(editor.selectedIds, isEmpty);
          expect(editor.document.elements.map((element) => element.id), ['behind', 'stroke']);
        } else {
          final id = surface == 'shape' ? 'a' : 'existing';
          expect(editor.activeId, id);
        }
        if (surface == 'text') {
          expect(editor.editing, (id: 'existing', field: EditorField.markdown));
          expect((editor.element('existing')! as TextElementData).markdown, 'Existing text');
        }
        if (surface == 'shape') {
          expect(editor.editing, (id: 'a', field: EditorField.shapeText));
          final shape = tester.widget<ShapeElementView>(find.byType(ShapeElementView));
          expect(shape.resources.focusNode.hasFocus, isTrue);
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
      final emptyPosition = (const Offset(105, 50) - canvas.offset) * canvas.scale;
      expect((objectPosition - emptyPosition).distance, lessThanOrEqualTo(kDoubleTapSlop));
      await _doubleClick(
        tester,
        objectFirst ? objectPosition : emptyPosition,
        PointerDeviceKind.mouse,
        secondPosition: objectFirst ? emptyPosition : objectPosition,
      );
      expect(editor.document.elements, hasLength(1));
      expect(editor.document.elements.single, isA<ShapeElementData>());
      expect(editor.activeId, objectFirst ? isNull : 'a');
      expect(editor.editing, isNull);
    });
  }

  testWidgets('focused editors keep double-click selection', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    await _doubleClick(tester, const Offset(120, 200), PointerDeviceKind.mouse);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'hello world');
    final editor = canvasSession(tester);
    final field = find.byKey(const ValueKey('text-markdown-editor'));
    await _doubleClick(tester, tester.getTopLeft(field) + const Offset(45, 36), PointerDeviceKind.mouse, start: 1000);
    expect(editor.document.elements, hasLength(1));
    final view = tester.widget<TextElementView>(find.byType(TextElementView));
    expect(view.resources.focusNode.hasFocus, isTrue);
    expect(view.resources.controller.selection.isCollapsed, isFalse);
  });

  for (final field in ['code', 'title', 'media']) {
    testWidgets('focused $field field keeps double-click gestures', (tester) async {
      await pumpCanvas(tester, TestLibraryStore());
      final editor = canvasSession(tester)..chooseTool(field == 'media' ? CanvasTool.media : CanvasTool.code);
      await clickAt(tester, const Offset(120, 200));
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
          width: 240,
          height: 220,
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
      final editor = canvasSession(tester)..setActive('existing');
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

  testWidgets('clicking the resize handle keeps an automatic text height, dragging sets it in one step', (
    tester,
  ) async {
    final element = TextElementData(
      id: 'text',
      position: const Offset(120, 200),
      width: 240,
      height: null,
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
      ..setActive('text');
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('text-block-resize-handle'));
    await clickAt(tester, tester.getCenter(handle));
    expect(editor.document.elements, [element]);
    editor.undo();
    expect(editor.document.background, CanvasBackgroundKind.plain, reason: 'the click adds no undo step');
    editor
      ..redo()
      ..setActive('text');
    await tester.pumpAndSettle();

    final height = tester.getSize(find.byType(TextElementView)).height;
    await tester.drag(handle, const Offset(80, 60), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final resized = editor.element('text')! as TextElementData;
    expect((resized.width, resized.height), (320, height + 60));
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
    test('click promotions finish after callbacks with raw release first $releaseFirst', () {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      var externalActivations = 0;
      for (final id in ['a', 'b']) {
        final target = input.target(id)..pointerDown(pointer.down(const Offset(30, 30)));
        if (releaseFirst) input.pointerUp(pointer.up());
        target.activate(afterActivate: () => externalActivations++, fromPointer: true);
        if (!releaseFirst) input.pointerUp(pointer.up());
      }
      expect(externalActivations, 2);
      expect(session.document.elements.map((value) => value.id), ['a', 'b']);
      session.undo();
      expect(session.document.elements.map((value) => value.id), ['b', 'a']);
      session.undo();
      expect(session.document.elements.map((value) => value.id), ['a', 'b']);
      session.redo();
      expect(session.document.elements.map((value) => value.id), ['b', 'a']);
      session.redo();
      expect(session.document.elements.map((value) => value.id), ['a', 'b']);
    });

    test('typing in one element after another stays in separate steps with raw release first $releaseFirst', () {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      String text(String id) => (session.element(id)! as ShapeElementData).text;
      session
        ..setAutoArrange(['a', 'b'], value: false)
        ..finishOperation();
      for (final (id, typed) in [('a', 'first'), ('b', 'second'), ('a', 'third')]) {
        final target = input.target(id)..pointerDown(pointer.down(const Offset(30, 30)));
        if (releaseFirst) input.pointerUp(pointer.up());
        target.activate(edit: true);
        if (!releaseFirst) input.pointerUp(pointer.up());
        session
          ..setShapeText(id, typed.substring(0, 2))
          ..setShapeText(id, typed);
      }
      session.undo();
      expect((text('a'), text('b')), ('first', 'second'));
      session.undo();
      expect((text('a'), text('b')), ('first', ''));
      session.undo();
      expect((text('a'), text('b')), ('', ''));
    });
  }

  test('pointer-origin activation needs its own accepted object sequence', () {
    var externalActivations = 0;
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final stylus = TestPointer(2, PointerDeviceKind.stylus);
    final accepted = input.target('a')..pointerDown(mouse.down(const Offset(30, 30)));
    final rejected = input.target('b')..pointerDown(stylus.down(const Offset(230, 30)));
    input.pointerUp(stylus.up());

    rejected.activate(
      afterActivate: () => externalActivations++,
      fromPointer: true,
    );
    expect(session.activeId, isNull);
    expect(externalActivations, 0);

    input.pointerUp(mouse.up());
    accepted.activate(
      afterActivate: () => externalActivations++,
      fromPointer: true,
    );
    expect(session.activeId, 'a', reason: 'raw pointer release preserves a completed tap sequence');
    expect(externalActivations, 1);

    input.target('b').activate(afterActivate: () => externalActivations++);
    expect(session.activeId, 'b', reason: 'keyboard activation remains sequence-free');
    expect(externalActivations, 2);

    session.setActive(null);
    final transformPointer = TestPointer(3, PointerDeviceKind.mouse);
    final transforming = input.target('b')
      ..pointerDown(transformPointer.down(const Offset(230, 30)))
      ..transform(() => session.move(['b'], const Offset(10, 0)))
      ..activate(afterActivate: () => externalActivations++, fromPointer: true);
    expect(session.activeId, isNull);
    expect(externalActivations, 2);
    input.pointerUp(transformPointer.up());
    transforming.finish();
  });

  test('combined activation rejects modified, blocked, and non-Select input', () {
    var externalActivations = 0;
    final modified = input.target('a');
    final modifiedPointer = TestPointer(1, PointerDeviceKind.mouse);
    input.modifierPressed.value = true;
    modified.pointerDown(modifiedPointer.down(const Offset(30, 30)));
    input.modifierPressed.value = false;
    input.pointerUp(modifiedPointer.up());
    modified.activate(afterActivate: () => externalActivations++, fromPointer: true);
    expect(session.activeId, isNull);
    expect(externalActivations, 0);

    enabled = false;
    input.target('a').activate(afterActivate: () => externalActivations++);
    expect(session.activeId, isNull);
    expect(externalActivations, 0);
    enabled = true;

    final nonSelect = (input..chooseTool(CanvasTool.pen)).target('a');
    final activateNonSelect = nonSelect.activate;
    activateNonSelect(afterActivate: () => externalActivations++);
    expect(session.activeId, isNull);
    expect(externalActivations, 0);
    activateNonSelect();
    expect(session.activeId, 'a', reason: 'plain activation keeps its existing behavior');
  });

  test('combined activation rejects canceled, removed, and restored targets', () {
    var externalActivations = 0;
    final canceled = input.target('a');
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    canceled.pointerDown(pointer.down(const Offset(30, 30)));
    input.pointerCancel(pointer.cancel());
    canceled.activate(afterActivate: () => externalActivations++);
    expect(externalActivations, 0);

    final removed = input.target('a');
    final element = session.element('a')!;
    session
      ..remove(['a'])
      ..insert([element]);
    removed.activate(afterActivate: () => externalActivations++);
    expect(externalActivations, 0);

    final restored = input.target('b');
    session
      ..setBackground(CanvasBackgroundKind.dotGrid)
      ..finishOperation()
      ..undo();
    restored.activate(afterActivate: () => externalActivations++);
    expect(externalActivations, 0);
  });

  test('combined activation rejects targets from a replaced input lifetime', () {
    var externalActivations = 0;
    final target = input.target('a');
    input.dispose();
    inputDisposed = true;
    target.activate(afterActivate: () => externalActivations++);
    expect(externalActivations, 0);
  });

  group('an open field', () {
    const open = (id: 'a', field: EditorField.shapeText);
    late CanvasInputTarget target;

    setUp(() {
      session
        ..setActive('a')
        ..editField(open);
      target = input.target('a');
    });

    for (final (name, down) in [
      ('a finger', TestPointer(2).down(Offset.zero)),
      ('a right press', TestPointer(2, PointerDeviceKind.mouse).down(Offset.zero, buttons: kSecondaryButton)),
      ('a middle press', TestPointer(2, PointerDeviceKind.mouse).down(Offset.zero, buttons: kMiddleMouseButton)),
    ]) {
      testWidgets('ignores $name', (tester) async {
        target.pointerDown(down, control: true);
        input.target('b').pointerDown(down);
        expect(session.editing, open);
      });
    }

    test('ignores presses while the canvas is blocked', () {
      enabled = false;
      target.pointerDown(TestPointer(2, PointerDeviceKind.mouse).down(Offset.zero), control: true);
      expect(session.editing, open);
    });

    test('ignores a second pointer while the first is held inside it', () {
      target
        ..pointerDown(TestPointer(1, PointerDeviceKind.mouse).down(Offset.zero), field: EditorField.shapeText)
        ..pointerDown(TestPointer(2, PointerDeviceKind.stylus).down(Offset.zero), control: true);
      expect(session.editing, open);
    });

    test('stays open for a press the field reports before its element does', () {
      final down = TestPointer(1, PointerDeviceKind.mouse).down(Offset.zero);
      target
        ..pointerDown(down, field: EditorField.shapeText)
        ..pointerDown(down);
      input.pointerDown(down);
      expect(session.editing, open);
    });

    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.stylus]) {
      test('closes for a ${kind.name} press on a handle, its element, another one or empty canvas', () {
        final pointer = TestPointer(1, kind);
        for (final (press, active) in <(void Function(PointerDownEvent), String?)>[
          ((down) => target.pointerDown(down, control: true), 'a'),
          (target.pointerDown, 'a'),
          (input.target('b').pointerDown, null),
          (input.pointerDown, null),
        ]) {
          session
            ..setActive('a')
            ..editField(open);
          press(pointer.down(Offset.zero));
          expect(session.editing, isNull);
          expect(session.activeId, active);
          input.pointerUp(pointer.up());
        }
      });
    }
  });

  test('modified presses cannot transform after modifier release', () {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input.modifierPressed.value = true;
    final target = input.target('a')..pointerDown(pointer.down(Offset.zero), control: true);
    input.modifierPressed.value = false;
    target.transform(() => fail('modified transform'));
    input.pointerUp(pointer.up());
    target.finish();
  });

  test('interrupted or replaced presses cannot drop into a later gesture', () {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    for (final interrupt in [true, false]) {
      final old = input.target('a')
        ..pointerDown(pointer.down(Offset.zero))
        ..move(const Offset(10, 0));
      expect(input.moving, {'a'});
      if (interrupt) {
        input.finishOperation();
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
      expect(drops.single, {'b'});
      drops.clear();
    }
    expect((session.element('a')! as ShapeElementData).position, const Offset(20, 0));
  });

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
    expect((input.gesture! as PenGesture).stroke.points.last.position, const Offset(40, 30));
    input
      ..pointerUp(touch.up())
      ..pointerUp(stylus.up());
    expect(input.gesture, isNull);
    expect(strokes, hasLength(1));
  });

  testWidgets('finger gestures leave canvas edits to Grid navigation', (tester) async {
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        PenElementData(
          id: 'pen',
          position: const Offset(100, 250),
          size: const Size(100, 100),
          hitSlop: 6,
          color: const Color(0xff000000),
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

    editor.setActive('code');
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

  for (final cancel in [false, true]) {
    test('a toggling marquee ${cancel ? 'canceled' : 'finished'} after a deletion skips the deleted element', () {
      session.setSelection(['a', 'b']);
      input.modifierPressed.value = true;
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      input
        ..pointerDown(pointer.down(const Offset(400, 400)))
        ..pointerMove(pointer.move(const Offset(450, 450)));
      // The marquee covers only b.
      expect(session.selectedIds, {'a'});
      session.remove(['a']);
      if (cancel) {
        input.pointerCancel(pointer.cancel());
      } else {
        input
          ..pointerMove(pointer.move(const Offset(460, 460)))
          ..pointerUp(pointer.up());
      }
      expect(session.selectedIds, cancel ? {'b'} : isEmpty);
      expect(input.gesture, isNull);
    });
  }

  test('canceling mouse marquee restores the previous selection', () {
    input.chooseTool(CanvasTool.select);
    session.setSelection(['a']);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    input
      ..pointerDown(pointer.down(const Offset(500, 300)))
      ..pointerMove(pointer.move(const Offset(600, 400)));
    expect(session.selectedIds, {'b'});
    input.pointerCancel(pointer.cancel());
    expect(session.selectedIds, {'a'});
    expect(input.gesture, isNull);
  });

  test('a removed and reinserted ID does not revive its old input binding', () {
    final value = session.element('a')!;
    final oldTarget = input.target('a');
    session
      ..remove(['a'])
      ..insert([value]);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    oldTarget
      ..pointerDown(pointer.down(const Offset(30, 30)))
      ..activate()
      ..move(const Offset(100, 0));
    expect(session.activeId, isNull);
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
      color: Color(0xff201C1A),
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
              width: 240,
              height: 300,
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
  target.pointerDown(down, onDoubleClick: () => target.activate(edit: true));
  input
    ..pointerDown(down)
    ..pointerUp(pointer.up(timeStamp: Duration(milliseconds: time + 20)));
  target.activate();
}

class _Viewport implements CanvasInputViewport {
  final deltas = <Offset>[];
  Iterable<String> Function(Offset) hits = (_) => const [];
  int ends = 0;
  double zoom = 1;
  @override
  double get scale => zoom;
  @override
  Offset screenToCanvas(Offset position) => position / zoom;
  @override
  Offset globalToScreen(Offset position) => position;
  @override
  Iterable<String> overlapping(Rect rect) => ['b'];
  @override
  Iterable<String> hitTest(Offset position) => hits(position);
  @override
  void startPan(Offset position) {}
  @override
  void stopAnimation() {}
  @override
  void updatePan(Offset position, Offset delta) => deltas.add(delta);
  @override
  void endPan(Velocity velocity) => ends++;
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
