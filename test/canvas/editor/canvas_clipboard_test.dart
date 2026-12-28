// Verifies canvas clipboard encoding, decoding, and paste behavior.
// Exercises serialized elements and external clipboard content in the editor.

import 'dart:async';
import 'dart:convert';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/code/code_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_tool_settings.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/foundation.dart' show Diagnosticable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../frame_fixture.dart';
import '../test_helpers.dart';
import 'elements/media/media_element_fixtures.dart';

// ---------- Tests ----------

void main() {
  for (final failed in [false, true]) {
    test('delayed frame Cut ${failed ? 'preserves contents on failure' : 'removes only captured elements'}', () async {
      final session = testSession(framedDocument);
      final write = Completer<void>();
      final errors = <String>[];
      String? payload;
      final clipboard = CanvasClipboard(
        session: session,
        attachments: TestAttachmentStore(),
        enabled: () => true,
        menuOpen: () => false,
        editing: () => false,
        pointerPosition: () => null,
        scale: () => 1,
        screenToCanvas: (point) => point,
        viewportSize: () => const Size(800, 600),
        boundsOf: (_) => Rect.zero,
        mediaWidth: 100,
        clearEditing: () {},
        onError: errors.add,
        writeClipboardText: (text) {
          payload = text;
          return write.future;
        },
      );
      final cut = clipboard.copy(null, targets: ['frame'], cut: true);
      expect(decodeCanvasClipboard(payload!)!.elements, framedDocument.elements);
      final lateMember = (session.element('title')! as TextElementData).copyWith(id: 'late');
      session
        ..insert([lateMember])
        ..finishOperation();
      final before = session.document;
      if (failed) {
        write.completeError(StateError('write failed'));
      } else {
        write.complete();
      }
      await cut;
      if (failed) {
        expect(errors, ['Could not cut canvas elements']);
        expect(session.document, before);
        session.undo();
        expect(session.document, framedDocument);
      } else {
        expect(errors, isEmpty);
        expect(session.document.elements, [lateMember.copyWith(clearFrameId: true, autoFrame: true)]);
        session.undo();
        expect(session.document, before);
      }
    });
  }

  test('v5 copies a frame once, remaps both arrow targets and drops external owners', () async {
    final session = testSession(framedDocument)..setSelection(['frame', 'title']);
    String? payload;
    final clipboard = CanvasClipboard(
      session: session,
      attachments: TestAttachmentStore(),
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (p) => p,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 200,
      clearEditing: () {},
      onError: fail,
      writeClipboardText: (s) async {
        payload = s;
      },
      readClipboard: () async => (text: payload, image: null),
    );
    await clipboard.copy(null);
    expect(decodeCanvasClipboard(payload!)!.elements, framedDocument.elements);
    await clipboard.paste(null);
    final copies = session.document.elements.where((v) => session.isSelected(v.id)).toList();
    expect(copies, hasLength(4));
    expect(copies.any((v) => v.locked), isFalse);
    final f = copies.whereType<FrameElementData>().single;
    expect(f.id, isNot('frame'));
    expect(copies.whereType<FrameMemberData>().every((v) => v.frameId == f.id), isTrue);
    final arrow = copies.whereType<ArrowElementData>().single;
    expect(arrow.startAttachment!.targetId, copies.whereType<TextElementData>().single.id);
    expect(arrow.endAttachment!.targetId, copies.whereType<MediaElementData>().single.id);
    expect(session.document.outline, framedDocument.outline);
    await clipboard.copy(null, targets: ['title']);
    final lone = decodeCanvasClipboard(payload!)!.elements.single as TextElementData;
    expect(lone.frameId, isNull);
    expect(lone.autoFrame, isFalse);
  });

  testWidgets('canvas highlights media drops until leave and rejects unsupported drops or blocked menus', (
    tester,
  ) async {
    await pumpCanvas(tester, TestLibraryStore(_emptyDocument));
    DropRegion region() => tester.widget<DropRegion>(find.byType(DropRegion));
    const point = Offset(300, 200);
    final hint = find.text('Drop media to add');
    final textOver = DropOverEvent(
      session: _DropSession([
        _DropItem(const {Formats.plainText, Formats.fileUri}),
      ]),
      position: DropPosition(global: point, local: point),
    );
    expect(await region().onDropOver(textOver), DropOperation.none);
    await tester.pump();
    expect(hint, findsNothing);

    final session = _DropSession([
      _DropItem(const {Formats.pdf}),
    ]);
    final over = DropOverEvent(
      session: session,
      position: DropPosition(global: point, local: point),
    );
    expect(await region().onDropOver(over), DropOperation.copy);
    await tester.pump();
    expect(hint, findsOneWidget);
    region().onDropLeave!(DropEvent(session: session));
    await tester.pump();
    expect(hint, findsNothing);
    await _openMenu(tester, point);
    expect(await region().onDropOver(over), DropOperation.none);
    await tester.pump();
    expect(hint, findsNothing);
  });

  group('canvas media drops', () {
    const point = Offset(300, 200);
    final image = (name: null, bytes: onePixelPngBytes, extension: 'png');
    late EditorSession session;
    late CanvasClipboard clipboard;
    late TestAttachmentStore store;
    late List<String> errors;
    late double zoom;
    late bool blocked;

    setUp(() {
      session = testSession(_emptyDocument);
      store = TestAttachmentStore();
      errors = [];
      zoom = 2;
      blocked = false;
      clipboard = CanvasClipboard(
        session: session,
        attachments: store,
        enabled: () => !blocked,
        menuOpen: () => false,
        editing: () => true,
        pointerPosition: () => null,
        scale: () => zoom,
        screenToCanvas: (position) => position,
        viewportSize: () => const Size(800, 600),
        boundsOf: (_) => Rect.zero,
        mediaWidth: 200,
        clearEditing: () => session.setActive(null),
        onError: errors.add,
        canvasDirectory: 'Notes',
      );
    });

    test('mixed drops keep the filename, original PDF bytes and one undo step', () async {
      Pdfrx.cacheDirectoryPath = '.';
      final bytes = samplePdf();
      await clipboard.dropMedia(
        [
          () async => image,
          () async => (name: 'Research.v2.PDF', bytes: bytes, extension: 'pdf'),
          () async => (name: 'Bad.pdf', bytes: onePixelPngBytes, extension: 'pdf'),
        ],
        point,
        attached: () => true,
      );
      final blocks = session.document.elements.cast<MediaElementData>();
      expect(blocks, hasLength(2));
      expect(blocks.first.pdf, isNull);
      expect(blocks.last.pdf!.title, 'Research.v2');
      expect(blocks.last.position + const Offset(240, 320), point + const Offset(12, 12));
      expect(store.files['Notes/${blocks.last.url}'], bytes);
      expect(store.files, hasLength(2));
      expect(errors, hasLength(1));
      session.undo();
      expect(session.document.elements, isEmpty);
    });

    for (final count in [1, 3]) {
      test('centers and selects $count images in one undo step at the captured zoom', () async {
        final pending = clipboard.dropMedia(
          [for (var i = 0; i < count; i++) () async => image],
          point,
          attached: () => true,
        );
        zoom = 1;
        clipboard.canvasDirectory = 'Other';
        await pending;
        final placed = session.document.elements.cast<MediaElementData>();
        expect(placed, hasLength(count));
        for (final (index, element) in placed.indexed) {
          expect(element.position, const Offset(200, 100) + const Offset(12, 12) * index.toDouble());
          expect(store.files, contains('Notes/${element.url}'));
        }
        expect(session.selectedIds, unorderedEquals(placed.map((element) => element.id)));
        expect(session.activeId, isNull);
        expect(errors, isEmpty);
        session.undo();
        expect(session.document.elements, isEmpty);
        expect(store.files, hasLength(count));
      });
    }

    test('skips bad items, reports once and keeps valid images together', () async {
      await clipboard.dropMedia(
        [
          () async => image,
          () async => null,
          () async => throw StateError('unreadable'),
          () async => (name: null, bytes: Uint8List(attachmentMaximumBytes + 1), extension: 'png'),
          () async => (name: null, bytes: Uint8List(1), extension: 'gif'),
          () async => image,
        ],
        point,
        attached: () => true,
      );
      expect(session.document.elements.map((value) => (value as MediaElementData).position), [
        const Offset(200, 100),
        const Offset(212, 112),
      ]);
      expect(store.files, hasLength(2));
      expect(errors, hasLength(1));
      session.undo();
      expect(session.document.elements, isEmpty);
    });

    test('session end discards the entire unpublished batch', () async {
      final started = Completer<void>();
      final last = Completer<MediaFile?>();
      final pending = clipboard.dropMedia(
        [
          () async => image,
          () async => image,
          () {
            started.complete();
            return last.future;
          },
        ],
        point,
        attached: () => true,
      );
      await started.future;
      expect(store.files, hasLength(2));
      session.endLifetime();
      last.complete(image);
      await pending;
      expect(store.files, isEmpty);
      expect(session.document.elements, isEmpty);
      expect(errors, isEmpty);
    });

    test('blocked canvas rejects drops before reading', () async {
      blocked = true;
      var read = false;
      await clipboard.dropMedia(
        [
          () async {
            read = true;
            return image;
          },
        ],
        point,
        attached: () => true,
      );
      expect(read, isFalse);
      expect(session.document.elements, isEmpty);
      expect(errors, isEmpty);
    });
  });

  test('clipboard preserves per-object Auto settings', () {
    final document = _document.withElements(
      (elements) => elements[0] = elements[0].copyWith(autoArrange: false),
    );
    final restored = decodeCanvasClipboard(encodeCanvasClipboard(document.elements, sourceDirectory: ''))!;
    expect(
      restored.elements.map((element) => element.autoArrange),
      document.elements.map((element) => element.autoArrange),
    );
  });

  for (final cut in [false, true]) {
    test('${cut ? 'cut' : 'copy'} and paste do not transfer outline membership', () async {
      final document = CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          for (final (id, markdown) in [('a', 'Parent'), ('b', 'Child')])
            TextElementData(
              id: id,
              position: Offset.zero,
              width: 200,
              height: 100,
              markdown: markdown,
              style: const TextNodeStyle(fontFamily: 'Inter'),
            ),
        ],
        outline: [
          CanvasOutlineNode(
            elementId: 'a',
            children: [CanvasOutlineNode(elementId: 'b')],
          ),
        ],
      );
      final session = testSession(document);
      final original = session.document;
      String? payload;
      final clipboard = CanvasClipboard(
        session: session,
        attachments: TestAttachmentStore(),
        enabled: () => true,
        menuOpen: () => false,
        editing: () => false,
        pointerPosition: () => null,
        scale: () => 1,
        screenToCanvas: (position) => position,
        viewportSize: () => const Size(800, 600),
        boundsOf: (value) => (value as TextElementData).position & Size(value.width, value.height!),
        mediaWidth: 100,
        clearEditing: () {},
        onError: fail,
        writeClipboardText: (text) async => payload = text,
        readClipboard: () async => (text: payload, image: null),
      );
      await clipboard.copy(null, targets: ['a'], cut: cut);
      expect(payload, encodeCanvasClipboard([original.elements.first], sourceDirectory: ''));
      final afterCopy = session.document;
      if (cut) {
        expect(session.element('a'), isNull);
        expect(afterCopy.outline.single, same(original.outline.single.children.single));
      } else {
        expect(afterCopy, same(original));
      }
      await clipboard.paste(null, position: const Offset(400, 300));
      final pastedId = session.selectedIds.single;
      expect(pastedId, isNot('a'));
      expect(session.element(pastedId), isA<TextElementData>());
      expect(session.isElementInOutline(pastedId), isFalse);
      expect(session.document.outline, same(afterCopy.outline));
      session.undo();
      expect(session.document, same(afterCopy));
      if (cut) {
        session.undo();
        expect(session.document, same(original));
      }
    });
  }

  for (final targetCount in [0, 1, 2]) {
    test('copy captures effective arrow points and remaps $targetCount copied targets', () async {
      final session = testSession(_menuDocument.copyWith(elements: [_boundArrow, ..._menuDocument.elements]));
      final projected = ArrowGeometry(
        start: const Offset(200, 100),
        controls: _boundArrow.controls,
        end: const Offset(300, 100),
      );
      String? payload;
      final clipboard = CanvasClipboard(
        session: session,
        attachments: TestAttachmentStore(),
        enabled: () => true,
        menuOpen: () => false,
        editing: () => false,
        pointerPosition: () => null,
        scale: () => 1,
        screenToCanvas: (position) => position,
        viewportSize: () => const Size(800, 600),
        boundsOf: (value) => switch (value) {
          final ArrowElementData arrow => arrow.bounds,
          final ShapeElementData shape => shape.position & shape.size,
          _ => throw ArgumentError('Unexpected element'),
        },
        mediaWidth: 100,
        clearEditing: () {},
        onError: fail,
        resolveArrow: (_) => projected,
        writeClipboardText: (text) async => payload = text,
        readClipboard: () async => (text: payload, image: null),
      );
      await clipboard.copy(
        null,
        targets: [
          'arrow',
          ...['a', 'b'].take(targetCount),
        ],
      );
      final captured = decodeCanvasClipboard(payload!)!.elements.first as ArrowElementData;
      expect(captured.start, projected.start);
      expect(captured.end, projected.end);
      expect(captured.startAttachment, targetCount >= 1 ? _boundArrow.startAttachment : null);
      expect(captured.endAttachment, targetCount >= 2 ? _boundArrow.endAttachment : null);

      const pointer = Offset(400, 300);
      final targets = _menuDocument.elements.cast<ShapeElementData>().take(targetCount).toList();
      final bounds = targets.fold(
        projected.bounds,
        (bounds, shape) => bounds.expandToInclude(shape.position & shape.size),
      );
      final delta = pointer - bounds.center;
      await clipboard.paste(null, position: pointer);
      final pasted = session.document.elements.skip(3).toList();
      expect(pasted, hasLength(1 + targetCount));
      final arrow = pasted.first as ArrowElementData;
      _expectShifted(captured, arrow, delta);
      expect(arrow.id, isNot(_boundArrow.id));
      expect(
        arrow.startAttachment,
        targetCount >= 1 ? ArrowAttachment(targetId: pasted[1].id, side: ArrowAnchorSide.right) : null,
      );
      expect(
        arrow.endAttachment,
        targetCount >= 2 ? ArrowAttachment(targetId: pasted[2].id, side: ArrowAnchorSide.left) : null,
      );
      for (var i = 0; i < targetCount; i++) {
        expect(pasted[i + 1].id, isNot(anyOf('a', 'b')));
        _expectShifted(targets[i], pasted[i + 1], delta);
      }
      expect(session.selectedIds, pasted.map((value) => value.id).toSet());
      session.undo();
      expect(session.document.elements, [_boundArrow, ..._menuDocument.elements]);
    });
  }

  test('invalid clipboard relationships prevent cross-folder attachment I/O', () async {
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final attachments = _TrackedAttachmentStore({'Source/$path': onePixelPngBytes});
    final session = testSession(_emptyDocument);
    final errors = <String>[];
    final clipboard = CanvasClipboard(
      session: session,
      attachments: attachments,
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      canvasDirectory: 'Destination',
      clearEditing: () {},
      onError: errors.add,
      readClipboard: () async => (
        text: encodeCanvasClipboard([
          _boundArrow,
          MediaElementData(id: 'b', position: Offset.zero, width: 280, url: path),
        ], sourceDirectory: 'Source'),
        image: null,
      ),
    );
    await clipboard.paste(null);
    expect(errors, ['Could not paste canvas elements']);
    expect(attachments.reads, 0);
    expect(attachments.files.keys, ['Source/$path']);
    expect(session.document.elements, isEmpty);
  });

  test('delayed Cut detaches surviving arrows at the removal-time position', () async {
    final session = testSession(_menuDocument.copyWith(elements: [_boundArrow, ..._menuDocument.elements]));
    final write = Completer<void>();
    final clipboard = CanvasClipboard(
      session: session,
      attachments: TestAttachmentStore(),
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      clearEditing: () {},
      onError: fail,
      writeClipboardText: (_) => write.future,
      removeElements: (ids) {
        final target = session.element('a')! as ShapeElementData;
        session.remove(ids, resolvedEnds: {'arrow': (start: (target.position & target.size).centerRight, end: null)});
      },
    );
    final cut = clipboard.copy(null, cut: true, targets: ['a']);
    session.move(['a'], const Offset(40, 0));
    final beforeCut = session.document;
    write.complete();
    await cut;
    expect(session.element('a'), isNull);
    expect(session.element('arrow'), _boundArrow.copyWith(start: const Offset(420, 340), clearStartAttachment: true));
    session.undo();
    expect(session.document, beforeCut);
  });

  test('clipboard preserves a media source without saved presentation state', () {
    final media = MediaElementData(
      id: 'link',
      position: Offset.zero,
      width: 480,
      url: 'https://example.com/article',
    );
    final restored =
        decodeCanvasClipboard(encodeCanvasClipboard([media], sourceDirectory: ''))!.elements.single as MediaElementData;
    expect(restored.url, media.url);
    expect(restored.toJson(), isNot(contains('kind')));
    expect(restored, media);
  });

  test(
    'clipboard payload round-trips and rejects recognized malformed data',
    () {
      final payload = encodeCanvasClipboard(_document.elements, sourceDirectory: '');
      expect(
        decodeCanvasClipboard(
          payload,
        )!.elements.map((element) => element.toJson()),
        _document.elements.map((element) => element.toJson()),
      );
      expect(decodeCanvasClipboard('ordinary clipboard text'), isNull);
      expect(
        () => decodeCanvasClipboard(
          '{"format":"elseplane-canvas-clipboard","version":1}',
        ),
        throwsFormatException,
      );
      expect(
        () => decodeCanvasClipboard(
          '{"format":"elseplane-canvas-clipboard",',
        ),
        throwsFormatException,
      );
    },
  );

  test('clipboard preserves text backgrounds and font size and rejects the previous version', () {
    var text = _document.elements.whereType<TextElementData>().first;
    for (final background in BlockBackgroundKind.values) {
      text = text.copyWith(style: text.style.copyWith(background: background, fontSize: 24));
      final payload = encodeCanvasClipboard([text], sourceDirectory: '');
      final restored = decodeCanvasClipboard(payload)!.elements.single as TextElementData;
      expect(restored.style.background, background);
      expect(restored.style.fontSize, 24);
      final previous = jsonDecode(payload) as Map<String, dynamic>;
      previous['version'] = canvasClipboardVersion - 1;
      expect(() => decodeCanvasClipboard(jsonEncode(previous)), throwsFormatException);
    }
  });

  test('clipboard v5 requires a validated source directory', () {
    final payload = encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: 'Projects/Map');
    expect(decodeCanvasClipboard(payload)!.sourceDirectory, 'Projects/Map');
    final missingContext = jsonDecode(payload) as Map<String, dynamic>..remove('sourceDirectory');
    expect(() => decodeCanvasClipboard(jsonEncode(missingContext)), throwsFormatException);
    final oldVersion = jsonDecode(payload) as Map<String, dynamic>..['version'] = 4;
    expect(() => decodeCanvasClipboard(jsonEncode(oldVersion)), throwsFormatException);
    for (final directory in ['/absolute', 'Projects/../Map', 'Projects//Map']) {
      expect(() => encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: directory), throwsFormatException);
    }
  });

  test('copy captures its source directory before the clipboard write', () async {
    final session = testSession(_menuDocument)..setSelection(['a']);
    final write = Completer<void>();
    String? payload;
    final clipboard = CanvasClipboard(
      session: session,
      attachments: TestAttachmentStore(),
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      canvasDirectory: 'Before/Move',
      clearEditing: () {},
      onError: fail,
      writeClipboardText: (text) {
        payload = text;
        return write.future;
      },
    );

    final copy = clipboard.copy(null);
    clipboard.canvasDirectory = 'After/Move';
    write.complete();
    await copy;
    expect(decodeCanvasClipboard(payload!)!.sourceDirectory, 'Before/Move');
  });

  test('cross-folder paste copies images to its destination before insert', () async {
    const first = 'attachments/11111111-1111-4111-8111-111111111111.png';
    const second = 'attachments/22222222-2222-4222-8222-222222222222.jpg';
    final elements = [
      TextElementData(
        id: 'text',
        position: Offset.zero,
        width: 280,
        height: null,
        markdown: '![one]($first)\n![two]($second)',
        style: const TextNodeStyle(fontFamily: 'Inter'),
      ),
      MediaElementData(id: 'media', position: Offset.zero, width: 280, url: first),
    ];
    final sourceBytes = <String, Uint8List>{
      'Source/$first': onePixelPngBytes,
      'Source/$second': onePixelPngBytes,
    };
    final attachments = TestAttachmentStore(sourceBytes);
    final session = testSession(_emptyDocument);
    final read = Completer<CanvasClipboardSnapshot>();
    final invalidations = <Set<String>>[];
    final clipboard = CanvasClipboard(
      session: session,
      attachments: attachments,
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      canvasDirectory: 'Destination',
      clearEditing: () {},
      onError: fail,
      invalidateAttachments: invalidations.add,
      readClipboard: () => read.future,
    );

    final paste = clipboard.paste(null);
    read.complete((
      text: encodeCanvasClipboard(elements, sourceDirectory: 'Source'),
      image: null,
    ));
    await paste;

    expect(attachments.files['Destination/$first'], onePixelPngBytes);
    expect(attachments.files['Destination/$second'], onePixelPngBytes);
    expect(attachments.files['Source/$first'], onePixelPngBytes);
    expect(invalidations, [
      {'Destination/$first', 'Destination/$second'},
    ]);
    expect(session.document.elements, hasLength(2));
    expect((session.document.elements.first as TextElementData).markdown, (elements.first as TextElementData).markdown);
    expect((session.document.elements.last as MediaElementData).url, first);
  });

  test('failed cross-folder copy inserts nothing and invalidates attempted keys', () async {
    const first = 'attachments/11111111-1111-4111-8111-111111111111.png';
    const second = 'attachments/22222222-2222-4222-8222-222222222222.png';
    final elements = [
      MediaElementData(id: 'first', position: Offset.zero, width: 280, url: first),
      MediaElementData(id: 'second', position: Offset.zero, width: 280, url: second),
    ];
    final attachments = _FailSecondCopyWrite({
      'Source/$first': onePixelPngBytes,
      'Source/$second': onePixelPngBytes,
    });
    final session = testSession(_emptyDocument);
    final invalidations = <Set<String>>[];
    final errors = <String>[];
    final clipboard = CanvasClipboard(
      session: session,
      attachments: attachments,
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      canvasDirectory: 'Destination',
      clearEditing: () {},
      onError: errors.add,
      invalidateAttachments: invalidations.add,
      readClipboard: () async => (
        text: encodeCanvasClipboard(elements, sourceDirectory: 'Source'),
        image: null,
      ),
    );

    await clipboard.paste(null);
    expect(session.document.elements, isEmpty);
    expect(errors, ['Could not paste canvas elements']);
    expect(invalidations, [
      {'Destination/$first', 'Destination/$second'},
    ]);
    expect(attachments.files['Source/$first'], onePixelPngBytes);
    expect(attachments.files['Destination/$first'], onePixelPngBytes);
    expect(attachments.files.containsKey('Destination/$second'), isFalse);
  });

  test('same-parent paste shares attachment paths without reads or writes', () async {
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final element = MediaElementData(id: 'image', position: Offset.zero, width: 280, url: path);
    final attachments = TestAttachmentStore();
    final session = testSession(_emptyDocument);
    var invalidated = false;
    final clipboard = CanvasClipboard(
      session: session,
      attachments: attachments,
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      canvasDirectory: 'Same',
      clearEditing: () {},
      onError: fail,
      invalidateAttachments: (_) => invalidated = true,
      readClipboard: () async => (
        text: encodeCanvasClipboard([element], sourceDirectory: 'Same'),
        image: null,
      ),
    );

    await clipboard.paste(null);
    expect(session.document.elements, hasLength(1));
    expect(attachments.files, isEmpty);
    expect(invalidated, isFalse);
  });

  test('clipboard preserves shape geometry and styled label', () {
    final shape = ShapeElementData(
      id: 'shape',
      kind: ShapeKind.diamond,
      position: const Offset(30, 40),
      size: const Size(120, 80),
      strokeColor: const Color(0xffdc3f3f),
      fillColor: const Color(0xffffc936),
      strokeWidth: 4,
      text: 'Canvas label — 雪',
      labelFontSize: 24,
      labelFontFamily: 'Unavailable Family',
      labelColor: const Color(0x80ff0000),
    );

    final restored =
        decodeCanvasClipboard(
              encodeCanvasClipboard([shape], sourceDirectory: ''),
            )!.elements.single
            as ShapeElementData;
    expect(restored.toJson(), shape.toJson());
  });

  test('serialized media clipboard preserves raw and unusable source strings', () {
    const sources = ['  example.com/article?x=1  ', 'javascript:alert(1)', 'https:///missing-host'];
    final payload = encodeCanvasClipboard([
      for (var index = 0; index < sources.length; index++)
        MediaElementData(id: 'media-$index', position: Offset.zero, width: 480, url: sources[index]),
    ], sourceDirectory: '');
    expect(
      decodeCanvasClipboard(payload)!.elements.whereType<MediaElementData>().map((element) => element.url),
      sources,
    );
  });

  for (final cut in [false, true]) {
    for (final explicitTargets in [false, true]) {
      test(
        '${cut ? 'Cut' : 'Copy'} preserves stack order with reversed ${explicitTargets ? 'targets' : 'selection'}',
        () async {
          final session = testSession(_menuDocument)..setSelection(explicitTargets ? ['a'] : ['b', 'a']);
          String? payload;
          final clipboard = CanvasClipboard(
            session: session,
            attachments: TestAttachmentStore(),
            enabled: () => true,
            menuOpen: () => false,
            editing: () => false,
            pointerPosition: () => null,
            scale: () => 1,
            screenToCanvas: (position) => position,
            viewportSize: () => const Size(800, 600),
            boundsOf: (_) => Rect.zero,
            mediaWidth: 100,
            clearEditing: () {},
            onError: fail,
            writeClipboardText: (text) async => payload = text,
            readClipboard: () async => (text: payload, image: null),
          );

          await clipboard.copy(null, cut: cut, targets: explicitTargets ? ['b', 'a'] : null);
          expect(decodeCanvasClipboard(payload!)!.elements.map((value) => value.id), ['a', 'b']);
          expect(session.document.elements, cut ? isEmpty : _menuDocument.elements);
          await clipboard.paste(null);
          final pasted = session.document.elements.skip(cut ? 0 : 2).toList();
          expect(pasted, hasLength(2));
          for (var index = 0; index < 2; index++) {
            _expectShifted(_menuDocument.elements[index], pasted[index], cut ? Offset.zero : const Offset(24, 24));
          }
        },
      );
    }
  }

  test('delayed Cut does not remove a target restored under the same ID', () async {
    final session = testSession(_menuDocument)..setSelection(['a']);
    final write = Completer<void>();
    final clipboard = CanvasClipboard(
      session: session,
      attachments: TestAttachmentStore(),
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      clearEditing: () {},
      onError: fail,
      writeClipboardText: (_) => write.future,
    );

    final originalLifetime = session.elementLifetime('a');
    final cut = clipboard.copy(null, cut: true);
    session
      ..remove(['a'])
      ..finishOperation()
      ..undo();
    expect(session.elementLifetime('a'), isNot(same(originalLifetime)));

    write.complete();
    await cut;
    expect(session.document.elements.map((element) => element.id), ['a', 'b']);
  });

  testWidgets('copies, pastes, cuts, restores, and persists mixed elements', (
    tester,
  ) async {
    final store = TestLibraryStore(_document);
    String? clipboard;
    var failWrite = false;
    await pumpCanvas(
      tester,
      store,
      readClipboard: () async => (text: clipboard, image: null),
      writeClipboardText: (text) async {
        if (failWrite) throw StateError('write failed');
        clipboard = text;
      },
    );
    for (final model in _models(tester).reversed) {
      model.setSelected(value: true);
    }
    await _shortcut(tester, LogicalKeyboardKey.keyC);
    expect(clipboard, isNotNull);

    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await pumpPastSave(tester);
    final copied = store.persisted!;
    final renderer = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    expect(renderer.childOrder, copied.elements.map((element) => element.id));
    expect(copied.elements, hasLength(8));
    expect(_types(copied.elements), [
      ..._types(_document.elements),
      ..._types(_document.elements),
    ]);
    expect(copied.elements.map((element) => element.id).toSet(), hasLength(8));
    final firstPaste = copied.elements.skip(4).toList();
    for (var index = 0; index < 4; index++) {
      _expectShifted(
        _document.elements[index],
        firstPaste[index],
        const Offset(24, 24),
      );
    }
    _expectOnlySelected(
      tester,
      firstPaste.map((element) => element.id).toSet(),
    );

    failWrite = true;
    await _shortcut(tester, LogicalKeyboardKey.keyX);
    await tester.pump();
    expect(_models(tester), hasLength(8));
    expect(find.text('Could not cut canvas elements'), findsOneWidget);

    failWrite = false;
    await _shortcut(tester, LogicalKeyboardKey.keyX);
    await pumpPastSave(tester);
    expect(store.persisted!.elements, hasLength(4));

    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await pumpPastSave(tester);
    final restored = store.persisted!;
    expect(restored.elements, hasLength(8));
    final restoredPaste = restored.elements.skip(4).toList();
    expect(
      restoredPaste
          .map((element) => element.id)
          .toSet()
          .intersection(
            firstPaste.map((element) => element.id).toSet(),
          ),
      isEmpty,
    );
    for (var index = 0; index < 4; index++) {
      _expectShifted(firstPaste[index], restoredPaste[index], Offset.zero);
    }
    _expectOnlySelected(
      tester,
      restoredPaste.map((element) => element.id).toSet(),
    );

    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await pumpPastSave(tester);
    final cascaded = store.persisted!;
    expect(cascaded.elements, hasLength(12));
    for (var index = 0; index < 4; index++) {
      _expectShifted(
        firstPaste[index],
        cascaded.elements[index + 8],
        const Offset(24, 24),
      );
    }
    _expectOnlySelected(
      tester,
      cascaded.elements.skip(8).map((element) => element.id).toSet(),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(const Offset(300, 400));
    await _shortcut(tester, LogicalKeyboardKey.keyC);

    const target = Offset(600, 400);
    await mouse.moveTo(target);
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await pumpPastSave(tester);
    final controller = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    final targetOnCanvas = controller.offset + target / controller.scale;
    expect(_selectedBounds(tester).center, targetOnCanvas);

    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await pumpPastSave(tester);
    expect(
      _selectedBounds(tester).center,
      targetOnCanvas + const Offset(24, 24) / controller.scale,
    );

    clipboard = encodeCanvasClipboard(
      _document.elements.map(
        (element) => element.copyWith(id: 'external-${element.id}'),
      ),
      sourceDirectory: '',
    );
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await pumpPastSave(tester);
    expect(_selectedBounds(tester).center, targetOnCanvas);
    await mouse.removePointer();
  });

  for (final group in [false, true]) {
    for (final action in ['Copy', 'Cut', 'Delete']) {
      testWidgets('$action captures ${group ? 'group' : 'single'} targets, persists, and undoes once', (tester) async {
        final store = TestLibraryStore(_menuDocument);
        final write = Completer<void>();
        String? payload;
        await pumpCanvas(
          tester,
          store,
          writeClipboardText: (text) {
            payload = text;
            return write.future;
          },
        );
        if (group) {
          for (final model in _models(tester)) {
            model.setSelected(value: true);
          }
        }
        await _openMenu(tester, const Offset(310, 310));
        expect(find.text('Convert to code'), findsNothing);
        expect(find.text('Convert to text'), findsNothing);
        for (final model in _models(tester)) {
          model.setSelected(value: model.data.id == 'b');
        }
        await tester.tap(find.text(action));
        await tester.pump();
        expect(find.text('Arrange'), findsNothing);
        if (action != 'Delete') {
          expect(decodeCanvasClipboard(payload!)!.elements.map((element) => element.id), group ? ['a', 'b'] : ['a']);
          write.complete();
          await tester.pump();
        }
        await pumpPastSave(tester);
        final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
        final remaining = action == 'Copy'
            ? ['a', 'b']
            : group
            ? <String>[]
            : ['b'];
        expect(canvas.childOrder, remaining);
        if (action == 'Copy') {
          expect(store.persisted, isNull);
        } else {
          expect(store.persisted!.elements.map((element) => element.id), remaining);
        }
        await _shortcut(tester, LogicalKeyboardKey.keyZ);
        expect(canvas.childOrder, ['a', 'b']);
        await _shortcut(tester, LogicalKeyboardKey.keyZ);
        expect(canvas.childOrder, ['a', 'b']);
      });
    }
  }

  testWidgets('first enabled menu items receive focus and Escape preserves selection', (tester) async {
    await pumpCanvas(tester, TestLibraryStore(_menuDocument));
    await _openMenu(tester, const Offset(310, 310));
    MenuItemButton button(String label) => tester.widget<MenuItemButton>(
      find.ancestor(of: find.text(label), matching: find.byType(MenuItemButton)),
    );
    expect(button('Cut').focusNode!.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_models(tester).first.selected, isTrue);
    await _openMenu(tester, const Offset(400, 550));
    expect(button('Paste').focusNode!.hasPrimaryFocus, isTrue);
    expect(find.text('Cut'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Paste'), findsNothing);
    expect(_models(tester).first.selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_models(tester).every((model) => !model.selected), isTrue);
  });

  testWidgets('failed menu Cut preserves targets and undo history', (tester) async {
    final store = TestLibraryStore(_menuDocument);
    await pumpCanvas(tester, store, writeClipboardText: (_) async => throw StateError('denied'));
    await _openMenu(tester, const Offset(310, 310));
    await tester.tap(find.text('Cut'));
    await tester.pumpAndSettle();
    expect(find.text('Could not cut canvas elements'), findsOneWidget);
    expect(_models(tester).map((model) => model.data.id), ['a', 'b']);
    await pumpPastSave(tester);
    expect(store.persisted, isNull);
    await _shortcut(tester, LogicalKeyboardKey.keyZ);
    expect(_models(tester), hasLength(2));
  });

  for (final emptyCanvas in [false, true]) {
    testWidgets(
      'delayed menu Paste centers at captured ${emptyCanvas ? 'empty canvas' : 'object'} location under zoom',
      (tester) async {
        final store = TestLibraryStore(_menuDocument);
        final read = Completer<CanvasClipboardSnapshot>();
        await pumpCanvas(tester, store, readClipboard: () => read.future);
        final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller
          ..updateScalebyDelta(0.5, focalPoint: Offset.zero);
        await tester.pumpAndSettle();
        final first = _models(tester).first..setSelected(value: true);
        final position = emptyCanvas ? const Offset(600, 420) : canvas.getInfo('a').ssPosition + const Offset(5, 5);
        final target = canvas.offset + position / canvas.scale;
        await _openMenu(tester, position);
        expect(first.selected, isTrue);
        if (emptyCanvas) {
          expect(find.text('Arrange'), findsNothing);
          expect(find.text('Copy'), findsNothing);
          expect(find.text('Delete'), findsNothing);
        }
        await tester.tap(find.text('Paste'));
        await tester.pump();
        expect(find.text('Paste'), findsNothing);
        final mouse = await tester.createGesture(pointer: 99, kind: PointerDeviceKind.mouse);
        await mouse.moveTo(const Offset(750, 550));
        canvas.updateScalebyDelta(0.25);
        await tester.pump();
        read.complete((text: encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: ''), image: null));
        await tester.pumpAndSettle();
        expect(_selectedBounds(tester).center, target);
        final pasted = _models(tester).where((model) => model.selected).toList();
        expect(pasted, hasLength(2));
        expect(pasted[1].canvasPosition - pasted[0].canvasPosition, const Offset(200, 0));
        expect(canvas.childOrder.skip(2), pasted.map((model) => model.data.id));
        await pumpPastSave(tester);
        expect(store.persisted!.elements, hasLength(4));
        await _shortcut(tester, LogicalKeyboardKey.keyZ);
        expect(canvas.childOrder, ['a', 'b']);
        await _shortcut(tester, LogicalKeyboardKey.keyZ);
        expect(canvas.childOrder, ['a', 'b']);
        await mouse.removePointer();
      },
    );
  }

  for (final image in [false, true]) {
    testWidgets('menu Paste centers ${image ? 'images' : 'media URLs'} at its captured location', (tester) async {
      final read = Completer<CanvasClipboardSnapshot>();
      final store = TestLibraryStore(_emptyDocument);
      await pumpCanvas(
        tester,
        store,
        attachmentStore: TestAttachmentStore(),
        readClipboard: () => read.future,
      );
      final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller
        ..updateScalebyDelta(0.5, focalPoint: Offset.zero);
      await tester.pumpAndSettle();
      const position = Offset(400, 300);
      final target = canvas.offset + position / canvas.scale;
      await _openMenu(tester, position);
      await tester.runAsync(() async {
        tester
            .widget<MenuItemButton>(
              find.ancestor(of: find.text('Paste'), matching: find.byType(MenuItemButton)),
            )
            .onPressed!();
        canvas.updateScalebyDelta(0.5);
        read.complete((
          text: image ? 'ordinary text' : 'https://example.com/image.png',
          image: image ? (name: null, bytes: onePixelPngBytes, extension: 'png') : null,
        ));
        await Future.doWhile(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
          return store.persisted?.elements.length != 1;
        }).timeout(const Duration(seconds: 5));
      });
      await tester.pumpAndSettle();
      final model = tester.widget<MediaElementView>(find.byType(MediaElementView)).resources;
      expect((model.canvasPosition & model.canvasSize).center, target);
      expect(model.selected, isTrue);
      await pumpPastSave(tester);
      expect(store.persisted!.elements, hasLength(1));
      await _shortcut(tester, LogicalKeyboardKey.keyZ);
      expect(canvas.childOrder, isEmpty);
    });
  }

  for (final key in [
    LogicalKeyboardKey.keyC,
    LogicalKeyboardKey.keyX,
    LogicalKeyboardKey.keyV,
    LogicalKeyboardKey.delete,
  ]) {
    for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
      testWidgets('$platform menu shortcut $key uses captured targets and position', (tester) async {
        String? payload;
        await pumpCanvas(
          tester,
          TestLibraryStore(_menuDocument),
          platform: platform,
          writeClipboardText: (text) async => payload = text,
          readClipboard: () async => (
            text: encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: ''),
            image: null,
          ),
        );
        await _openMenu(tester, const Offset(310, 310));
        for (final model in _models(tester)) {
          model.setSelected(value: model.data.id == 'b');
        }
        if (key == LogicalKeyboardKey.delete) {
          await tester.sendKeyEvent(platform == TargetPlatform.macOS ? LogicalKeyboardKey.backspace : key);
        } else {
          await _shortcut(tester, key, platform: platform);
        }
        await tester.pumpAndSettle();
        expect(find.text('Arrange'), findsNothing);
        if (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX) {
          expect(decodeCanvasClipboard(payload!)!.elements.single.id, 'a');
        }
        if (key == LogicalKeyboardKey.keyX || key == LogicalKeyboardKey.delete) {
          expect(_models(tester).single.data.id, 'b');
        } else if (key == LogicalKeyboardKey.keyV) {
          expect(_selectedBounds(tester).center, const Offset(310, 310));
        } else {
          expect(_models(tester), hasLength(2));
        }
      });
    }
  }

  testWidgets('oversized image clipboard read reports its failure', (tester) async {
    final read = Completer<CanvasClipboardSnapshot>();
    final store = TestLibraryStore(_menuDocument);
    final attachments = TestAttachmentStore();
    await pumpCanvas(tester, store, attachmentStore: attachments, readClipboard: () => read.future);
    _models(tester).first.setSelected(value: true);
    await _shortcut(tester, LogicalKeyboardKey.keyV);

    read.completeError(const FormatException('Image exceeds 10 MiB'));
    await tester.pumpAndSettle();
    final error = find.descendant(
      of: find.byType(NotificationHost),
      matching: find.text('Could not paste canvas elements'),
    );
    expect(error, findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(error, findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss notification'));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(tester.takeException(), isNull);
    expect(
      _models(tester).map((model) => model.data.toJson()),
      _menuDocument.elements.map((data) => data.toJson()),
    );
    _expectOnlySelected(tester, {'a'});
    expect(attachments.files, isEmpty);
    await pumpPastSave(tester);
    expect(store.persisted, isNull);

    await _shortcut(tester, LogicalKeyboardKey.keyZ);
    expect(
      _models(tester).map((model) => model.data.toJson()),
      _menuDocument.elements.map((data) => data.toJson()),
    );
    _expectOnlySelected(tester, {'a'});
    await pumpPastSave(tester);
    expect(store.persisted, isNull);
  });

  test('pending paste completes after selection and tool changes', () async {
    final session = testSession(_menuDocument);
    final read = Completer<CanvasClipboardSnapshot>();
    final clipboard = CanvasClipboard(
      session: session,
      attachments: TestAttachmentStore(),
      enabled: () => true,
      menuOpen: () => false,
      editing: () => false,
      pointerPosition: () => null,
      scale: () => 1,
      screenToCanvas: (position) => position,
      viewportSize: () => const Size(800, 600),
      boundsOf: (_) => Rect.zero,
      mediaWidth: 100,
      clearEditing: () {},
      onError: fail,
      readClipboard: () => read.future,
    );

    final paste = clipboard.paste(null);
    session
      ..setSelection(['b'])
      ..chooseTool(CanvasTool.text);
    read.complete((text: encodeCanvasClipboard([_menuDocument.elements.first], sourceDirectory: ''), image: null));
    await paste;

    expect(session.document.elements, hasLength(3));
    expect(session.tool, CanvasTool.text);
    expect(session.selectedIds, {session.document.elements.last.id});
  });

  testWidgets('Select All preserves pending Cut when every object is already selected', (tester) async {
    final write = Completer<void>();
    final store = TestLibraryStore(_menuDocument);
    await pumpCanvas(tester, store, writeClipboardText: (_) => write.future);
    await _shortcut(tester, LogicalKeyboardKey.keyA);
    await _shortcut(tester, LogicalKeyboardKey.keyX);
    await _shortcut(tester, LogicalKeyboardKey.keyA);
    write.complete();
    await tester.pumpAndSettle();
    await pumpPastSave(tester);
    expect(_models(tester), isEmpty);
    expect(store.persisted!.elements, isEmpty);
    await _shortcut(tester, LogicalKeyboardKey.keyZ);
    expect(_models(tester).map((model) => model.data.id), ['a', 'b']);
  });

  for (final cut in [false, true]) {
    testWidgets('pending ${cut ? 'Cut' : 'Paste'} cannot affect a replacement document', (tester) async {
      final read = Completer<CanvasClipboardSnapshot>();
      final write = Completer<void>();
      await pumpCanvas(
        tester,
        TestLibraryStore(_menuDocument),
        readClipboard: () => read.future,
        writeClipboardText: (_) => write.future,
      );
      await _openMenu(tester, const Offset(310, 310));
      await tester.tap(find.text(cut ? 'Cut' : 'Paste'));
      await tester.pump();
      await replaceTestEditor(tester, _emptyDocument);
      await tester.pumpAndSettle();
      await replaceTestEditor(tester, _menuDocument);
      await tester.pumpAndSettle();
      read.complete((text: encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: ''), image: null));
      write.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller.childOrder, ['a', 'b']);
      expect(tester.takeException(), isNull);
    });
  }

  for (final failDelete in [false, true]) {
    testWidgets(
      'canvas image paste after session end ${failDelete ? 'ignores cleanup failure' : 'deletes its unpublished attachment'}',
      (tester) async {
        final attachments = (await tester.runAsync(() async => _PausedImageWrite(failDeletes: failDelete)))!;
        final store = TestLibraryStore(_emptyDocument);
        await pumpCanvas(
          tester,
          store,
          attachmentStore: attachments,
          readClipboard: () async => (text: null, image: (name: null, bytes: onePixelPngBytes, extension: 'png')),
        );
        await tester.runAsync(() async {
          await _shortcut(tester, LogicalKeyboardKey.keyV);
          await attachments.started.future;
        });
        await replaceTestEditor(tester, _emptyDocument);
        await tester.runAsync(() async {
          attachments.release.complete();
          await attachments.finished.future;
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pumpAndSettle();
        expect(find.byType(MediaElementView), findsNothing);
        expect(attachments.files, hasLength(failDelete ? 1 : 0));
        expect(find.text('Could not paste canvas elements'), findsNothing);
        expect(store.persisted, isNull);
      },
    );
  }

  for (final group in [false, true]) {
    testWidgets('context menu converts blocks in place (group $group)', (tester) async {
      final a = TextElementData(
        id: 'a',
        position: const Offset(150, 150),
        width: 180,
        height: 100,
        autoArrange: false,
        rotation: 0.1,
        style: const TextNodeStyle(fontFamily: defaultFontFamily, background: BlockBackgroundKind.glass),
        markdown: '~~~~py\nx\n```\n\n~~~~',
      );
      final b = a.copyWith(id: 'b', position: const Offset(470, 150), markdown: ' **literal** ');
      final child = CanvasOutlineNode(elementId: 'child');
      final original = CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          a,
          _boundArrow,
          b,
          b.copyWith(id: 'child', position: const Offset(900, 700)),
        ],
        outline: [
          CanvasOutlineNode(elementId: 'a', children: [child]),
        ],
      );
      await pumpCanvas(tester, TestLibraryStore(original));
      final session = _models(tester).first.session;
      final ids = {'a', if (group) 'b'};
      session.setSelection(ids);
      const point = Offset(210, 200);
      Future<void> convert(String to, String from) async {
        session.setActive('a');
        await tester.pumpAndSettle();
        expect(find.byType(from == 'text' ? TextToolSettings : CodeToolSettings), findsOneWidget);
        expect(find.text('Convert to code'), findsNothing);
        expect(find.text('Convert to text'), findsNothing);
        await _openMenu(tester, point);
        expect(find.text('Convert to $from'), findsNothing);
        await tester.tap(find.text('Convert to $to'));
        await tester.pumpAndSettle();
        expect(session.selectedIds, ids);
        expect(session.activeId, isNull);
        expect(session.editing, isNull);
        expect(session.document.elements.map((e) => e.id), ['a', 'arrow', 'b', 'child']);
        expect(session.element('arrow'), _boundArrow);
        expect(find.text('Convert to $to'), findsNothing);
      }

      await convert('code', 'text');
      final code = session.element('a')! as CodeElementData;
      expect(code.source, 'x\n```\n');
      expect(code.language, CodeLanguage.python);
      expect(code.size, const Size(280, 240));
      expect(code.background, a.style.background);
      expect(code.position, a.position);
      expect(code.rotation, a.rotation);
      expect(code.autoArrange, isFalse);
      expect(code.title, isEmpty);
      expect(code.showLineNumbers, isTrue);
      expect(session.document.outline, [child]);
      if (group) {
        final raw = session.element('b')! as CodeElementData;
        expect(raw.source, b.markdown);
        expect(raw.language, CodeLanguage.plainText);
      } else {
        expect(session.element('b'), b);
        session.setSelection(['a', 'b']);
        await _openMenu(tester, point);
        expect(find.text('Arrange'), findsOneWidget);
        expect(find.text('Convert to code'), findsNothing);
        expect(find.text('Convert to text'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      final converted = session.document;
      session.undo();
      await tester.pumpAndSettle();
      expect(session.document.elements, original.elements);
      expect(session.document.outline, original.outline);
      session.redo();
      await tester.pumpAndSettle();
      session.setSelection(ids);
      await convert('text', 'code');
      final text = session.element('a')! as TextElementData;
      expect(text.markdown, '````python\nx\n```\n\n````');
      expect(text.style.background, code.background);
      expect(text.style.fontFamily, defaultFontFamily);
      expect(text.style.color, defaultCanvasColor);
      expect(text.position, a.position);
      expect(text.rotation, a.rotation);
      expect(text.autoArrange, isFalse);
      expect(Size(text.width, text.height!), code.size);
      expect((session.element('b')! as TextElementData).markdown, b.markdown);
      await convert('code', 'text');
      expect(session.document.elements, converted.elements);
      session.undo();
      expect(session.element('a'), text);
      session.undo();
      expect(session.document.elements, converted.elements);
      await tester.pumpAndSettle();
    });
  }

  const frame = FrameElementData(id: 'f', position: Offset(100, 100), size: Size(500, 200), color: defaultCanvasColor);
  testWidgets('delayed paste interrupts a move without a release-time membership edit', (tester) async {
    final read = Completer<CanvasClipboardSnapshot>();
    final shape = _menuDocument.elements.first as ShapeElementData;
    final document = _menuDocument.copyWith(elements: [frame, shape]);
    await pumpCanvas(tester, TestLibraryStore(document), readClipboard: () => read.future);
    final session = _models(tester).single.session;
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    final drag = await tester.startGesture(const Offset(340, 340), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, -100));
    await tester.pump();
    final moved = shape.copyWith(position: const Offset(300, 200));
    expect(session.element('a'), moved);
    read.complete((text: 'pasted', image: null));
    await tester.pumpAndSettle();
    expect(session.document.elements.whereType<TextElementData>(), hasLength(1));
    await drag.moveBy(const Offset(10, 0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(session.element('a'), moved);
    session.undo();
    expect(session.document.elements, [frame, moved]);
    session.undo();
    expect(session.document.elements, document.elements);
    await tester.pumpAndSettle();
  });

  for (final inside in [true, false]) {
    testWidgets('fenced code paste and horizontal drag agree on body center inside=$inside', (tester) async {
      final document = _emptyDocument.copyWith(elements: [frame]);
      await pumpCanvas(
        tester,
        TestLibraryStore(document),
        readClipboard: () async => (text: '~~~js\nx\n~~~', image: null),
      );
      final point = Offset(350, inside ? 282 : 284);
      await _openMenu(tester, point);
      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
      final model = _models(tester).single;
      final code = model.data as CodeElementData;
      expect((model.canvasPosition & model.canvasSize).center, point);
      expect(code.size.center(code.position).dy, inside ? 299 : 301);
      expect(code.frameId, inside ? 'f' : null);
      await tester.dragFrom(point, const Offset(6, 0), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(model.data, code.copyWith(position: code.position + const Offset(6, 0)));
    });
  }

  testWidgets('menu Paste captures position and background for one inactive Code block', (tester) async {
    final store = TestLibraryStore(_emptyDocument);
    final read = Completer<CanvasClipboardSnapshot>();
    await pumpCanvas(tester, store, readClipboard: () => read.future, surfaceStyle: SurfaceStyle.glass);
    final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller
      ..updateScalebyDelta(1, focalPoint: Offset.zero);
    await tester.pumpAndSettle();
    const position = Offset(320, 240);
    final target = canvas.offset + position / canvas.scale;
    await _openMenu(tester, position);
    await tester.tap(find.text('Paste'));
    await tester.pump();
    canvas.updateScalebyDelta(-0.5, focalPoint: Offset.zero);
    await pumpCanvas(tester, store, readClipboard: () => read.future);
    await tester.pumpAndSettle();
    read.complete((text: '~~~ts\n  x\n~~~', image: null));
    await tester.pumpAndSettle();
    final model = _models(tester).single;
    final block = model.data as CodeElementData;
    expect(block.size, const Size(384, 284));
    expect(block.background, BlockBackgroundKind.glass);
    expect(block.language, CodeLanguage.typescript);
    expect(block.source, '  x');
    expect(block.showLineNumbers, isTrue);
    expect(block.title, isEmpty);
    expect((model.canvasPosition & model.canvasSize).center, target);
    expect(model.selected, isTrue);
    expect(model.session.activeId, isNull);
    expect(model.session.editing, isNull);
    model.session.undo();
    expect(model.session.document.elements, isEmpty);
    model.session.redo();
    expect(model.session.document.elements.single.toJson(), block.toJson());
    await tester.pumpAndSettle();
  });

  testWidgets('menu Paste captures position and background for one inactive Markdown block', (tester) async {
    final store = TestLibraryStore(_emptyDocument);
    final read = Completer<CanvasClipboardSnapshot>();
    await pumpCanvas(tester, store, readClipboard: () => read.future, surfaceStyle: SurfaceStyle.glass);
    final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero);
    await tester.pumpAndSettle();
    const position = Offset(320, 240);
    final target = canvas.offset + position / canvas.scale;
    await _openMenu(tester, position);
    await tester.tap(find.text('Paste'));
    await tester.pump();
    await pumpCanvas(tester, store, readClipboard: () => read.future);
    await tester.pumpAndSettle();
    const source = '  # Heading\n\n**body**  \n';
    read.complete((text: source, image: null));
    await tester.pumpAndSettle();

    final model = _models(tester).single;
    final block = model.data as TextElementData;
    expect(block.markdown, source);
    expect(block.width, textNodeDefaultWidth);
    expect(block.height, textNodeDefaultHeight);
    expect(block.style.fontFamily, defaultFontFamily);
    expect(block.style.color, defaultCanvasColor);
    expect(block.style.background, BlockBackgroundKind.glass);
    expect((model.canvasPosition & model.canvasSize).center, target);
    expect(model.selected, isTrue);
    expect(model.session.activeId, isNull);
    expect(model.session.editing, isNull);
    model.session.undo();
    expect(model.session.document.elements, isEmpty);
    model.session.redo();
    expect(model.session.document.elements.single.toJson(), block.toJson());
    await tester.pumpAndSettle();
  });

  testWidgets('blank clipboard text preserves undo and malformed canvas data reports an error', (tester) async {
    var text = 'ordinary text';
    await pumpCanvas(tester, TestLibraryStore(_emptyDocument), readClipboard: () async => (text: text, image: null));
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    final model = _models(tester).single;
    expect((model.data as TextElementData).style.background, BlockBackgroundKind.card);
    text = ' \n\t ';
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    expect(model.session.document.elements.single.id, model.id);
    expect(find.text('Could not paste canvas elements'), findsNothing);
    await _shortcut(tester, LogicalKeyboardKey.keyZ);
    expect(model.session.document.elements, isEmpty);

    text = '{"format":"elseplane-canvas-clipboard",';
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    expect(find.text('Could not paste canvas elements'), findsOneWidget);
    expect(model.session.document.elements, isEmpty);
    model.session.redo();
    expect(model.session.document.elements.single.id, model.id);
    await tester.pumpAndSettle();
  });

  for (final source in ['ordinary text', '~~~py\nx\n~~~']) {
    testWidgets('ending the session discards a pending paste of $source', (tester) async {
      final read = Completer<CanvasClipboardSnapshot>();
      await pumpCanvas(tester, TestLibraryStore(_menuDocument), readClipboard: () => read.future);
      final original = _models(tester).first.session;
      await _shortcut(tester, LogicalKeyboardKey.keyV);
      await replaceTestEditor(tester, _emptyDocument);
      await tester.pumpAndSettle();
      expect(original.isLive, isFalse);
      read.complete((text: source, image: null));
      await tester.pumpAndSettle();
      expect(original.document.elements, hasLength(2));
      expect(_models(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('routes image clipboard content to media', (
    tester,
  ) async {
    final attachments = TestAttachmentStore();
    final store = TestLibraryStore(_emptyDocument);
    const rawSource = '  example.com:8080/articles/design?source=paste#part  ';
    CanvasClipboardSnapshot clipboard = (text: rawSource, image: null);
    await pumpCanvas(
      tester,
      store,
      attachmentStore: attachments,
      readClipboard: () async => clipboard,
    );

    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await tester.pump();
    expect(
      tester.widget<MediaElementView>(find.byType(MediaElementView)).resources.data.url,
      rawSource,
    );
    expect(tester.widget<MediaElementView>(find.byType(MediaElementView)).resources.isLink, isTrue);
    await pumpPastSave(tester);
    expect((store.persisted!.elements.single as MediaElementData).url, rawSource);

    clipboard = (text: '~~~js\nhttps://example.com\n~~~', image: null);
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    expect(tester.widget<CodeElementView>(find.byType(CodeElementView)).data.language, CodeLanguage.javascript);

    const httpLink = 'http://user:secret@example.com/articles/design';
    clipboard = (text: httpLink, image: null);
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await tester.pump();
    final pastedLink = tester.widgetList<MediaElementView>(find.byType(MediaElementView)).last.resources;
    expect(pastedLink.isLink, isTrue);
    expect(pastedLink.data.url, httpLink);

    clipboard = (text: 'javascript:alert(1)', image: null);
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    expect(find.byType(MediaElementView), findsNWidgets(2));

    expect(tester.widget<TextElementView>(find.byType(TextElementView)).data.markdown, 'javascript:alert(1)');

    clipboard = (
      text: 'https://example.com/ignored.png',
      image: (name: null, bytes: onePixelPngBytes, extension: 'png'),
    );
    await tester.runAsync(
      () async {
        await _shortcut(tester, LogicalKeyboardKey.keyV);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      },
    );
    await tester.pumpAndSettle();

    final pasted = tester.widgetList<MediaElementView>(find.byType(MediaElementView)).last.resources;
    expect(pasted.data.url, matches(attachmentPathPattern));
    expect(attachments.files[pasted.data.url], onePixelPngBytes);
    clipboard = (
      text: encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: ''),
      image: (name: null, bytes: onePixelPngBytes, extension: 'png'),
    );
    await _shortcut(tester, LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    expect(find.byType(ShapeElementView), findsNWidgets(2));
    expect(attachments.files, hasLength(1));
  });
}

// ---------- Test helpers ----------

Future<void> _openMenu(WidgetTester tester, Offset position) async {
  final click = await tester.startGesture(position, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
  await click.up();
  await tester.pumpAndSettle();
}

Future<void> _shortcut(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  TargetPlatform platform = TargetPlatform.linux,
}) async {
  final modifier = platform == TargetPlatform.macOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

List<ElementFixture> _models(WidgetTester tester) => <ElementFixture>[
  ...tester
      .widgetList<TextElementView>(find.byType(TextElementView))
      .map((widget) => canvasElement(tester, widget.data)),
  ...tester
      .widgetList<CodeElementView>(find.byType(CodeElementView))
      .map((widget) => canvasElement(tester, widget.data)),
  ...tester.widgetList<PenElementView>(find.byType(PenElementView)).map((widget) => canvasElement(tester, widget.data)),
  ...tester
      .widgetList<ArrowElementView>(find.byType(ArrowElementView))
      .map((widget) => canvasElement(tester, widget.data)),
  ...tester
      .widgetList<ShapeElementView>(find.byType(ShapeElementView))
      .map((widget) => canvasElement(tester, widget.data)),
  ...tester
      .widgetList<MediaElementView>(find.byType(MediaElementView))
      .map((widget) => canvasElement(tester, widget.data)),
];

void _expectOnlySelected(WidgetTester tester, Set<String> ids) {
  for (final model in _models(tester)) {
    expect(model.selected, ids.contains(model.data.id), reason: model.data.id);
  }
}

List<String> _types(Iterable<CanvasElementData> elements) => elements.map((element) => element.type).toList();

Rect _selectedBounds(WidgetTester tester) =>
    _models(tester)
        .where((model) => model.selected)
        .map((model) => model.canvasPosition & model.canvasSize)
        .reduce((bounds, next) => bounds.expandToInclude(next));

void _expectShifted(
  CanvasElementData source,
  CanvasElementData result,
  Offset delta,
) {
  expect(result.type, source.type);
  switch ((source, result)) {
    case (final TextElementData source, final TextElementData result):
      expect(result.position, source.position + delta);
      expect(result.markdown, source.markdown);
      expect(result.style.toJson(), source.style.toJson());
    case (final CodeElementData source, final CodeElementData result):
      expect(result.position, source.position + delta);
      expect(result.source, source.source);
      expect(result.language, source.language);
      expect(result.title, source.title);
      expect(result.showLineNumbers, source.showLineNumbers);
      expect(result.background, source.background);
    case (final PenElementData source, final PenElementData result):
      expect(result.position, source.position + delta);
      expect(result.toJson()['points'], source.toJson()['points']);
      expect(result.color, source.color);
      expect(result.width, source.width);
    case (final ShapeElementData source, final ShapeElementData result):
      expect(
        result.toJson(),
        source.copyWith(id: result.id, position: source.position + delta).toJson(),
      );
    case (final ArrowElementData source, final ArrowElementData result):
      expect(result.start, source.start + delta);
      expect(result.controls, source.controls.map((point) => point + delta).toList());
      expect(result.end, source.end + delta);
      expect(result.color, source.color);
      expect(result.strokeStyle, source.strokeStyle);
      expect(result.strokeWidth, source.strokeWidth);
    default:
      fail('Mismatched element types');
  }
}

// ---------- Fixtures ----------

final _document = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    TextElementData(
      id: 'text',
      position: const Offset(10, 20),
      width: 280,
      height: null,
      markdown: 'hello',
      style: const TextNodeStyle(
        fontFamily: 'ABeeZee',
        fontSize: 24,
        color: Color(0xff201C1A),
      ),
    ),
    CodeElementData(
      id: 'code',
      position: const Offset(40, 50),
      size: const Size(280, 240),
      language: CodeLanguage.dart,
      source: 'void main() {}',
      title: 'main.dart',
      showLineNumbers: true,
      background: BlockBackgroundKind.glass,
    ),
    PenElementData(
      id: 'pen',
      position: const Offset(70, 80),
      size: const Size(10, 10),
      hitSlop: 0,
      color: const Color(0xff000000),
      width: 1,
      points: const [PenPointData(Offset.zero, pressure: 0)],
    ),
    ArrowElementData(
      id: 'arrow',
      start: const Offset(100, 110),
      controls: const [Offset(110, 114), Offset(140, 90), Offset(170, 130)],
      end: const Offset(120, 110),
      color: const Color(0xff000000),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
    ),
  ],
);

final _emptyDocument = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [],
);

final ArrowElementData _boundArrow = _document.elements.whereType<ArrowElementData>().single.copyWith(
  startAttachment: const ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.right),
  endAttachment: const ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left),
);

final _menuDocument = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    for (final (id, x) in [('a', 300.0), ('b', 500.0)])
      ShapeElementData(
        autoArrange: false,
        id: id,
        kind: ShapeKind.rectangle,
        position: Offset(x, 300),
        size: const Size(80, 80),
        strokeColor: const Color(0xff000000),
        fillColor: const Color(0xffffffff),
        strokeWidth: 2,
        labelFontSize: 18,
        labelFontFamily: 'Unavailable Family',
        labelColor: const Color(0x802f6fde),
      ),
  ],
);

class _PausedImageWrite extends TestAttachmentStore {
  _PausedImageWrite({required this.failDeletes});

  final bool failDeletes;
  final started = Completer<void>();
  final release = Completer<void>();
  final finished = Completer<void>();

  @override
  Future<void> write(String path, Uint8List bytes) async {
    started.complete();
    await release.future;
    await super.write(path, bytes);
  }

  @override
  Future<void> delete(String path) async {
    try {
      if (failDeletes) throw StateError('delete failed');
      await super.delete(path);
    } finally {
      finished.complete();
    }
  }
}

class _FailSecondCopyWrite extends TestAttachmentStore {
  _FailSecondCopyWrite(super.initial);

  int writes = 0;

  @override
  Future<void> write(String path, Uint8List bytes) async {
    if (++writes == 2) throw StateError('copy failed');
    await super.write(path, bytes);
  }
}

class _TrackedAttachmentStore extends TestAttachmentStore {
  _TrackedAttachmentStore(super.initial);

  int reads = 0;

  @override
  Future<Uint8List?> readIfExists(String path) {
    reads++;
    return super.readIfExists(path);
  }
}

class _DropSession extends Fake with Diagnosticable implements DropSession {
  _DropSession(this.items);

  @override
  final List<DropItem> items;
}

class _DropItem extends Fake with Diagnosticable implements DropItem {
  _DropItem(this.formats);

  final Set<DataFormat> formats;

  @override
  bool canProvide(DataFormat format) => formats.contains(format);
}
