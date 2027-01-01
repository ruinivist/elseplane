@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachment_store_web.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:web/web.dart' as web;

import '../canvas/test_helpers.dart' show onePixelPngBytes;
import '../support/dom_matchers.dart';

void main() {
  const reference = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';

  /// The browser's real storage, emptied before and after the test.
  Future<web.FileSystemDirectoryHandle> emptyRoot() async {
    final root = await web.window.navigator.storage.getDirectory().toDart;
    Future<void> clear() async {
      try {
        await root.removeEntry('attachments', web.FileSystemRemoveOptions(recursive: true)).toDart;
      } on Object catch (error) {
        if (!error.isA<web.DOMException>() || (error as web.DOMException).name != 'NotFoundError') rethrow;
      }
    }

    await clear();
    addTearDown(clear);
    return root;
  }

  test('pictures and PDFs survive reopening', () async {
    await emptyRoot();
    final pdf = reference.replaceFirst('.png', '.pdf');
    final pdfBytes = Uint8List.fromList([37, 80, 68, 70]);
    await PlatformAttachmentStore().write(reference, onePixelPngBytes);
    await PlatformAttachmentStore().write(pdf, pdfBytes);
    final reopened = PlatformAttachmentStore();
    expect(await reopened.readIfExists(reference), onePixelPngBytes);
    expect(await reopened.readIfExists(pdf), pdfBytes);
  });

  test('two windows that store different files under one reference keep both', () async {
    await emptyRoot();
    Uint8List bytes(int value) => Uint8List.fromList(List.filled(100000, value));
    for (var round = 1; round < 20; round += 2) {
      final reference = 'attachments/${const Uuid().v4()}.png';
      final (first, second) = (Attachments(PlatformAttachmentStore()), Attachments(PlatformAttachmentStore()));
      final (a, b) = await (first.adopt(reference, bytes(round)), second.adopt(reference, bytes(round + 1))).wait;
      expect({a, b}, hasLength(2));
      expect(await second.read(a), bytes(round));
      expect(await first.read(b), bytes(round + 1));
    }
  });

  test('a failed action gives the lock back and reports its error', () async {
    final store = PlatformAttachmentStore();
    final failed = store.withLock<void>(reference, () async => throw StateError('failed'));
    await expectLater(failed, throwsStateError);
    expect(await PlatformAttachmentStore().withLock(reference, () async => 1), 1);
  });

  test('accepts only references, before root lookup', () async {
    var lookups = 0;
    final store = PlatformAttachmentStore(
      rootLookup: () async {
        lookups++;
        throw StateError('unexpected root lookup');
      },
    );

    // attachment_paths_test.dart covers every other form.
    for (final path in <String>[
      '',
      '../$reference',
      'School/$reference',
      'attachments/not-a-uuid.png',
    ]) {
      await expectLater(store.write(path, Uint8List(1)), throwsFormatException, reason: path);
      await expectLater(store.readIfExists(path), throwsFormatException, reason: path);
    }
    expect(lookups, 0);
  });

  test('oversized writes reject before root lookup', () async {
    var lookups = 0;
    final store = PlatformAttachmentStore(
      rootLookup: () async {
        lookups++;
        throw StateError('unexpected root lookup');
      },
    );

    await expectLater(
      store.write(
        reference,
        Uint8List(attachmentMaximumBytes + 1),
      ),
      throwsFormatException,
    );
    expect(lookups, 0);
  });

  test('writes and reads accept exactly the size limit', () async {
    final bytes = Uint8List(attachmentMaximumBytes);
    final writeFake = _FakeFileSystem();
    final writeStore = PlatformAttachmentStore(
      rootLookup: () async => writeFake.rootHandle as web.FileSystemDirectoryHandle,
    );

    await writeStore.write(reference, bytes);
    expect(writeFake.writeCalls, 1);
    expect(writeFake.closeCalls, 1);

    final readFake = _FakeFileSystem(declaredSize: attachmentMaximumBytes, bytes: bytes);
    final readStore = PlatformAttachmentStore(
      rootLookup: () async => readFake.rootHandle as web.FileSystemDirectoryHandle,
    );
    expect(
      (await readStore.readIfExists(reference))!.length,
      attachmentMaximumBytes,
    );
  });

  test('round-trips immutable bytes', () async {
    await emptyRoot();
    final expected = Uint8List.fromList([1, 2, 3, 4]);
    final bytes = Uint8List.fromList(expected).asUnmodifiableView();
    final store = PlatformAttachmentStore();

    await store.write(reference, bytes);

    expect(await store.readIfExists(reference), expected);
    expect(bytes, expected);
  });

  test('reading a missing file creates no folder', () async {
    final root = await emptyRoot();
    expect(await PlatformAttachmentStore().readIfExists(reference), isNull);
    await expectLater(root.getDirectoryHandle('attachments').toDart, throwsDomException('NotFoundError'));
  });

  test('only a missing file reads as absent', () async {
    final store = PlatformAttachmentStore(
      rootLookup: () => Future<web.FileSystemDirectoryHandle>.error(
        web.DOMException('root denied', 'SecurityError'),
      ),
    );
    await expectLater(store.readIfExists(reference), throwsDomException('SecurityError'));
  });

  test('read checks declared size before buffering and actual length afterward', () async {
    var arrayBufferCalls = 0;
    final fake = _FakeFileSystem(declaredSize: attachmentMaximumBytes + 1, bytes: Uint8List(1));
    fake.file.setProperty(
      'arrayBuffer'.toJS,
      (() {
        arrayBufferCalls++;
        return fake.blob.arrayBuffer();
      }).toJS,
    );
    final store = PlatformAttachmentStore(rootLookup: () async => fake.rootHandle as web.FileSystemDirectoryHandle);

    await expectLater(
      store.readIfExists(reference),
      throwsFormatException,
    );
    expect(arrayBufferCalls, 0);

    final oversizedBytes = Uint8List(attachmentMaximumBytes + 1);
    final actualSizeFake = _FakeFileSystem(declaredSize: 0, bytes: oversizedBytes);
    final actualSizeStore = PlatformAttachmentStore(
      rootLookup: () async => actualSizeFake.rootHandle as web.FileSystemDirectoryHandle,
    );
    await expectLater(
      actualSizeStore.readIfExists(reference),
      throwsFormatException,
    );
  });

  for (final failedStep in ['write', 'close']) {
    test('failed $failedStep aborts best-effort and preserves original error', () async {
      final fake = _FakeFileSystem(failedWriteStep: failedStep);
      final store = PlatformAttachmentStore(rootLookup: () async => fake.rootHandle as web.FileSystemDirectoryHandle);

      await expectLater(
        store.write(reference, Uint8List(1)),
        throwsA(predicate((error) => error.toString().contains('$failedStep failed'))),
      );
      expect(fake.abortCalls, 1);
      expect(fake.createdDirectories, ['attachments']);
      expect(fake.directoryCreateFlags, [true]);
    });
  }
}

