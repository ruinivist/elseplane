import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_cloning.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/validation.dart';

import '../frame_fixture.dart';
import '../test_helpers.dart';

const LogicalKeyboardKey _alt = LogicalKeyboardKey.altLeft;
const _origin = Offset(160, 200);
const _press = Offset(210, 230);
const _frame = FrameElementData(
  id: 'frame',
  position: Offset(100, 150),
  size: Size(240, 200),
  color: defaultCanvasColor,
);
final _shape = ShapeElementData(
  id: 'shape',
  position: _origin,
  size: const Size(100, 60),
  kind: ShapeKind.rectangle,
  strokeColor: defaultCanvasColor,
  fillColor: defaultCanvasColor,
  strokeWidth: 2,
);

Future<EditorSession> _mount(WidgetTester tester, List<CanvasElementData> elements) async {
  await pumpCanvas(
    tester,
    TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements)),
  );
  await tester.pumpAndSettle();
  return canvasSession(tester);
}

Future<TestGesture> _start(WidgetTester tester, Offset at) async {
  await tester.sendKeyDownEvent(_alt);
  final drag = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
  await tester.pump();
  return drag;
}

void main() {
  test('cloning expands a frame once in stack order and remaps internal references', () {
    final captured = captureElements(testSession(framedDocument), ['arrow', 'frame'], (arrow) => arrow.geometry);
    expect(captured, framedDocument.elements);
    final copies = cloneElements(captured);
    expect(copies.ids.values.toSet(), hasLength(4));
    expect(copies.ids.values.every((id) => UuidValidation.isValidUUID(fromString: id)), isTrue);
    expect(copies.elements.map((e) => e.id), copies.ids.values);
    expect(copies.elements.any((e) => e.locked), isFalse);
    expect(copies.elements.whereType<FrameMemberData>().every((m) => m.frameId == copies.ids['frame']), isTrue);
    final arrow = copies.elements.whereType<ArrowElementData>().single;
    expect(arrow.startAttachment!.targetId, copies.ids['title']);
    expect(arrow.endAttachment!.targetId, copies.ids['link']);
    expect(cloneElements(captured).ids.values.toSet().intersection(copies.ids.values.toSet()), isEmpty);
  });

  test('lone members lose owners and external arrow ends freeze at displayed positions', () {
    const path = 'attachments/3c08e81a-4102-4c73-93b7-4115de922452.png';
    final title = framedDocument.elements.whereType<TextElementData>().single.copyWith(
      markdown: '![image]($path)',
      autoArrange: false,
      rotation: 0.5,
      style: const TextNodeStyle(fontFamily: 'Inter', background: BlockBackgroundKind.glass),
    );
    final link = framedDocument.elements.whereType<MediaElementData>().single.copyWith(url: path);
    final arrow = framedDocument.elements.whereType<ArrowElementData>().single;
    final document = framedDocument.copyWith(elements: [framedDocument.elements.first, title, link, arrow]);
    final session = testSession(document);
    final geometry = arrow.geometry.shift(const Offset(45, 17));
    final copies = cloneElements(captureElements(session, ['arrow', 'title'], (_) => geometry));
    expect(copies.elements.first, title.copyWith(id: copies.ids['title'], clearFrameId: true));
    final copy = copies.elements.last as ArrowElementData;
    expect(copy.frameId, isNull);
    expect(copy.start, geometry.start);
    expect(copy.end, geometry.end);
    expect(copy.startAttachment!.targetId, copies.ids['title']);
    expect(copy.endAttachment, isNull);
    final media =
        cloneElements(captureElements(session, ['link'], (_) => geometry)).elements.single as MediaElementData;
    expect(media.url, same(link.url));
    expect(media.frameId, isNull);
    expect(media.locked, isFalse);
  });

  for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
    testWidgets('Duplicate cascades the selection on $platform', (tester) async {
      await pumpCanvas(
        tester,
        TestLibraryStore(framedDocument),
        platform: platform,
        readClipboard: () async => fail('unexpected clipboard read'),
        writeClipboardText: (_) async => fail('unexpected clipboard write'),
      );
      await tester.pumpAndSettle();
      final session = canvasSession(tester);
      final command = platform == TargetPlatform.macOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(command);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      expect(session.document, framedDocument);
      session.setSelection(['frame']);
      for (var i = 1; i <= 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
        await tester.pump();
        final frame = session.document.elements.firstWhere((e) => session.isSelected(e.id)) as FrameElementData;
        final copies = session.document.elements.where(
          (e) => e.id == frame.id || e is FrameMemberData && e.frameId == frame.id,
        );
        expect(session.selectedIds, {frame.id});
        expect(copies, hasLength(4));
        expect(copies.any((e) => e.locked), isFalse);
        expect(frame.position, const Offset(16, 16) * i.toDouble());
        expect(copies.whereType<FrameMemberData>().every((m) => m.frameId == frame.id), isTrue);
        expect(session.controlsId, frame.id);
        expect(session.editing, isNull);
        expect(session.document.outline, framedDocument.outline);
        expect(session.document.elements, hasLength(4 * (i + 1)));
      }
      await tester.sendKeyUpEvent(command);
      final result = session.document;
      session.undo();
      expect(session.document.elements, hasLength(8));
      session.undo();
      expect(session.document, framedDocument);
      session
        ..redo()
        ..redo();
      expect(session.document, result);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('Duplicate twice selects the second copy and never starts typing', (tester) async {
    final text = TextElementData(
      id: 'text',
      position: const Offset(400, 200),
      width: 200,
      height: 100,
      markdown: 'Text',
      style: const TextNodeStyle(fontFamily: 'Inter'),
    );
    final session = await _mount(tester, [_shape, text]);
    for (final original in [_shape, text]) {
      session.setSelection([original.id]);
      final before = session.document.elements;
      await pressCommand(tester, LogicalKeyboardKey.keyD);
      await pressCommand(tester, LogicalKeyboardKey.keyD);
      await tester.pumpAndSettle();
      expect(session.document.elements, hasLength(before.length + 2));
      expect(session.document.elements.last.type, original.type);
      expect(session.selectedIds, {session.document.elements.last.id});
    }
  });

  testWidgets('Duplicate selects the copy and reuses the original attachment', (tester) async {
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final media = MediaElementData(id: 'media', position: _origin, width: 280, url: path);
    final document = CanvasDocument(background: CanvasBackgroundKind.plain, elements: [_frame, media]);
    final store = TestAttachmentStore({path: onePixelPngBytes});
    await pumpCanvas(tester, TestLibraryStore(document), attachmentStore: store);
    final session = canvasSession(tester)..setSelection(['media']);
    await pressCommand(tester, LogicalKeyboardKey.keyD);
    await tester.pumpAndSettle();
    final id = session.selectedIds.single;
    expect(session.document.elements, [
      _frame,
      media,
      media.copyWith(id: id, position: _origin + const Offset(24, 24), frameId: 'frame'),
    ]);
    expect(store.files.keys, [path]);
    expect(store.files[path], same(onePixelPngBytes));
  });

  for (final (name, start, frameId, autoFrame, expectedFrameId) in [
    ('into a frame', const Offset(30, 200), null, true, 'frame'),
    ('out of a frame', const Offset(270, 200), 'frame', true, null),
    ('with autoFrame off', const Offset(30, 200), null, false, null),
  ]) {
    testWidgets('Duplicate moves a copy $name in one undo step', (tester) async {
      final original = _shape.copyWith(position: start, frameId: frameId, autoFrame: autoFrame);
      final session = await _mount(tester, [_frame, original]);
      session.setSelection([original.id]);
      await pressCommand(tester, LogicalKeyboardKey.keyD);
      await tester.pumpAndSettle();
      final id = session.selectedIds.single;
      expect(
        session.element(id),
        original.copyWith(
          id: id,
          position: start + const Offset(24, 24),
          frameId: expectedFrameId,
          clearFrameId: expectedFrameId == null,
        ),
      );
      session.undo();
      expect(session.document.elements, [_frame, original]);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('Duplicate leaves focused fields and the object menu in control', (tester) async {
    final session = await _mount(tester, [_shape]);
    session.editField((id: 'shape', field: EditorField.shapeText));
    await tester.pumpAndSettle();
    for (final menu in [false, true]) {
      if (menu) {
        await tester.tapAt(_press, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(find.text('Copy'), findsOneWidget);
        expect(find.text('Duplicate'), findsNothing);
      }
      await pressCommand(tester, LogicalKeyboardKey.keyD);
      expect(session.document.elements, [_shape]);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  for (final value in <CanvasElementData>[
    _shape,
    TextElementData(
      id: 'text',
      position: _origin,
      width: 250,
      height: 100,
      markdown: 'Text',
      style: const TextNodeStyle(fontFamily: 'Inter'),
    ),
    CodeElementData(
      id: 'code',
      position: _origin,
      size: const Size(320, 250),
      language: CodeLanguage.dart,
      source: 'var a = 1;',
      title: '',
      showLineNumbers: true,
    ),
    MediaElementData(id: 'media', position: _origin, width: 300, url: 'https://example.com'),
    positionStroke(
      (
        points: const [PenPointData(Offset(170, 230), pressure: 0.5), PenPointData(Offset(280, 230), pressure: 0.5)],
        color: defaultCanvasColor,
        width: 4,
        streamline: 0.5,
      ),
      id: 'pen',
      canvasOffset: Offset.zero,
      canvasScale: 1,
    ),
    ArrowElementData(
      id: 'arrow',
      start: _press,
      end: const Offset(420, 230),
      controls: const [Offset(310, 250)],
      color: defaultCanvasColor,
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
    ),
  ]) {
    testWidgets('Alt-drag duplicates ${value.type} once and keeps moving after Alt release', (tester) async {
      final session = await _mount(tester, [value]);
      final drag = await _start(tester, _press);
      const delta = Offset(42, 21);
      await drag.moveBy(delta);
      await tester.pump();
      final id = session.document.elements.last.id;
      expect(session.element(id), moveElement(value.copyWith(id: id), delta));
      await tester.sendKeyUpEvent(_alt);
      await drag.moveBy(delta);
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(session.document.elements, [value, moveElement(value.copyWith(id: id), delta * 2)]);
      expect(session.selectedIds, {id});
      expect(session.editing, isNull);
      session.undo();
      expect(session.document.elements, [value]);
      await tester.pumpAndSettle();
    });

    testWidgets('Alt-jitter that stays near the press does not copy ${value.type}', (tester) async {
      final session = await _mount(tester, [value]);
      final drag = await _start(tester, _press);
      for (final step in const [Offset(1, 0), Offset(-2, 0), Offset(1, 0)]) {
        await drag.moveBy(step);
      }
      await drag.up();
      await tester.sendKeyUpEvent(_alt);
      await tester.pumpAndSettle();
      expect(session.document.elements, [value]);
    });
  }

  testWidgets('Alt-click, sub-slop movement and Alt double-click do not create objects', (tester) async {
    final session = await _mount(tester, [_shape]);
    final click = await _start(tester, _press);
    await click.moveBy(const Offset(0.5, 0));
    await click.up();
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(400, 400), kind: PointerDeviceKind.mouse);
    }
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    expect(session.document.elements, [_shape]);
    expect(session.editing, isNull);
  });

  testWidgets('Alt-dragging a frame copies even pinned contents and moves each copy once', (tester) async {
    final member = _shape.copyWith(frameId: 'frame', locked: true);
    final session = await _mount(tester, [_frame, member])
      ..setSelection(['frame', 'shape']);
    final drag = await _start(tester, const Offset(120, 130));
    await tester.sendKeyUpEvent(_alt);
    const delta = Offset(80, 60);
    await drag.moveBy(delta);
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    final frame = session.document.elements.first as FrameElementData;
    final copy = session.document.elements.last as ShapeElementData;
    expect(frame, _frame.copyWith(id: frame.id, position: _frame.position + delta));
    expect(copy, member.copyWith(id: copy.id, frameId: frame.id, position: _origin + delta, locked: false));
    expect(session.selectedIds, {frame.id});
    expect(session.controlsId, frame.id);
    session.undo();
    expect(session.document.elements, [_frame, member]);
    await tester.pumpAndSettle();
  });

  testWidgets('Alt-drag of a lone member adopts only at drop and undoes the whole drag', (tester) async {
    final member = _shape.copyWith(frameId: 'frame');
    final other = _frame.copyWith(id: 'other', position: const Offset(400, 150));
    final session = await _mount(tester, [_frame, other, member])
      ..setSelection(['other']);
    final drag = await _start(tester, _press);
    await drag.moveBy(const Offset(300, 0));
    await tester.pump();
    final id = session.document.elements.last.id;
    expect((session.element(id)! as ShapeElementData).frameId, isNull);
    await drag.up();
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    expect(session.element(id), member.copyWith(id: id, position: const Offset(460, 200), frameId: 'other'));
    expect(session.element('shape'), member);
    final result = session.document;
    session.undo();
    expect(session.document.elements, [_frame, other, member]);
    session.redo();
    expect(session.document, result);
    await tester.pumpAndSettle();
  });

  testWidgets('Alt-drag keeps the Move handle alive through release and selects the copy', (tester) async {
    final session = await _mount(tester, [_shape])
      ..setSelection(['shape']);
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('shape-block-handle'));
    final drag = await _start(tester, tester.getCenter(handle));
    await drag.moveBy(const Offset(0.5, 0));
    await tester.pump();
    expect(session.document.elements, [_shape]);
    await drag.moveBy(const Offset(59.5, 0));
    await tester.pumpAndSettle();
    await drag.moveBy(const Offset(30, 0));
    await drag.up();
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    final id = session.selectedIds.single;
    expect(session.element(id), _shape.copyWith(id: id, position: const Offset(250, 200)));
    session.undo();
    expect(session.document.elements, [_shape]);
    await tester.pumpAndSettle();
  });

  testWidgets('a locked owner blocks duplication by drag and late Alt does not change a move', (tester) async {
    final member = _shape.copyWith(frameId: 'frame');
    final session = await _mount(tester, [_frame.copyWith(locked: true), member]);
    const delta = Offset(30, 0);
    final blocked = await _start(tester, _press);
    await blocked.moveBy(delta);
    await blocked.up();
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    expect(session.document.elements, [_frame.copyWith(locked: true), member]);
    session.toggleLock({'frame'});
    await tester.pumpAndSettle();
    final move = await tester.startGesture(_press, kind: PointerDeviceKind.mouse);
    await tester.sendKeyDownEvent(_alt);
    await move.moveBy(delta);
    await move.up();
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    expect(session.document.elements, [_frame, member.copyWith(position: _origin + delta)]);
  });

  testWidgets('canceling an Alt-drag skips adoption and ends the operation', (tester) async {
    final shape = _shape.copyWith(position: const Offset(400, 200));
    final session = await _mount(tester, [_frame, shape]);
    final drag = await _start(tester, const Offset(450, 230));
    await drag.moveBy(const Offset(-240, 0));
    await tester.pump();
    await drag.cancel();
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    final id = session.document.elements.last.id;
    expect(session.element(id), _shape.copyWith(id: id));
    session.undo();
    expect(session.document.elements, [_frame, shape]);
    await tester.pumpAndSettle();
  });

  testWidgets('Alt-drag skips locked targets and preserves movable group order', (tester) async {
    final pinned = _shape.copyWith(id: 'pinned', locked: true, position: const Offset(320, 200));
    final manual = _shape.copyWith(id: 'manual', autoArrange: false, position: const Offset(480, 200));
    final originals = [_shape, pinned, manual];
    final session = await _mount(tester, originals);
    for (final point in [const Offset(350, 230), _press]) {
      session.setSelection(['manual', 'pinned', 'shape']);
      final drag = await _start(tester, point);
      await drag.moveBy(const Offset(0, 80));
      await drag.up();
      await tester.sendKeyUpEvent(_alt);
      await tester.pumpAndSettle();
      if (point != _press) expect(session.document.elements, originals);
    }
    final copies = session.document.elements.skip(3).cast<ShapeElementData>();
    expect(copies.map((v) => v.position), [const Offset(160, 280), const Offset(480, 280)]);
    expect(session.selectedIds, copies.map((v) => v.id).toSet());
    session.undo();
    expect(session.document.elements, originals);
    await tester.pumpAndSettle();
  });

  testWidgets('Alt-dragging a selected empty media strip ignores jitter and adopts on drop', (tester) async {
    const frame = FrameElementData(
      id: 'frame',
      position: Offset(0, 120),
      size: Size(560, 200),
      color: defaultCanvasColor,
    );
    final media = MediaElementData(id: 'media', position: const Offset(400, 200), width: 480, url: '');
    final session = await _mount(tester, [frame, media]);
    session.setSelection(['media']);
    await tester.pumpAndSettle();
    final strip = tester.getCenter(find.byKey(const ValueKey('media-panel-drag-strip')));
    final jitter = await _start(tester, strip);
    await jitter.moveBy(const Offset(2, 0));
    await jitter.up();
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    expect(session.document.elements, [frame, media]);

    final drag = await _start(tester, strip);
    await drag.moveBy(const Offset(-360, 0));
    await tester.pump();
    await drag.up();
    await tester.sendKeyUpEvent(_alt);
    await tester.pumpAndSettle();
    final id = session.selectedIds.single;
    expect(session.element(id), media.copyWith(id: id, position: const Offset(40, 200), frameId: 'frame'));
    session.undo();
    expect(session.document.elements, [frame, media]);
    await tester.pumpAndSettle();
  });
}
