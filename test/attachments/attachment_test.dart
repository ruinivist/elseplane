// Verifies attachment storage behavior and text-image integration.
// Exercises attachment implementations through editor-facing contracts.

import 'dart:async';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_clipboard/super_clipboard.dart';

import '../canvas/test_helpers.dart';

// ---------- Tests ----------

void main() {
  test('image import normalizes JPEG and writes under the captured directory', () async {
    final store = TestAttachmentStore();
    final image = await importCanvasImage(
      onePixelPngBytes,
      'JPEG',
      store,
      canvasDirectory: 'Notes',
      isLive: () => true,
    );
    expect(image!.size, const Size(1, 1));
    expect(image.reference, endsWith('.jpg'));
    expect(store.files, {'Notes/${image.reference}': onePixelPngBytes});
  });

  test('image import rejects unsupported, oversized and corrupt images before writing', () async {
    final store = TestAttachmentStore();
    for (final (bytes, extension) in [
      (onePixelPngBytes, 'svg'),
      (_oversizedPng, 'png'),
      (Uint8List(3), 'jpg'),
    ]) {
      await expectLater(
        importCanvasImage(bytes, extension, store, canvasDirectory: '', isLive: () => true),
        throwsFormatException,
      );
    }
    expect(store.writes, isEmpty);
  });

  test('image import removes an unpublished write when the target disappears', () async {
    final store = TestAttachmentStore();
    final result = await importCanvasImage(
      onePixelPngBytes,
      'png',
      store,
      canvasDirectory: '',
      isLive: () => store.writes.isEmpty,
    );
    expect(result, isNull);
    expect(store.writes, hasLength(1));
    expect(store.files, isEmpty);
  });

  for (final failDelete in [false, true]) {
    test('image import preserves the write error during cleanup (delete failure $failDelete)', () async {
      final store = _PartialWriteStore(failDelete);
      await expectLater(
        importCanvasImage(onePixelPngBytes, 'png', store, canvasDirectory: '', isLive: () => true),
        throwsA(same(store.error)),
      );
      expect(store.deleted, isTrue);
      if (!failDelete) expect(store.files, isEmpty);
    });
  }

  for (final media in [false, true]) {
    for (final failure in [false, true]) {
      for (final dispose in [false, true]) {
        test(
          '${media ? 'media' : 'text'} ignores delayed reader ${failure ? 'failure' : 'text'} after ${dispose ? 'disposal' : 'removal'}',
          () async {
            final store = TestAttachmentStore();
            final text = media ? null : _model('original', store);
            final image = media
                ? testMediaModel(
                    MediaElementData(id: 'media', position: Offset.zero, width: 200, url: 'original'),
                    store,
                  )
                : null;
            final reader = Completer<ClipboardReader>();
            final pending = media ? image!.paste(reader.future) : text!.paste(reader.future, canvasDirectory: '');
            if (dispose) {
              (text ?? image!).dispose();
            } else if (media) {
              image!.session.remove([image.data.id]);
            } else {
              text!.session.remove([text.data.id]);
            }
            if (failure) {
              reader.completeError(StateError('clipboard failed'));
            } else {
              reader.complete(_TextReader(Future.value('late')));
            }
            await pending;
            expect(media ? image!.data.url : text!.data.markdown, 'original');
            expect(store.files, isEmpty);
            if (!dispose) (text ?? image!).dispose();
          },
        );
      }
    }

    test('${media ? 'media' : 'text'} current reader failure still reports', () async {
      final store = TestAttachmentStore();
      final text = media ? null : _model('original', store);
      final image = media
          ? testMediaModel(MediaElementData(id: 'media', position: Offset.zero, width: 200, url: 'original'), store)
          : null;
      final reader = Completer<ClipboardReader>();
      final pending = media ? image!.paste(reader.future) : text!.paste(reader.future, canvasDirectory: '');
      final check = expectLater(pending, throwsStateError);
      reader.completeError(StateError('clipboard failed'));
      await check;
      (text ?? image!).dispose();
    });
  }

  test(
    'pasted image is committed before its short reference is inserted',
    () async {
      final store = TestAttachmentStore();
      final model = _model('before after', store)
        ..controller.selection = const TextSelection(
          baseOffset: 7,
          extentOffset: 12,
        );
      final bytes = onePixelPngBytes;

      await model.insertPastedImage(bytes, 'png', canvasDirectory: '');

      final path = store.files.keys.single;
      expect(attachmentPathPattern.hasMatch(path), isTrue);
      expect(store.files[path], bytes);
      expect(model.node.markdown, 'before ![pasted image]($path)');
      expect(model.node.markdown, isNot(contains('base64')));
    },
  );

  for (final (name, bytes, failWrites, error) in [
    ('oversized', _oversizedPng, false, isFormatException),
    ('corrupt', Uint8List.fromList([1, 2, 3]), false, isFormatException),
    ('unwritable', onePixelPngBytes, true, isStateError),
  ]) {
    test('$name pasted image leaves no file and keeps the text and selection', () async {
      final store = TestAttachmentStore()..failWrite = (_) => failWrites;
      final model = _model('before after', store)
        ..controller.selection = const TextSelection(baseOffset: 7, extentOffset: 12);
      addTearDown(model.dispose);
      final value = model.controller.value;
      final document = model.session.document;

      await expectLater(model.insertPastedImage(bytes, 'png', canvasDirectory: ''), throwsA(error));

      expect(store.writes, hasLength(failWrites ? 1 : 0));
      expect(store.files, isEmpty);
      expect(model.controller.value, value);
      expect(model.session.document, same(document));
    });
  }

  test('plain text paste replaces the current selection', () {
    final model = _model('before after')
      ..controller.selection = const TextSelection(
        baseOffset: 7,
        extentOffset: 12,
      )
      ..insertPastedText('text');

    expect(model.node.markdown, 'before text');
    expect(
      model.controller.selection,
      const TextSelection.collapsed(offset: 11),
    );
  });
}

/// Decodes as an image, so only the size limit can reject it.
final _oversizedPng = Uint8List(attachmentMaximumBytes + 1)..setAll(0, onePixelPngBytes);

TextEditorResources _model(String markdown, [AttachmentStore? store]) => testTextModel(
  TextElementData(
    id: 'text',
    position: Offset.zero,
    width: 420,
    height: null,
    markdown: markdown,
    style: const TextNodeStyle(
      fontFamily: 'Inter',
      color: Color(0xff201C1A),
    ),
  ),
  attachmentStore: store,
);

// ---------- Test doubles ----------

class _TextReader extends ClipboardReader {
  _TextReader(this.value) : super([]);

  final Future<String> value;

  @override
  bool canProvide(DataFormat format) => format == Formats.plainText;

  @override
  Future<T?> readValue<T extends Object>(ValueFormat<T> format) async => await value as T;
}

class _PartialWriteStore extends TestAttachmentStore {
  _PartialWriteStore(this.failDelete);

  final bool failDelete;
  final error = StateError('write failed');
  bool deleted = false;

  @override
  Future<void> write(String path, Uint8List bytes) async {
    await super.write(path, bytes);
    throw error;
  }

  @override
  Future<void> delete(String path) async {
    deleted = true;
    if (failDelete) throw StateError('delete failed');
    await super.delete(path);
  }
}
