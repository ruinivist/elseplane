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
import 'package:elseplane/canvas/editor/elements/media/media_link_card.dart';
import 'package:elseplane/canvas/editor/elements/media/media_resources.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_tool_settings.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/foundation.dart' show Diagnosticable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../frame_fixture.dart';
import '../test_helpers.dart';
import 'elements/media/media_element_fixtures.dart';

// ---------- Tests ----------

void main() {
  for (final failed in [false, true]) {
    test('delayed frame Cut ${failed ? 'preserves contents on failure' : 'removes only captured elements'}', () async {
      final session = testSession(framedDocument)..setSelection(['frame']);
      final write = Completer<void>();
      final errors = <String>[];
      String? payload;
      final clipboard = _clipboard(
        session,
        onError: errors.add,
        writeClipboardText: (text) {
          payload = text;
          return write.future;
        },
      );
      final cut = clipboard.copy(null, cut: true);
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

  test('copies a frame once, remaps both arrow targets and drops external owners', () async {
    final session = testSession(framedDocument)..setSelection(['frame', 'title']);
    String? payload;
    final clipboard = _clipboard(
      session,
      writeClipboardText: (s) async {
        payload = s;
      },
      readClipboard: () async => (text: payload, file: null),
    );
    await clipboard.copy(null);
    expect(decodeCanvasClipboard(payload!)!.elements, framedDocument.elements);
    await clipboard.paste(null);
    final originals = framedDocument.elements.map((v) => v.id).toSet();
    final copies = session.document.elements.where((v) => !originals.contains(v.id)).toList();
    expect(copies, hasLength(4));
    expect(copies.any((v) => v.locked), isFalse);
    final f = copies.whereType<FrameElementData>().single;
    expect(f.id, isNot('frame'));
    expect(session.selectedIds, {f.id});
    expect(copies.whereType<FrameMemberData>().every((v) => v.frameId == f.id), isTrue);
    final arrow = copies.whereType<ArrowElementData>().single;
    expect(arrow.startAttachment!.targetId, copies.whereType<TextElementData>().single.id);
    expect(arrow.endAttachment!.targetId, copies.whereType<MediaElementData>().single.id);
    expect(session.document.outline, framedDocument.outline);
    session.setSelection(['title']);
    await clipboard.copy(null);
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
      clipboard = _clipboard(
        session,
        attachments: store,
        enabled: () => !blocked,
        editing: () => true,
        scale: () => zoom,
        mediaWidth: 200,
        onError: errors.add,
        canvasDirectory: 'Notes',
      );
    });

    test('mixed drops keep the filename, original PDF bytes and one undo step', () async {
      Pdfrx.cacheDirectoryPath = '.';
      final bytes = samplePdf();
      session.chooseTool(CanvasTool.pen);
      final pending = clipboard.dropMedia(
        [
          () async => image,
          () async => (name: 'Research.v2.PDF', bytes: bytes, extension: 'pdf'),
          () async => (name: 'Bad.pdf', bytes: onePixelPngBytes, extension: 'pdf'),
        ],
        point,
        attached: () => true,
      );
      expect(session.tool, CanvasTool.select);
      await pending;
      final blocks = session.document.elements.cast<MediaElementData>();
      expect(blocks, hasLength(2));
      expect(blocks.first.pdf, isNull);
      expect(blocks.last.pdf!.title, 'Research.v2');
      expect(blocks.last.position + const Offset(240, 320 - elementTitleHeight / 2), point + const Offset(12, 12));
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

  for (final cut in [false, true]) {
    test('${cut ? 'cut' : 'copy'} and paste do not transfer outline membership', () async {
      final document = CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          for (final (id, markdown) in [('a', 'Parent'), ('b', 'Child')])
            TextElementData(
              id: id,
              position: Offset.zero,
              size: const Size(200, 100),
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
      final session = testSession(document)..setSelection(['a']);
      final original = session.document;
      String? payload;
      final clipboard = _clipboard(
        session,
        boundsOf: (value) => (value as TextElementData).position & value.size,
        writeClipboardText: (text) async => payload = text,
        readClipboard: () async => (text: payload, file: null),
      );
      await clipboard.copy(null, cut: cut);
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
      final clipboard = _clipboard(
        session,
        boundsOf: (value) => switch (value) {
          final ArrowElementData arrow => arrow.bounds,
          final ShapeElementData shape => shape.position & shape.size,
          _ => throw ArgumentError('Unexpected element'),
        },
        resolveArrow: (_) => projected,
        writeClipboardText: (text) async => payload = text,
        readClipboard: () async => (text: payload, file: null),
      );
      session.setSelection([
        'arrow',
        ...['a', 'b'].take(targetCount),
      ]);
      await clipboard.copy(null);
      final captured = decodeCanvasClipboard(payload!)!.elements.first as ArrowElementData;
      expect(captured.start, projected.start);
      expect(captured.end, projected.end);
      expect(captured.startAttachment, targetCount >= 1 ? _boundArrow.startAttachment : null);
      expect(captured.endAttachment, targetCount >= 2 ? _boundArrow.endAttachment : null);

      const pointer = Offset(400, 300);
      final targets = _menuDocument.elements.cast<ShapeElementData>().take(targetCount).toList();
      final bounds = targets.fold(
        projected.bounds(_boundArrow.strokeWidth),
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

  for (final (defect, change) in <(String, void Function(Map<String, Object?>))>[
    ('a missing arrow target', (json) => (json['elements']! as List).add(_boundArrow.toJson())),
    ('an unsafe source folder', (json) => json['sourceDirectory'] = '../Source'),
    ('the previous version', (json) => json['version'] = canvasClipboardVersion - 1),
  ]) {
    test('pasting canvas data with $defect reports an error before attachment I/O', () async {
      const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
      final attachments = TestAttachmentStore({'Source/$path': onePixelPngBytes});
      final session = testSession(_emptyDocument);
      final errors = <String>[];
      final media = MediaElementData(id: 'b', position: Offset.zero, width: 280, url: path);
      final json = jsonDecode(encodeCanvasClipboard([media], sourceDirectory: 'Source')) as Map<String, Object?>;
      change(json);
      final clipboard = _clipboard(
        session,
        attachments: attachments,
        canvasDirectory: 'Destination',
        onError: errors.add,
        readClipboard: () async => (text: jsonEncode(json), file: null),
      );
      await clipboard.paste(null);
      expect(errors, ['Could not paste canvas elements']);
      expect(attachments.reads, isEmpty);
      expect(attachments.files.keys, ['Source/$path']);
      expect(session.document.elements, isEmpty);
    });
  }

  test('delayed Cut detaches surviving arrows at the removal-time position', () async {
    final session = testSession(_menuDocument.copyWith(elements: [_boundArrow, ..._menuDocument.elements]))
      ..setSelection(['a']);
    final write = Completer<void>();
    final clipboard = _clipboard(
      session,
      writeClipboardText: (_) => write.future,
      removeElements: (ids) {
        final target = session.element('a')! as ShapeElementData;
        session.remove(ids, resolvedEnds: {'arrow': (start: (target.position & target.size).centerRight, end: null)});
      },
    );
    final cut = clipboard.copy(null, cut: true);
    session.move(['a'], const Offset(40, 0));
    final beforeCut = session.document;
    write.complete();
    await cut;
    expect(session.element('a'), isNull);
    expect(session.element('arrow'), _boundArrow.copyWith(start: const Offset(420, 340), clearStartAttachment: true));
    session.undo();
    expect(session.document, beforeCut);
  });

  test('clipboard round-trips every element type, Auto setting and raw media source', () {
    final elements = [
      framedDocument.elements.first,
      _document.elements.first.copyWith(autoArrange: false),
      ..._document.elements.skip(1),
      ShapeElementData(
        id: 'shape',
        kind: ShapeKind.diamond,
        position: const Offset(30, 40),
        size: const Size(120, 80),
        strokeColor: const ExactColor(0xffdc3f3f),
        fillColor: const ExactColor(0xffffc936),
        strokeWidth: 4,
        text: 'Canvas label — 雪',
        labelFontSize: 24,
        labelFontFamily: 'Unavailable Family',
        labelColor: const ExactColor(0x80ff0000),
      ),
      for (final (index, url) in [
        '  example.com/article?x=1  ',
        'javascript:alert(1)',
        'https:///missing-host',
      ].indexed)
        MediaElementData(id: 'media-$index', position: Offset.zero, width: 480, url: url),
    ];
    final restored = decodeCanvasClipboard(encodeCanvasClipboard(elements, sourceDirectory: 'Projects/Map'))!;
    expect(restored.elements, elements);
    expect(restored.sourceDirectory, 'Projects/Map');
  });

  test('clipboard ignores ordinary text and rejects a truncated payload', () {
    final payload = encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: '');
    expect(decodeCanvasClipboard('ordinary clipboard text'), isNull);
    expect(() => decodeCanvasClipboard(payload.substring(0, payload.length - 1)), throwsFormatException);
  });

  for (final (defect, message, change) in <(String, String, void Function(Map<String, Object?>))>[
    ('no source directory', 'Malformed', (json) => json.remove('sourceDirectory')),
    ('the previous version', 'Malformed', (json) => json['version'] = canvasClipboardVersion - 1),
    ('an unknown key', 'Malformed', (json) => json['extra'] = true),
    ('no elements', 'must not be empty', (json) => json['elements'] = <Object>[]),
    for (final directory in _unsafeDirectories)
      ('source directory $directory', 'Invalid attachment path', (json) => json['sourceDirectory'] = directory),
  ]) {
    test('clipboard rejects a payload with $defect', () {
      final payload = encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: 'Projects/Map');
      final json = jsonDecode(payload) as Map<String, Object?>;
      change(json);
      expect(
        () => decodeCanvasClipboard(jsonEncode(json)),
        throwsA(isA<FormatException>().having((error) => error.message, 'message', contains(message))),
      );
    });
  }

  test('copying rejects an unsafe source directory', () {
    for (final directory in _unsafeDirectories) {
      expect(() => encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: directory), throwsFormatException);
    }
  });

  test('copy captures its source directory before the clipboard write', () async {
    final session = testSession(_menuDocument)..setSelection(['a']);
    final write = Completer<void>();
    String? payload;
    final clipboard = _clipboard(
      session,
      canvasDirectory: 'Before/Move',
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
        size: const Size(280, 120),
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
    final clipboard = _clipboard(
      session,
      attachments: attachments,
      canvasDirectory: 'Destination',
      invalidateAttachments: invalidations.add,
      readClipboard: () => read.future,
    );

    final paste = clipboard.paste(null);
    read.complete((
      text: encodeCanvasClipboard(elements, sourceDirectory: 'Source'),
      file: null,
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
    final clipboard = _clipboard(
      session,
      attachments: attachments,
      canvasDirectory: 'Destination',
      onError: errors.add,
      invalidateAttachments: invalidations.add,
      readClipboard: () async => (
        text: encodeCanvasClipboard(elements, sourceDirectory: 'Source'),
        file: null,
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
    final clipboard = _clipboard(
      session,
      attachments: attachments,
      canvasDirectory: 'Same',
      invalidateAttachments: (_) => invalidated = true,
      readClipboard: () async => (
        text: encodeCanvasClipboard([element], sourceDirectory: 'Same'),
        file: null,
      ),
    );

    await clipboard.paste(null);
    expect(session.document.elements, hasLength(1));
    expect(attachments.files, isEmpty);
    expect(invalidated, isFalse);
  });

  for (final cut in [false, true]) {
    test('${cut ? 'Cut' : 'Copy'} preserves stack order with reversed selection', () async {
      final session = testSession(_menuDocument)..setSelection(['b', 'a']);
      String? payload;
      final clipboard = _clipboard(
        session,
        writeClipboardText: (text) async => payload = text,
        readClipboard: () async => (text: payload, file: null),
      );

      await clipboard.copy(null, cut: cut);
      expect(decodeCanvasClipboard(payload!)!.elements.map((value) => value.id), ['a', 'b']);
      expect(session.document.elements, cut ? isEmpty : _menuDocument.elements);
      await clipboard.paste(null);
      final pasted = session.document.elements.skip(cut ? 0 : 2).toList();
      expect(pasted, hasLength(2));
      for (var index = 0; index < 2; index++) {
        _expectShifted(_menuDocument.elements[index], pasted[index], cut ? Offset.zero : const Offset(24, 24));
      }
    });
  }

  test('delayed Cut does not remove a target restored under the same ID', () async {
    final session = testSession(_menuDocument)..setSelection(['a']);
    final write = Completer<void>();
    final clipboard = _clipboard(
      session,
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
      readClipboard: () async => (text: clipboard, file: null),
      writeClipboardText: (text) async {
        if (failWrite) throw StateError('write failed');
        clipboard = text;
      },
    );
    for (final model in _models(tester).reversed) {
      model.setSelected(value: true);
    }
    await pressCommand(tester, LogicalKeyboardKey.keyC);
    expect(clipboard, isNotNull);

    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await pumpPastSave(tester);
    final copied = store.persisted!;
    final renderer = canvasController(tester);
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
    await pressCommand(tester, LogicalKeyboardKey.keyX);
    await tester.pump();
    expect(_models(tester), hasLength(8));
    expect(find.text('Could not cut canvas elements'), findsOneWidget);

    failWrite = false;
    await pressCommand(tester, LogicalKeyboardKey.keyX);
    await pumpPastSave(tester);
    expect(store.persisted!.elements, hasLength(4));

    await pressCommand(tester, LogicalKeyboardKey.keyV);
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

    await pressCommand(tester, LogicalKeyboardKey.keyV);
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
  });

  testWidgets('pastes at a moved pointer, then cascades until the payload changes', (tester) async {
    String? clipboard;
    await pumpCanvas(
      tester,
      TestLibraryStore(_document),
      readClipboard: () async => (text: clipboard, file: null),
      writeClipboardText: (text) async => clipboard = text,
    );
    await pressCommand(tester, LogicalKeyboardKey.keyA);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(const Offset(300, 400));
    await pressCommand(tester, LogicalKeyboardKey.keyC);

    const target = Offset(600, 400);
    await mouse.moveTo(target);
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    final controller = canvasController(tester);
    final targetOnCanvas = controller.offset + target / controller.scale;
    expect(_selectedBounds(tester).center, targetOnCanvas);

    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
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
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    expect(_selectedBounds(tester).center, targetOnCanvas);
    await mouse.removePointer();
  });

  for (final group in [false, true]) {
    for (final action in ['Copy', 'Cut', 'Delete']) {
      testWidgets('$action from menu acts on ${group ? 'group' : 'single'} selection, persists, and undoes once', (
        tester,
      ) async {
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
        await tester.tap(find.text(action));
        await tester.pump();
        expect(find.text('Arrange'), findsNothing);
        if (action != 'Delete') {
          expect(decodeCanvasClipboard(payload!)!.elements.map((element) => element.id), group ? ['a', 'b'] : ['a']);
          write.complete();
          await tester.pump();
        }
        await pumpPastSave(tester);
        final canvas = canvasController(tester);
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
        await pressCommand(tester, LogicalKeyboardKey.keyZ);
        expect(canvas.childOrder, ['a', 'b']);
        await pressCommand(tester, LogicalKeyboardKey.keyZ);
        expect(canvas.childOrder, ['a', 'b']);
      });
    }
  }

  testWidgets('first enabled menu items receive focus and Escape keeps the selection', (tester) async {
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
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(_models(tester), hasLength(2));
  });

  for (final emptyCanvas in [false, true]) {
    testWidgets(
      'delayed menu Paste centers at captured ${emptyCanvas ? 'empty canvas' : 'object'} location under zoom',
      (tester) async {
        final store = TestLibraryStore(_menuDocument);
        final read = Completer<CanvasClipboardSnapshot>();
        await pumpCanvas(tester, store, readClipboard: () => read.future);
        final canvas = canvasController(tester)..updateScalebyDelta(0.5, focalPoint: Offset.zero);
        await tester.pumpAndSettle();
        final first = _models(tester).first..setSelected(value: true);
        final position = emptyCanvas ? const Offset(600, 420) : canvas.getInfo('a').ssPosition + const Offset(5, 5);
        final target = canvas.offset + position / canvas.scale;
        await _openMenu(tester, position);
        expect(first.selected, !emptyCanvas);
        if (emptyCanvas) {
          expect(find.byType(MenuItemButton), findsOneWidget);
        }
        await tester.tap(find.text('Paste'));
        await tester.pump();
        expect(find.text('Paste'), findsNothing);
        final mouse = await tester.createGesture(pointer: 99, kind: PointerDeviceKind.mouse);
        await mouse.moveTo(const Offset(750, 550));
        canvas.updateScalebyDelta(0.25);
        await tester.pump();
        read.complete((text: encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: ''), file: null));
        await tester.pumpAndSettle();
        expect(_selectedBounds(tester).center, target);
        final pasted = _models(tester).where((model) => model.selected).toList();
        expect(pasted, hasLength(2));
        expect(pasted[1].canvasPosition - pasted[0].canvasPosition, const Offset(200, 0));
        expect(canvas.childOrder.skip(2), pasted.map((model) => model.data.id));
        await pumpPastSave(tester);
        expect(store.persisted!.elements, hasLength(4));
        await pressCommand(tester, LogicalKeyboardKey.keyZ);
        expect(canvas.childOrder, ['a', 'b']);
        await pressCommand(tester, LogicalKeyboardKey.keyZ);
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
      final canvas = canvasController(tester)..updateScalebyDelta(0.5, focalPoint: Offset.zero);
      await tester.pumpAndSettle();
      const position = Offset(400, 300);
      final target = canvas.offset + position / canvas.scale;
      await _openMenu(tester, position);
      // Image decoding needs real time, so start the paste outside fake async.
      await tester.runAsync(() async {
        tester
            .widget<MenuItemButton>(
              find.ancestor(of: find.text('Paste'), matching: find.byType(MenuItemButton)),
            )
            .onPressed!();
        canvas.updateScalebyDelta(0.5);
        read.complete((
          text: image ? 'ordinary text' : 'https://example.com/image.png',
          file: image ? (name: null, bytes: onePixelPngBytes, extension: 'png') : null,
        ));
      });
      await pumpUntil(tester, () => store.persisted?.elements.length == 1);
      final model = mediaBlock(tester);
      expect(model.data.aspectRatio, image ? 1 : isNull);
      // This URL never loads, so its block has already shrunk from the 4:3 box.
      final placedSize = image ? model.canvasSize : const Size(480, 360);
      expect((model.canvasPosition & placedSize).center, target);
      expect(model.selected, isTrue);
      await pumpPastSave(tester);
      expect(store.persisted!.elements, hasLength(1));
      await pressCommand(tester, LogicalKeyboardKey.keyZ);
      expect(canvas.childOrder, isEmpty);
    });
  }

  for (final key in [
    LogicalKeyboardKey.keyC,
    LogicalKeyboardKey.keyX,
    LogicalKeyboardKey.keyV,
    LogicalKeyboardKey.delete,
    LogicalKeyboardKey.backspace,
  ]) {
    for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
      testWidgets('$platform menu shortcut $key acts on selection and menu position', (tester) async {
        String? payload;
        await pumpCanvas(
          tester,
          TestLibraryStore(_menuDocument),
          platform: platform,
          writeClipboardText: (text) async => payload = text,
          readClipboard: () async => (
            text: encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: ''),
            file: null,
          ),
        );
        await _openMenu(tester, const Offset(310, 310));
        final deletes = key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace;
        if (deletes) {
          await tester.sendKeyEvent(key);
        } else {
          await pressCommand(tester, key, platform: platform);
        }
        await tester.pumpAndSettle();
        expect(find.text('Arrange'), findsNothing);
        if (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX) {
          expect(decodeCanvasClipboard(payload!)!.elements.single.id, 'a');
        }
        if (key == LogicalKeyboardKey.keyX || deletes) {
          expect(_models(tester).single.data.id, 'b');
        } else if (key == LogicalKeyboardKey.keyV) {
          expect(_selectedBounds(tester).center, const Offset(310, 310));
        } else {
          expect(_models(tester), hasLength(2));
        }
      });
    }
  }

  test('pasted text replaces the selection of a field, or goes at its end', () {
    final controller = TextEditingController(text: 'words');
    addTearDown(controller.dispose);
    pasteIntoField(controller, '!\n');
    expect(controller.value, const TextEditingValue(text: 'words!\n', selection: TextSelection.collapsed(offset: 7)));

    controller.value = const TextEditingValue(
      text: 'words',
      selection: TextSelection(baseOffset: 3, extentOffset: 1),
      composing: TextRange(start: 0, end: 5),
    );
    pasteIntoField(controller, 'a\nb', singleLine: true);
    expect(controller.value, const TextEditingValue(text: 'wabds', selection: TextSelection.collapsed(offset: 3)));
  });

  testWidgets('oversized image clipboard read reports its failure', (tester) async {
    final read = Completer<CanvasClipboardSnapshot>();
    final store = TestLibraryStore(_menuDocument);
    final attachments = TestAttachmentStore();
    await pumpCanvas(tester, store, attachmentStore: attachments, readClipboard: () => read.future);
    _models(tester).first.setSelected(value: true);
    await pressCommand(tester, LogicalKeyboardKey.keyV);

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
    _expectOnlySelected(tester, {});
    expect(attachments.files, isEmpty);
    await pumpPastSave(tester);
    expect(store.persisted, isNull);

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(
      _models(tester).map((model) => model.data.toJson()),
      _menuDocument.elements.map((data) => data.toJson()),
    );
    _expectOnlySelected(tester, {});
    await pumpPastSave(tester);
    expect(store.persisted, isNull);
  });

  for (final fail in [false, true]) {
    test(
      'paste from pen ${fail ? 'leaves Select empty on error' : 'selects the result, and Undo removes it and keeps Select'}',
      () async {
        final session = testSession(_menuDocument)..chooseTool(CanvasTool.pen);
        final errors = <String>[];
        final read = Completer<CanvasClipboardSnapshot>();
        final clipboard = _clipboard(session, onError: errors.add, readClipboard: () => read.future);

        final paste = clipboard.paste(null);
        expect(session.tool, CanvasTool.select);
        expect(session.selectedIds, isEmpty);
        if (fail) {
          read.completeError(StateError('denied'));
        } else {
          read.complete((
            text: encodeCanvasClipboard([_menuDocument.elements.first], sourceDirectory: ''),
            file: null,
          ));
        }
        await paste;

        expect(session.tool, CanvasTool.select);
        if (fail) {
          expect(errors, ['Could not paste canvas elements']);
          expect(session.document.elements, hasLength(2));
          expect(session.selectedIds, isEmpty);
        } else {
          expect(errors, isEmpty);
          expect(session.document.elements, hasLength(3));
          expect(session.selectedIds, {session.document.elements.last.id});
          session.undo();
          expect(session.document.elements, hasLength(2));
          expect(session.tool, CanvasTool.select);
        }
      },
    );
  }

  for (final (name, change, check)
      in <
        (
          String,
          void Function(EditorSession, void Function(bool)),
          void Function(EditorSession),
        )
      >[
        (
          'a new selection',
          (session, _) => session.setSelection(['b']),
          (session) => expect(session.selectedIds, {'b'}),
        ),
        (
          'typing',
          (session, _) => session.editField((id: 't', field: EditorField.markdown)),
          (session) => expect(session.editing, (id: 't', field: EditorField.markdown)),
        ),
        (
          'another tool',
          (session, _) => session
            ..chooseTool(CanvasTool.pen)
            ..insert([_menuDocument.elements.first.copyWith(id: 'drawn')]),
          (session) {
            expect(session.tool, CanvasTool.pen);
            expect(session.element('drawn'), isNotNull);
            expect(session.selectedIds, isEmpty);
          },
        ),
        (
          'a press',
          (_, setPressing) => setPressing(true),
          (session) {
            expect(session.tool, CanvasTool.select);
            expect(session.selectedIds, isEmpty);
          },
        ),
      ]) {
    test('a paste that lands during $name is added unselected and changes nothing else', () async {
      final text = TextElementData(
        id: 't',
        position: Offset.zero,
        size: const Size(200, 100),
        markdown: 'Text',
        style: const TextNodeStyle(fontFamily: 'Inter'),
      );
      final session = testSession(_menuDocument.copyWith(elements: [..._menuDocument.elements, text]))
        ..setSelection(['a']);
      final read = Completer<CanvasClipboardSnapshot>();
      var pressing = false;
      final clipboard = _clipboard(session, pressing: () => pressing, readClipboard: () => read.future);

      final paste = clipboard.paste(null);
      expect(session.selectedIds, isEmpty);
      change(session, (value) => pressing = value);
      final countBefore = session.document.elements.length;
      read.complete((text: encodeCanvasClipboard([_menuDocument.elements.first], sourceDirectory: ''), file: null));
      await paste;

      expect(session.document.elements, hasLength(countBefore + 1));
      check(session);
    });
  }

  testWidgets('a slow paste landing under an open object menu keeps its targets', (tester) async {
    final read = Completer<CanvasClipboardSnapshot>();
    await pumpCanvas(tester, TestLibraryStore(_menuDocument), readClipboard: () => read.future);
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await _openMenu(tester, const Offset(310, 310));
    read.complete((text: encodeCanvasClipboard([_menuDocument.elements.last], sourceDirectory: ''), file: null));
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
    final session = canvasSession(tester);
    expect(session.selectedIds, {'a'});
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(session.element('a'), isNull);
    expect(session.element('b'), isNotNull);
    expect(session.document.elements, hasLength(2));
  });

  testWidgets('a paste landing during an Alt-drag is not selected', (tester) async {
    final read = Completer<CanvasClipboardSnapshot>();
    await pumpCanvas(tester, TestLibraryStore(_menuDocument), readClipboard: () => read.future);
    final session = canvasSession(tester);
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    final drag = await tester.startGesture(const Offset(310, 310), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(40, 30));
    await tester.pump();
    expect(session.document.elements, hasLength(3), reason: 'the drag made a copy');
    read.complete((text: encodeCanvasClipboard([_menuDocument.elements.last], sourceDirectory: ''), file: null));
    await tester.pumpAndSettle();
    expect(session.document.elements, hasLength(4));
    expect(session.selectedIds, isEmpty);
    await drag.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await pumpPastSave(tester);
  });

  testWidgets('a pasted link card opens on its first click', (tester) async {
    const url = 'https://example.com';
    final launcher = installUrlLauncher();
    await pumpCanvas(tester, TestLibraryStore(_emptyDocument), readClipboard: () async => (text: url, file: null));
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    expect(mediaBlock(tester).selected, isTrue);
    await tester.tap(find.byType(MediaLinkCard), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(launcher.launched, [url]);
  });

  testWidgets('Select All preserves pending Cut when every object is already selected', (tester) async {
    final write = Completer<void>();
    final store = TestLibraryStore(_menuDocument);
    await pumpCanvas(tester, store, writeClipboardText: (_) => write.future);
    await pressCommand(tester, LogicalKeyboardKey.keyA);
    await pressCommand(tester, LogicalKeyboardKey.keyX);
    await pressCommand(tester, LogicalKeyboardKey.keyA);
    write.complete();
    await tester.pumpAndSettle();
    await pumpPastSave(tester);
    expect(_models(tester), isEmpty);
    expect(store.persisted!.elements, isEmpty);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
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
      read.complete((text: encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: ''), file: null));
      write.complete();
      await tester.pumpAndSettle();
      expect(canvasController(tester).childOrder, ['a', 'b']);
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
          readClipboard: () async => (text: null, file: (name: null, bytes: onePixelPngBytes, extension: 'png')),
        );
        await tester.runAsync(() async {
          await pressCommand(tester, LogicalKeyboardKey.keyV);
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
        size: const Size(180, 100),
        autoArrange: false,
        rotation: 0.1,
        style: const TextNodeStyle(fontFamily: defaultFontFamily, background: BlockBackgroundKind.glass),
        markdown: '~~~~py\nx\n```\n\n~~~~',
      );
      final b = a.copyWith(
        id: 'b',
        position: const Offset(470, 150),
        size: const Size(340, 280),
        markdown: ' **literal** ',
      );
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
      const point = Offset(210, 200);
      Future<void> convert(String to, String from) async {
        session.setSelection(['a']);
        await tester.pumpAndSettle();
        expect(find.byType(from == 'text' ? TextToolSettings : CodeToolSettings), findsOneWidget);
        expect(find.text('Convert to code'), findsNothing);
        expect(find.text('Convert to text'), findsNothing);
        session.setSelection(ids);
        await _openMenu(tester, point);
        expect(find.text('Convert to $from'), findsNothing);
        await tester.tap(find.text('Convert to $to'));
        await tester.pumpAndSettle();
        expect(session.selectedIds, ids);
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
        expect(raw.size, b.size);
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
      expect(text.size, code.size);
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
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    final drag = await tester.startGesture(const Offset(340, 340), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, -100));
    await tester.pump();
    final moved = shape.copyWith(position: const Offset(300, 200));
    expect(session.element('a'), moved);
    read.complete((text: 'pasted', file: null));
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
        readClipboard: () async => (text: '~~~js\nx\n~~~', file: null),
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

  for (final (kind, source, expectBlock) in <(String, String, void Function(CanvasElementData))>[
    (
      'Code',
      '~~~ts\n  x\n~~~',
      (data) {
        final block = data as CodeElementData;
        expect(block.size, const Size(384, 284));
        expect(block.background, BlockBackgroundKind.glass);
        expect(block.language, CodeLanguage.typescript);
        expect(block.source, '  x');
        expect(block.showLineNumbers, isTrue);
        expect(block.title, isEmpty);
      },
    ),
    (
      'Markdown',
      '  # Heading\n\n**body**  \n',
      (data) {
        final block = data as TextElementData;
        expect(block.markdown, '  # Heading\n\n**body**  \n');
        expect(block.size, const Size(textNodeDefaultWidth, textNodeDefaultHeight));
        expect(block.style.fontFamily, defaultFontFamily);
        expect(block.style.color, defaultCanvasColor);
        expect(block.style.background, BlockBackgroundKind.glass);
      },
    ),
  ]) {
    testWidgets('menu Paste captures position and background for one $kind block without editing it', (tester) async {
      final store = TestLibraryStore(_emptyDocument);
      final read = Completer<CanvasClipboardSnapshot>();
      await pumpCanvas(tester, store, readClipboard: () => read.future, surfaceStyle: SurfaceStyle.glass);
      final canvas = canvasController(tester)..updateScalebyDelta(1, focalPoint: Offset.zero);
      await tester.pumpAndSettle();
      const position = Offset(320, 240);
      final target = canvas.offset + position / canvas.scale;
      await _openMenu(tester, position);
      await tester.tap(find.text('Paste'));
      await tester.pump();
      canvas.updateScalebyDelta(-0.5, focalPoint: Offset.zero);
      await pumpCanvas(tester, store, readClipboard: () => read.future);
      await tester.pumpAndSettle();
      read.complete((text: source, file: null));
      await tester.pumpAndSettle();
      final model = _models(tester).single;
      final block = model.data;
      expectBlock(block);
      expect((model.canvasPosition & model.canvasSize).center, target);
      expect(model.selected, isTrue);
      expect(model.session.editing, isNull);
      model.session.undo();
      expect(model.session.document.elements, isEmpty);
      model.session.redo();
      expect(model.session.document.elements, [block]);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('blank clipboard text preserves undo and malformed canvas data reports an error', (tester) async {
    var text = 'ordinary text';
    await pumpCanvas(tester, TestLibraryStore(_emptyDocument), readClipboard: () async => (text: text, file: null));
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    final model = _models(tester).single;
    expect((model.data as TextElementData).style.background, BlockBackgroundKind.card);
    text = ' \n\t ';
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    expect(model.session.document.elements.single.id, model.id);
    expect(find.text('Could not paste canvas elements'), findsNothing);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.session.document.elements, isEmpty);

    text = '{"format":"elseplane-canvas-clipboard",';
    await pressCommand(tester, LogicalKeyboardKey.keyV);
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
      await pressCommand(tester, LogicalKeyboardKey.keyV);
      await replaceTestEditor(tester, _emptyDocument);
      await tester.pumpAndSettle();
      expect(original.isLive, isFalse);
      read.complete((text: source, file: null));
      await tester.pumpAndSettle();
      expect(original.document.elements, hasLength(2));
      expect(_models(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
  for (final (kind, source, expected) in [
    ('a bare address as a link', _bareAddress, isA<MediaElementData>().having((data) => data.url, 'url', _bareAddress)),
    (
      'an HTTP address as a link',
      'http://user:secret@example.com/articles/design',
      isA<MediaElementData>().having((data) => data.url, 'url', 'http://user:secret@example.com/articles/design'),
    ),
    (
      'a fenced address as code',
      '~~~js\nhttps://example.com\n~~~',
      isA<CodeElementData>()
          .having((data) => data.language, 'language', CodeLanguage.javascript)
          .having((data) => data.source, 'source', 'https://example.com'),
    ),
    (
      'an unsupported scheme as text',
      'javascript:alert(1)',
      isA<TextElementData>().having((data) => data.markdown, 'markdown', 'javascript:alert(1)'),
    ),
  ]) {
    testWidgets('canvas Paste adds $kind', (tester) async {
      final store = TestLibraryStore(_emptyDocument);
      await pumpCanvas(tester, store, readClipboard: () async => (text: source, file: null));
      await pressCommand(tester, LogicalKeyboardKey.keyV);
      await pumpPastSave(tester);
      expect(store.persisted!.elements, [expected]);
    });
  }

  testWidgets('canvas Paste prefers canvas data over an image, and an image over a link', (tester) async {
    final attachments = TestAttachmentStore();
    var text = 'https://example.com/ignored.png';
    await pumpCanvas(
      tester,
      TestLibraryStore(_emptyDocument),
      attachmentStore: attachments,
      readClipboard: () async => (text: text, file: (name: null, bytes: onePixelPngBytes, extension: 'png')),
    );
    // Image decoding needs real time, so start the paste outside fake async.
    await tester.runAsync(() => pressCommand(tester, LogicalKeyboardKey.keyV));
    await pumpUntil(tester, () => find.byType(MediaElementView).evaluate().isNotEmpty);
    final url = mediaBlock(tester).data.url;
    expect(url, matches(attachmentPathPattern));
    expect(attachments.files, {url: onePixelPngBytes});

    text = encodeCanvasClipboard(_menuDocument.elements, sourceDirectory: '');
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    expect(find.byType(ShapeElementView), findsNWidgets(2));
    expect(attachments.files, hasLength(1));
  });

  test('readCanvasClipboard prefers image over PDF and skips PDF when disabled', () async {
    final requested = <FileFormat>[];
    final pdf = (bytes: samplePdf(), extension: 'pdf', name: 'doc.pdf');
    final image = (bytes: onePixelPngBytes, extension: 'png', name: 'pic.png');
    final withBoth = _FakeClipboardReader(
      files: {Formats.pdf: pdf, Formats.png: image},
      text: 'hello',
      onReadFile: requested.add,
    );
    final snapshot = await readCanvasClipboard(withBoth, pdf: true);
    expect(snapshot.file, image);
    expect(snapshot.text, 'hello');
    expect(requested, [Formats.png]);

    requested.clear();
    final pdfAndText = _FakeClipboardReader(
      files: {Formats.pdf: pdf},
      text: 'keep me',
      failPdf: true,
      onReadFile: requested.add,
    );
    final textOnly = await readCanvasClipboard(pdfAndText, pdf: false);
    expect(textOnly, (text: 'keep me', file: null));
    expect(requested, isEmpty);

    requested.clear();
    final pdfOnly = _FakeClipboardReader(
      files: {Formats.pdf: pdf},
      text: 'ignored',
      onReadFile: requested.add,
    );
    final pastedPdf = await readCanvasClipboard(pdfOnly, pdf: true);
    expect(pastedPdf.file, pdf);
    expect(requested, [Formats.pdf]);
  });

  for (final (drop, inside) in [
    (false, true),
    (false, false),
    (true, true),
    (true, false),
  ]) {
    test('${drop ? 'drop' : 'paste'} centers a PDF with its title and joins by body center (inside=$inside)', () async {
      Pdfrx.cacheDirectoryPath = '.';
      final bytes = samplePdf();
      const targetFrame = FrameElementData(
        id: 'f',
        position: Offset.zero,
        size: Size(700, 300),
        color: defaultCanvasColor,
      );
      final session = testSession(_emptyDocument.copyWith(elements: [targetFrame]));
      final store = TestAttachmentStore();
      final errors = <String>[];
      final pdfFile = (name: 'Notes.pdf', bytes: bytes, extension: 'pdf');
      final clipboard = _clipboard(
        session,
        attachments: store,
        onError: errors.add,
        readClipboard: () async => (text: null, file: pdfFile),
      );
      final point = Offset(350, inside ? 282 : 284);
      if (drop) {
        await clipboard.dropMedia([() async => pdfFile], point, attached: () => true);
      } else {
        await clipboard.paste(null, position: point);
      }
      final pdf = session.document.elements.whereType<MediaElementData>().single;
      final bounds = elementBounds(pdf, codeTitleHeight: elementTitleHeight, mediaSize: mediaBlockSize(pdf));
      expect(bounds.center, point);
      expect(pdfDefaultSize.center(pdf.position).dy, inside ? 299 : 301);
      expect(pdf.frameId, inside ? 'f' : null);
      expect(errors, isEmpty);
      session.undo();
      expect(session.document.elements, [targetFrame]);
    });
  }

  test('invalid canvas PDF paste reports an error without adding a block', () async {
    Pdfrx.cacheDirectoryPath = '.';
    final session = testSession(_emptyDocument);
    final store = TestAttachmentStore();
    final errors = <String>[];
    final clipboard = _clipboard(
      session,
      attachments: store,
      onError: errors.add,
      readClipboard: () async => (text: null, file: (name: 'bad.pdf', bytes: onePixelPngBytes, extension: 'pdf')),
    );
    await clipboard.paste(null, position: const Offset(200, 200));
    expect(errors, ['Could not paste canvas elements']);
    expect(session.document.elements, isEmpty);
    expect(store.files, isEmpty);
  });
}

// ---------- Test helpers ----------

/// Builds a clipboard for an unblocked canvas at 1x zoom with no pointer over it.
/// Any reported error fails the test unless it passes its own [onError].
CanvasClipboard _clipboard(
  EditorSession session, {
  AttachmentStore? attachments,
  String canvasDirectory = '',
  bool Function()? enabled,
  bool Function()? editing,
  bool Function()? pressing,
  double Function()? scale,
  Rect Function(CanvasElementData)? boundsOf,
  double mediaWidth = 100,
  void Function(String)? onError,
  void Function(Set<String>)? invalidateAttachments,
  Future<CanvasClipboardSnapshot> Function()? readClipboard,
  Future<void> Function(String)? writeClipboardText,
  ArrowGeometry Function(ArrowElementData)? resolveArrow,
  void Function(Iterable<String>)? removeElements,
}) => CanvasClipboard(
  session: session,
  attachments: attachments ?? TestAttachmentStore(),
  canvasDirectory: canvasDirectory,
  enabled: enabled ?? () => true,
  editing: editing ?? () => false,
  pressing: pressing ?? () => false,
  pointerPosition: () => null,
  scale: scale ?? () => 1,
  screenToCanvas: (position) => position,
  viewportSize: () => const Size(800, 600),
  boundsOf:
      boundsOf ??
      (value) => elementBounds(
        value,
        codeTitleHeight: elementTitleHeight,
        mediaSize: value is MediaElementData ? mediaBlockSize(value) : Size.zero,
      ),
  mediaWidth: mediaWidth,
  onError: onError ?? fail,
  invalidateAttachments: invalidateAttachments,
  readClipboard: readClipboard,
  writeClipboardText: writeClipboardText,
  resolveArrow: resolveArrow,
  removeElements: removeElements,
);

Future<void> _openMenu(WidgetTester tester, Offset position) async {
  final click = await tester.startGesture(position, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
  await click.up();
  await tester.pumpAndSettle();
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

const _bareAddress = '  example.com:8080/articles/design?source=paste#part  ';

const _unsafeDirectories = ['/absolute', 'Projects/../Map', 'Projects//Map'];

final _document = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    TextElementData(
      id: 'text',
      position: const Offset(10, 20),
      size: const Size(280, 120),
      markdown: 'hello',
      style: const TextNodeStyle(
        fontFamily: 'ABeeZee',
        fontSize: 24,
        color: ExactColor(0xff201C1A),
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
      color: const ExactColor(0xff000000),
      width: 1,
      points: const [PenPointData(Offset.zero, pressure: 0)],
    ),
    ArrowElementData(
      id: 'arrow',
      start: const Offset(100, 110),
      controls: const [Offset(110, 114), Offset(140, 90), Offset(170, 130)],
      end: const Offset(120, 110),
      color: const ExactColor(0xff000000),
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
        strokeColor: const ExactColor(0xff000000),
        fillColor: const ExactColor(0xffffffff),
        strokeWidth: 2,
        labelFontSize: 18,
        labelFontFamily: 'Unavailable Family',
        labelColor: const ExactColor(0x802f6fde),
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

  @override
  Future<void> write(String path, Uint8List bytes) async {
    if (writes.isNotEmpty) throw StateError('copy failed');
    await super.write(path, bytes);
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

class _FakeClipboardReader extends Fake implements ClipboardReader {
  _FakeClipboardReader({required this.files, this.text, this.failPdf = false, this.onReadFile});

  final Map<FileFormat, MediaFile> files;
  final String? text;
  final bool failPdf;
  final ValueChanged<FileFormat>? onReadFile;

  @override
  List<DataFormat> getFormats(List<DataFormat> formats) => [
    for (final format in files.keys)
      if (formats.contains(format)) format,
  ];

  @override
  ReadProgress? getFile(
    FileFormat? format,
    void Function(DataReaderFile) onFile, {
    ValueChanged<Object>? onError,
    bool allowVirtualFiles = true,
    bool synthesizeFilesFromURIs = true,
  }) {
    onReadFile?.call(format!);
    if (failPdf && format == Formats.pdf) {
      onError?.call(const FormatException('File exceeds 10 MiB'));
    } else {
      onFile(_FakeDataReaderFile(files[format]!));
    }
    return _FakeReadProgress();
  }

  @override
  bool canProvide(DataFormat format) => format == Formats.plainText && text != null;

  @override
  Future<T?> readValue<T extends Object>(ValueFormat<T> format) async =>
      identical(format, Formats.plainText) ? text as T? : null;
}

class _FakeReadProgress extends Fake implements ReadProgress;

class _FakeDataReaderFile extends Fake implements DataReaderFile {
  _FakeDataReaderFile(this.file);

  final MediaFile file;

  @override
  int? get fileSize => file.bytes.length;

  @override
  String? get fileName => file.name;

  @override
  Future<Uint8List> readAll() async => file.bytes;
}