class _FakeFileSystem {
  _FakeFileSystem({int declaredSize = 1, Uint8List? bytes, this.failedWriteStep})
    : bytes = bytes ?? Uint8List.fromList([1]) {
    rootHandle = _object();
    directoryHandle = _object();
    fileHandle = _object();
    file = _object()..setProperty('size'.toJS, declaredSize.toJS);
    blob = web.Blob(<web.BlobPart>[this.bytes.toJS].toJS);
    writer = _object();

    final directory = directoryHandle as web.FileSystemDirectoryHandle;
    final fileSystemFileHandle = fileHandle as web.FileSystemFileHandle;
    rootHandle.setProperty(
      'getDirectoryHandle'.toJS,
      ((String name, web.FileSystemGetDirectoryOptions options) {
        createdDirectories.add(name);
        directoryCreateFlags.add(options.create);
        return _resolved(directory);
      }).toJS,
    );
    directoryHandle.setProperty(
      'getFileHandle'.toJS,
      ((String name, web.FileSystemGetFileOptions options) => _resolved(fileSystemFileHandle)).toJS,
    );
    fileHandle.setProperty(
      'getFile'.toJS,
      (() => _resolved(file as web.File)).toJS,
    );
    fileHandle.setProperty(
      'createWritable'.toJS,
      (() => _resolved(writer as web.FileSystemWritableFileStream)).toJS,
    );
    file.setProperty('arrayBuffer'.toJS, (() => blob.arrayBuffer()).toJS);
    writer.setProperty(
      'write'.toJS,
      ((JSAny _) {
        writeCalls++;
        if (failedWriteStep == 'write') return _rejected<JSAny?>(_failure('write failed'));
        return _resolved<JSAny?>(null);
      }).toJS,
    );
    writer.setProperty(
      'close'.toJS,
      (() {
        closeCalls++;
        if (failedWriteStep == 'close') return _rejected<JSAny?>(_failure('close failed'));
        return _resolved<JSAny?>(null);
      }).toJS,
    );
    writer.setProperty(
      'abort'.toJS,
      (() {
        abortCalls++;
        return _rejected<JSAny?>(_failure('abort failed'));
      }).toJS,
    );
  }

  final Uint8List bytes;
  final String? failedWriteStep;
  final createdDirectories = <String>[];
  final directoryCreateFlags = <bool>[];
  int abortCalls = 0;
  int writeCalls = 0;
  int closeCalls = 0;
  late final web.Blob blob;
  late final JSObject rootHandle;
  late final JSObject directoryHandle;
  late final JSObject fileHandle;
  late final JSObject file;
  late final JSObject writer;
}

JSObject _object() => web.EventTarget() as JSObject;

JSPromise<T> _resolved<T extends JSAny?>(T value) => JSPromise<T>(
  ((JSFunction resolve, JSFunction _) {
    resolve.callAsFunction(null, value);
  }).toJS,
);

JSPromise<T> _rejected<T extends JSAny?>(JSAny error) => JSPromise<T>(
  ((JSFunction _, JSFunction reject) {
    reject.callAsFunction(null, error);
  }).toJS,
);

web.DOMException _failure(String message) => web.DOMException(message, 'QuotaExceededError');
