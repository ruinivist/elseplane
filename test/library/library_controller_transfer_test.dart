import 'dart:typed_data';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_fixtures.dart';

const _referenceA = 'attachments/00000000-0000-4000-8000-000000000001.png';
const _referenceB = 'attachments/00000000-0000-4000-8000-000000000002.png';
const _referenceC = 'attachments/00000000-0000-4000-8000-000000000003.png';

void main() {
  late TestCanvasStore store;
  late TestAttachmentStore attachments;
  late TestProjectFiles files;
  late LibraryController controller;

  setUp(() async {
    store = TestCanvasStore.empty();
    attachments = TestAttachmentStore();
    files = TestProjectFiles();
    controller = LibraryController(
      store: store,
      attachments: Attachments(attachments),
      files: files,
    );
    await controller.load();
  });
  tearDown(() => controller.dispose());

  test('preview and apply preserve local state and overwrite only exact paths', () async {
    await controller.create(testFolder('local-folder', 'Local').entry);
    await createCanvas(controller, 'local-map', 'Map', parentId: 'local-folder', document: _document());
    await controller.setGitHubDestination(testGitHubDestination);
    final selectedId = controller.library.currentId;
    store.writes.clear();

    final candidate = testTransferImport(
      canvases: {
        'Local/Map.canvas.json': _imageDocument([_referenceA]),
        'Archive/Guide.canvas.json': _imageDocument([_referenceB]),
      },
      directories: {'Local', 'Archive'},
      attachments: {
        'Local/$_referenceA': Uint8List.fromList([1]),
        'Archive/$_referenceB': Uint8List.fromList([2]),
      },
    );
    final merge = await controller.previewTransferImport(candidate);
    expect(merge.overwritePaths, {'Local/Map.canvas.json'});

    final result = await controller.importTransfer(merge);

    expect(result.failure, isNull);
    expect(result.metadataSaved, isTrue);
    expect(attachments.writes, [_referenceB, _referenceA]);
    expect(store.writes, hasLength(1));
    expect(controller.openId, selectedId);
    expect(controller.library.githubDestination?.toJson(), testGitHubDestination.toJson());
    expect(store.document('local-map'), candidate.canvases['Local/Map.canvas.json']);
    expect(controller.library.file('local-folder').id, 'local-folder');
    expect(
      controller.library.file(controller.library.files.singleWhere((file) => file.name == 'Archive').id).isFolder,
      isTrue,
    );
    expect(controller.library.files.any((file) => file.id == 'local-map' && file.name == 'Guide'), isFalse);
    expect(controller.document, same(candidate.canvases['Local/Map.canvas.json']));
  });

  test('an import never replaces a canvas that was not confirmed', () async {
    final merge = await controller.previewTransferImport(
      testTransferImport(
        canvases: {
          'Imported.canvas.json': _imageDocument([_referenceA]),
        },
        attachments: {
          _referenceA: Uint8List.fromList([4]),
        },
      ),
    );
    expect(merge.overwritePaths, isEmpty);
    await createCanvas(controller, 'imported', 'Imported', document: _document());
    final saved = store.saved;

    final result = await controller.importTransfer(merge);

    expect(result.failure?.stage, TransferFailureStage.publication);
    expect(result.failure?.reason, 'Library changed during import');
    expect(result.metadataSaved, isFalse);
    expect(store.saved, saved);
    expect(controller.document, _document());
  });

  test('an import never replaces another canvas that took the confirmed path', () async {
    await createCanvas(controller, 'map', 'Map');
    final merge = await controller.previewTransferImport(
      testTransferImport(canvases: {'Map.canvas.json': CanvasDocument.empty()}),
    );
    await controller.rename('map', 'Renamed');
    await createCanvas(controller, 'new', 'Map', document: _document());
    final saved = store.saved;

    expect((await controller.importTransfer(merge)).failure?.reason, 'Library changed during import');
    expect(store.saved, saved);
  });

  test('image failure stops in sorted order and leaves the library alone', () async {
    final candidate = testTransferImport(
      canvases: {
        'Imported.canvas.json': _imageDocument([_referenceC, _referenceA, _referenceB]),
      },
      attachments: {
        _referenceC: Uint8List.fromList([3]),
        _referenceA: Uint8List.fromList([1]),
        _referenceB: Uint8List.fromList([2]),
      },
    );
    final merge = await controller.previewTransferImport(candidate);
    attachments.failWrite = (path) => path == _referenceB;

    final result = await controller.importTransfer(merge);

    expect(attachments.writes, [_referenceA, _referenceB]);
    expect(result.metadataSaved, isFalse);
    expect(result.failure?.stage, TransferFailureStage.imageWrite);
    expect(result.failure?.path, _referenceB);
    expect(result.failure?.reason, 'Image write failed');
    expect(store.writes, isEmpty);
  });

  test('an edit while pictures are stored is kept beside the imported canvas', () async {
    final merge = await controller.previewTransferImport(
      testTransferImport(
        canvases: {
          'Imported.canvas.json': _imageDocument([_referenceA]),
        },
        attachments: {
          _referenceA: Uint8List.fromList([1]),
        },
      ),
    );
    final write = attachments.pauseNextWrite();

    final importing = controller.importTransfer(merge);
    await write.started.future;
    final typed = _document();
    controller.update(typed);
    write.release.complete();

    expect((await importing).metadataSaved, isTrue);
    expect(controller.document, same(typed));
    expect(store.document(controller.openId), typed);
    expect(store.library.canvasPaths.keys, ['Untitled.canvas.json', 'Imported.canvas.json']);
  });

  test('a failed import over the open canvas leaves it and its later edits alone', () async {
    final stored = _document();
    controller.update(stored);
    final merge = await controller.previewTransferImport(
      testTransferImport(
        canvases: {
          'Untitled.canvas.json': _imageDocument([_referenceA]),
        },
        attachments: {
          _referenceA: Uint8List.fromList([1]),
        },
      ),
    );
    final save = store.pauseNextSave();
    store.failSaves = true;

    final importing = controller.importTransfer(merge);
    await save.started.future;
    expect(controller.document, same(stored));
    final typed = _document(CanvasBackgroundKind.dotGrid);
    controller.update(typed);
    save.release.complete();
    final result = await importing;

    expect(result.failure?.stage, TransferFailureStage.publication);
    expect(result.failure?.reason, 'Library save failed');
    expect(controller.document, same(typed));
    expect(store.document(), stored);
    store.failSaves = false;
    await controller.save();
    expect(store.document(), typed);
  });

  test('moving and renaming canvases and folders touches no pictures', () async {
    await controller.create(testFolder('source', 'Source').entry);
    await controller.create(testFolder('destination', 'Destination').entry);
    await createCanvas(controller, 'map', 'Map', parentId: 'source', document: _imageDocument([_referenceA]));
    attachments.files[_referenceA] = Uint8List.fromList([9]);

    await controller.move('map', parentId: 'destination');
    await controller.rename('map', 'Renamed');
    await controller.rename('destination', 'Work');

    expect(attachments.reads, isEmpty);
    expect(attachments.writes, isEmpty);
    await controller.exportCanvas();
    final exported = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
    expect(exported.canvases.keys, {'Work/Renamed.canvas.json'});
    expect(await exported.readAttachment('Work/$_referenceA'), [9]);
  });

  for (final same in [false, true]) {
    test('two folders with one picture name and ${same ? 'equal' : 'different'} bytes import twice alike', () async {
      final first = Uint8List.fromList([1]);
      final second = Uint8List.fromList(same ? [1] : [2]);
      final candidate = testTransferImport(
        canvases: {
          'A/Map.canvas.json': _imageDocument([_referenceA]),
          'B/Map.canvas.json': _imageDocument([_referenceA, _referenceB]),
        },
        attachments: {
          'A/$_referenceA': first,
          'B/$_referenceA': second,
          'B/$_referenceB': Uint8List.fromList([3]),
        },
      );
      Future<CanvasLibrary> import() async {
        final merge = await controller.previewTransferImport(candidate);
        final result = await controller.importTransfer(
          merge,
          githubDestination: testGitHubDestination,
        );
        expect(result.metadataSaved, isTrue);
        return controller.library;
      }

      String map(CanvasLibrary library, String folder) => library.canvasPaths['$folder/Map.canvas.json']!;
      List<String> urls(String id) => [
        for (final media in store.document(id).elements.cast<MediaElementData>()) media.url,
      ];

      final imported = await import();
      expect(urls(map(imported, 'A')), [_referenceA]);
      final [renamed, other] = urls(map(imported, 'B'));
      expect(renamed == _referenceA, same);
      expect(other, _referenceB);
      expect(attachments.files, hasLength(same ? 2 : 3));
      expect(attachments.files[_referenceA], first);
      expect(attachments.files[renamed], second);
      // Each baseline is the document as GitHub has it.
      for (final folder in ['A', 'B']) {
        expect(store.committed(map(imported, folder)), candidate.canvases['$folder/Map.canvas.json']);
      }

      final documents = [
        for (final folder in ['A', 'B']) store.document(map(imported, folder)),
      ];
      attachments.writes.clear();
      final again = await import();
      expect(attachments.writes, isEmpty);
      for (final folder in ['A', 'B']) {
        expect(map(again, folder), map(imported, folder));
      }
      expect([
        for (final folder in ['A', 'B']) store.document(map(again, folder)),
      ], documents);

      await controller.exportLibrary();
      final exported = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
      expect(await exported.readAttachment('A/$_referenceA'), first);
      expect(await exported.readAttachment('B/$renamed'), second);
    });
  }

  test('current and library exports use one root-relative transfer ZIP', () async {
    await controller.create(testFolder('projects', 'Projects').entry);
    await createCanvas(controller, 'map', 'Map', parentId: 'projects', document: _imageDocument([_referenceA]));
    attachments.files[_referenceA] = Uint8List.fromList([7]);

    expect(await controller.exportCanvas(), isFalse);
    expect(files.saved?.name, 'canvas.elseplane.zip');
    expect(files.saved?.mimeType, 'application/zip');
    final current = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
    expect(current.canvases.keys.toSet(), {'Projects/Map.canvas.json'});
    expect(current.directories, {'Projects'});
    expect(current.attachmentPaths, {'Projects/$_referenceA'});

    expect(await controller.exportLibrary(), isFalse);
    expect(files.saved?.name, 'library.elseplane.zip');
    final whole = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
    expect(whole.canvases.keys.toSet(), {'Untitled.canvas.json', 'Projects/Map.canvas.json'});
    expect(whole.attachmentPaths, {'Projects/$_referenceA'});
  });
}

CanvasDocument _document([CanvasBackgroundKind background = CanvasBackgroundKind.plain]) =>
    CanvasDocument(background: background, elements: []);

CanvasDocument _imageDocument(List<String> references) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    for (var index = 0; index < references.length; index++)
      MediaElementData(id: 'image-$index', position: Offset.zero, width: 120, url: references[index]),
  ],
);
