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
    final store = _TrackingAttachmentStore();
    for (final (bytes, extension) in [
      (onePixelPngBytes, 'svg'),
      (Uint8List(attachmentMaximumBytes + 1), 'png'),
      (Uint8List(3), 'jpg'),
    ]) {
      await expectLater(
        importCanvasImage(bytes, extension, store, canvasDirectory: '', isLive: () => true),
        throwsFormatException,
      );
    }
    expect(store.writes, 0);
  });

  test('image import removes an unpublished write when the target disappears', () async {
    final store = _TrackingAttachmentStore();
    final result = await importCanvasImage(
      onePixelPngBytes,
      'png',
      store,
      canvasDirectory: '',
      isLive: () => store.writes == 0,
    );
    expect(result, isNull);
    expect(store.writes, 1);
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
            final text = media ? null : _model('original');
            final image = media
                ? testMediaModel(
                    MediaElementData(id: 'media', position: Offset.zero, width: 200, url: 'original'),
                    store,
                  )
                : null;
            final reader = Completer<ClipboardReader>();
            final pending = media
                ? image!.paste(reader.future)
                : text!.paste(reader.future, store, canvasDirectory: '');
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
      final text = media ? null : _model('original');
      final image = media
          ? testMediaModel(MediaElementData(id: 'media', position: Offset.zero, width: 200, url: 'original'), store)
          : null;
      final reader = Completer<ClipboardReader>();
      final pending = media ? image!.paste(reader.future) : text!.paste(reader.future, store, canvasDirectory: '');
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
      final model = _model('before after')
        ..controller.selection = const TextSelection(
          baseOffset: 7,
          extentOffset: 12,
        );
      final bytes = onePixelPngBytes;

      await model.insertPastedImage(bytes, 'png', store, canvasDirectory: '');

      final path = store.files.keys.single;
      expect(attachmentPathPattern.hasMatch(path), isTrue);
      expect(store.files[path], bytes);
      expect(model.node.markdown, 'before ![pasted image]($path)');
      expect(model.node.markdown, isNot(contains('base64')));
    },
  );

  test('oversized and failed image writes leave markdown unchanged', () async {
    final model = _model('unchanged');

    await expectLater(
      model.insertPastedImage(
        Uint8List(attachmentMaximumBytes + 1),
        'png',
        TestAttachmentStore(),
        canvasDirectory: '',
      ),
      throwsFormatException,
    );
    expect(model.node.markdown, 'unchanged');

    await expectLater(
      model.insertPastedImage(
        onePixelPngBytes,
        'png',
        _FailingAttachmentStore(failWrites: true),
        canvasDirectory: '',
      ),
      throwsStateError,
    );
    expect(model.node.markdown, 'unchanged');
  });

  test('corrupt pasted images fail before writing or changing text and selection', () async {
    final store = _TrackingAttachmentStore();
    final model = _model('before after')..controller.selection = const TextSelection(baseOffset: 7, extentOffset: 12);
    addTearDown(model.dispose);
    final value = model.controller.value;
    final document = model.session.document;

    await expectLater(
      model.insertPastedImage(
        Uint8List.fromList([1, 2, 3]),
        'png',
        store,
        canvasDirectory: '',
      ),
      throwsFormatException,
    );

    expect(store.writes, 0);
    expect(store.files, isEmpty);
    expect(model.controller.value, value);
    expect(model.session.document, same(document));
  });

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

  test('attachment paths reject traversal and unsupported sources', () {
    for (final path in <String>[
      '../attachments/123.png',
      'attachments/not-a-uuid.png',
      'attachments/00000000-0000-4000-8000-000000000000.svg',
      'file:///attachments/00000000-0000-4000-8000-000000000000.png',
    ]) {
      expect(() => attachmentFileName(path), throwsFormatException);
    }
  });

  test('optional attachment reads return present bytes or null', () async {
    const path = 'attachments/00000000-0000-4000-8000-000000000000.png';
    final bytes = Uint8List.fromList(<int>[7, 8, 9]);
    final store = TestAttachmentStore()..files[path] = bytes;

    expect(await store.readIfExists(path), bytes);
    expect(
      await store.readIfExists(
        'attachments/11111111-1111-4111-8111-111111111111.png',
      ),
      isNull,
    );
  });
}

TextEditorResources _model(String markdown) => testTextModel(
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
);

// ---------- Test doubles ----------

class _TrackingAttachmentStore extends TestAttachmentStore {
  int writes = 0;

  @override
  Future<void> write(String path, Uint8List bytes) async {
    writes++;
    await super.write(path, bytes);
  }
}

class _FailingAttachmentStore extends TestAttachmentStore {
  _FailingAttachmentStore({required this.failWrites});

  final bool failWrites;

  @override
  Future<void> write(String path, Uint8List bytes) async {
    if (failWrites) throw StateError('write failed');
    await super.write(path, bytes);
  }
}

class _TextReader extends ClipboardReader {
  _TextReader(this.value) : super([]);

  final Future<String> value;
  final started = Completer<void>();

  @override
  bool canProvide(DataFormat format) => format == Formats.plainText;

  @override
  Future<T?> readValue<T extends Object>(ValueFormat<T> format) async {
    started.complete();
    return await value as T;
  }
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
