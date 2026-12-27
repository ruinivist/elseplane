import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/transfer/canvas_transfer_zip.dart';
import 'package:elseplane/publishing/mirror_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../canvas/frame_fixture.dart';

const _image = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
const _key = 'École/$_image';

void main() {
  late _Store store;
  late MirrorSource source;
  setUp(() {
    store = _Store();
    source = MirrorSource(store);
  });

  test('matches unpacked library ZIP, including empty and implied directories', () async {
    final base = _library([_image, 'https://example.org/photo.jpg', _image.replaceFirst('123', '456')]);
    final library = base.replace(base.file('B').copyWith(document: framedDocument));
    store.data[_key] = Uint8List.fromList([1, 2]);
    store.data[_image] = Uint8List(1);
    await source.prepare(library, {});
    final zip = ZipTransferSource(encodeTransferZip(await encodeTransfer(library, store, TransferScope.wholeLibrary)));
    final entries = await zip.entries();
    expect(source.directories, validateTransferEntries(entries));
    expect(source.directories, {'École', 'École/Empty', 'École/attachments'});
    final files = entries.where((entry) => entry.kind == TransferEntryKind.regularFile);
    expect(source.files.keys, unorderedEquals(files.map((entry) => entry.path)));
    for (final entry in files) {
      final bytes = await zip.read(entry.path);
      expect(await source.read(entry.path), bytes);
      expect(source.files[entry.path], sha256.convert(bytes).toString());
    }
    await expectLater(source.read('../outside'), throwsFormatException);
  });

  test('reuses shared images, tracks moves and drops the last reference', () async {
    final library = _library([_image]);
    store.data[_key] = Uint8List(1);
    await source.prepare(library, {});
    final single = library.copyWith(files: library.files.sublist(0, 3));
    await source.prepare(single, {_image});
    expect(store.reads, [_key]);
    expect(source.files.keys, unorderedEquals([_key, 'École/A.canvas.json']));
    final moved = single.copyWith(
      files: [
        single.files.first.copyWith(name: 'New'),
        ...single.files.skip(1),
      ],
    );
    await source.prepare(moved, {});
    await source.prepare(moved, {});
    expect(store.reads, [_key, 'New/$_image']);
    expect(source.files.keys, ['New/A.canvas.json']);
    store.data['New/$_image'] = Uint8List(2);
    await source.prepare(moved, {}, full: true);
    expect(source.files, contains('New/$_image'));
    await source.prepare(_library([]), {});
    expect(source.files, isNot(contains('New/$_image')));
  });

  test('retries invalidations after failed preparation and verifies bytes again on read', () async {
    final library = _library([_image]);
    await source.prepare(library, {});
    store.fail = true;
    await expectLater(source.prepare(library, {_key}), throwsStateError);
    store.fail = false;
    store.data[_key] = Uint8List(1);
    await source.prepare(library, {});
    expect(await source.read(_key), [0]);
    store.data[_key] = Uint8List.fromList([1]);
    await expectLater(source.read(_key), throwsStateError);
    await source.prepare(library, {_key});
    expect(await source.read(_key), [1]);
    store.data.remove(_key);
    await expectLater(source.read(_key), throwsStateError);
  });

  test('rejects unsafe paths and file prefixes', () async {
    final library = _library([]);
    for (final name in ['..', '.git', 'A.canvas.json']) {
      final files = [...library.files]..[1] = library.files[1].copyWith(name: name);
      await expectLater(source.prepare(library.copyWith(files: files), {}), throwsFormatException);
    }
  });

  test('only mirror bypasses aggregate limit; both enforce individual image limit', () async {
    final images = List.generate(15, (i) => _image.replaceFirst('123', i.toString().padLeft(3, '0')));
    final library = _library(images);
    final bytes = Uint8List(attachmentMaximumBytes);
    for (final image in images) {
      store.data['École/$image'] = bytes;
    }
    await source.prepare(library, {});
    expect(source.files, hasLength(17));
    await expectLater(encodeTransfer(library, store, TransferScope.wholeLibrary), throwsFormatException);
    final key = 'École/${images.first}';
    store.data[key] = Uint8List(attachmentMaximumBytes + 1);
    await expectLater(source.prepare(library, {key}), throwsFormatException);
    await expectLater(encodeTransfer(library, store, TransferScope.wholeLibrary), throwsFormatException);
  });
}

CanvasLibrary _library(List<String> urls) {
  final document = CanvasDocument(
    background: CanvasBackgroundKind.plain,
    elements: [
      for (final url in urls) MediaElementData(id: url, position: Offset.zero, width: 120, url: url),
    ],
  );
  return CanvasLibrary(
    currentId: 'A',
    files: [
      const CanvasFile(id: 'root', name: 'École'),
      const CanvasFile(id: 'empty', parentId: 'root', name: 'Empty'),
      for (final id in ['A', 'B']) CanvasFile(id: id, parentId: 'root', name: id, document: document),
    ],
  );
}

class _Store extends Fake implements AttachmentStore {
  final data = <String, Uint8List>{};
  final reads = <String>[];
  bool fail = false;

  @override
  Future<Uint8List?> readIfExists(String path) async {
    reads.add(path);
    if (fail) throw StateError('Read failed: $path');
    return data[path];
  }
}
