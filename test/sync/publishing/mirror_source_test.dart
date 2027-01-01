import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/sync/publishing/mirror_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../canvas/frame_fixture.dart';

const _image = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
const _key = 'École/$_image';

void main() {
  late _Store store;
  late MirrorSource source;
  setUp(() {
    store = _Store();
    source = MirrorSource(Attachments(store));
  });

  test('matches unpacked library ZIP, including empty and implied directories', () async {
    final base = _canvases([_image, 'https://example.org/photo.jpg', _image.replaceFirst('123', '456')]);
    final canvases = StoredCanvases(base.library, {'A': base.text('A'), 'B': _text(framedDocument)});
    store.data[_image] = Uint8List.fromList([1, 2]);
    await source.prepare(canvases);
    final zip = ZipTransferSource(
      encodeTransferZip(await encodeTransfer(canvases.exported, Attachments(store))),
    );
    final entries = await zip.entries();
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
    final canvases = _canvases([_image]);
    store.data[_image] = Uint8List(1);
    await source.prepare(canvases);
    final single = canvases.withFiles(canvases.library.files.sublist(0, 3));
    await source.prepare(single);
    expect(store.reads, [_image]);
    expect(source.files.keys, unorderedEquals([_key, 'École/A.canvas.json']));
    final moved = single.withFiles([
      single.library.files.first.copyWith(name: 'New'),
      ...single.library.files.skip(1),
    ]);
    await source.prepare(moved);
    await source.prepare(moved);
    expect(store.reads, [_image, _image]);
    expect(source.files, contains('New/$_image'));
    await source.prepare(_canvases([]));
    expect(source.files, isNot(contains('New/$_image')));
  });

  test('looks again for missing pictures, and verifies bytes again on read', () async {
    final canvases = _canvases([_image]);
    await source.prepare(canvases);
    expect(source.lacks(_image), isTrue);
    expect(source.lacks(_image.replaceFirst('123', '456')), isFalse);
    store.fail = true;
    await expectLater(source.prepare(canvases), throwsStateError);
    store.fail = false;
    store.data[_image] = Uint8List(1);
    await source.prepare(canvases);
    expect(source.lacks(_image), isFalse);
    expect(await source.read(_key), [0]);
    store.data[_image] = Uint8List.fromList([1]);
    await expectLater(source.read(_key), throwsStateError);
    await source.prepare(canvases, full: true);
    expect(await source.read(_key), [1]);
    store.data.remove(_image);
    await expectLater(source.read(_key), throwsStateError);
  });

  test('rejects unsafe paths and file prefixes', () async {
    final canvases = _canvases([]);
    for (final name in ['..', '.git', 'A.canvas.json']) {
      final files = [...canvases.library.files]..[1] = canvases.library.files[1].copyWith(name: name);
      await expectLater(source.prepare(canvases.withFiles(files)), throwsFormatException);
    }
  });

  test('mirror and export limit each file but not the library total', () async {
    final images = List.generate(4, (i) => _image.replaceFirst('123', i.toString().padLeft(3, '0')));
    final canvases = _canvases(images);
    final bytes = Uint8List(attachmentMaximumBytes);
    for (final image in images) {
      store.data[image] = bytes;
    }
    await source.prepare(canvases);
    expect(source.files, hasLength(6));
    expect((await encodeTransfer(canvases.exported, Attachments(store))).files, hasLength(6));
    final key = images.first;
    store.data[key] = Uint8List(attachmentMaximumBytes + 1);
    await expectLater(source.prepare(canvases, full: true), throwsFormatException);
    await expectLater(encodeTransfer(canvases.exported, Attachments(store)), throwsFormatException);
  });
}

/// Folder `École` with an empty folder and two canvases that show the pictures in [urls].
StoredCanvases _canvases(List<String> urls) {
  final text = _text(
    CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        for (final url in urls) MediaElementData(id: url, position: Offset.zero, width: 120, url: url),
      ],
    ),
  );
  return StoredCanvases(
    CanvasLibrary(
      currentId: 'A',
      files: const [
        LibraryEntry(id: 'root', name: 'École', isFolder: true),
        LibraryEntry(id: 'empty', name: 'Empty', isFolder: true, parentId: 'root'),
        LibraryEntry(id: 'A', name: 'A', isFolder: false, parentId: 'root'),
        LibraryEntry(id: 'B', name: 'B', isFolder: false, parentId: 'root'),
      ],
    ),
    {'A': text, 'B': text},
  );
}

String _text(CanvasDocument document) => jsonEncode(document.toJson());

extension on StoredCanvases {
  StoredCanvases withFiles(List<LibraryEntry> files) =>
      StoredCanvases(library.copyWith(files: files), {'A': text('A'), 'B': text('B')});

  TransferCanvases get exported => (
    documents: library.canvasPaths.map((path, id) => MapEntry(path, document(id))),
    directories: library.folderPaths.keys.toSet(),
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
