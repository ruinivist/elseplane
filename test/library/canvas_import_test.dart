import 'dart:async';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_import.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/error_matchers.dart';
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

  // ---------- Names that clash ----------

  CanvasLibrary library(List<TestFile> files) =>
      TestCanvasStore.holding([testCanvas('open', 'Open'), ...files]).library;
  ImportPlan plan(CanvasLibrary library, Set<String> paths, {Set<String> directories = const {}}) =>
      planImport(library, (
        documents: {for (final path in paths) path: CanvasDocument.empty()},
        directories: directories,
      ));
  List<(String, String)> skipped(ImportPlan plan) => [for (final issue in plan.skipped) (issue.path, issue.reason)];

  for (final folder in ['Map', 'Map.canvas.json']) {
    test('a canvas beside a folder called $folder is skipped and the folder is imported', () {
      final merged = plan(library([]), {'Map.canvas.json', '$folder/A.canvas.json', '$folder/B.canvas.json'});
      expect(merged.canvases.keys, unorderedEquals(['$folder/A.canvas.json', '$folder/B.canvas.json']));
      expect(skipped(merged), [('Map.canvas.json', 'A folder has the same name')]);
      // Importing the same tree again changes nothing.
      final again = plan(merged.library, {'Map.canvas.json', '$folder/A.canvas.json', '$folder/B.canvas.json'});
      expect(again.library.isSameAs(merged.library), isTrue);
      expect(skipped(again), skipped(merged));
    });

    test('a canvas is skipped if the library has a folder called $folder', () {
      final local = library([testFolder('folder', folder)]);
      final merged = plan(local, {'Map.canvas.json', 'New.canvas.json'});
      expect(merged.canvases.keys, ['New.canvas.json']);
      expect(skipped(merged), [('Map.canvas.json', 'A folder has the same name')]);
    });

    test('canvases in a folder called $folder are skipped if the library has the canvas', () {
      final local = library([testCanvas('map', 'Map')]);
      final merged = plan(
        local,
        {'$folder/Deep/A.canvas.json', 'Map.canvas.json', 'New.canvas.json'},
        directories: {'$folder/Empty'},
      );
      expect(merged.canvases, {'Map.canvas.json': 'map', 'New.canvas.json': isA<String>()});
      expect(merged.replaced, {'Map.canvas.json'});
      expect(merged.library.files.where((file) => file.isFolder), isEmpty);
      expect(skipped(merged), [
        ('$folder/Deep/A.canvas.json', 'A canvas has the same name as its folder'),
        ('$folder/Empty', 'A canvas has the same name'),
      ]);
    });
  }

  test('a plan adds the folders of its canvases and empty ones with the folders above', () {
    final merged = plan(library([]), {'A/B/Map.canvas.json'}, directories: {'Ideas/Later'});
    expect(merged.library.folderPaths.keys, ['A', 'A/B', 'Ideas', 'Ideas/Later']);
  });

  // ---------- Storing ----------

  test('a skipped canvas leaves its pictures out', () async {
    await controller.create(testFolder('map', 'Map').entry);
    await importCanvases(
      controller,
      testTransferImport(
        canvases: {
          'Map.canvas.json': _imageDocument([_referenceA]),
          'New.canvas.json': _imageDocument([_referenceB]),
        },
        attachments: {_referenceA: Uint8List(1), _referenceB: Uint8List(1)},
      ),
    );
    expect(attachments.writes, [_referenceB]);
  });

  test('an import preserves local state and overwrite only exact paths', () async {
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
    final plan = await importCanvases(controller, candidate);

    expect(plan.replaced, {'Local/Map.canvas.json'});
    expect(plan.skipped, isEmpty);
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
    late Map<String, String> saved;
    final importing = importCanvases(
      controller,
      testTransferImport(
        canvases: {
          'Imported.canvas.json': _imageDocument([_referenceA]),
        },
        attachments: {
          _referenceA: Uint8List.fromList([4]),
        },
      ),
      meanwhile: () async {
        await createCanvas(controller, 'imported', 'Imported', document: _document());
        saved = store.saved;
      },
    );

    await expectLater(importing, throwsA(isA<CanvasChanged>()));
    expect(store.saved, saved);
    expect(controller.document, _document());
  });

  test('an import never replaces another canvas that took the confirmed path', () async {
    await createCanvas(controller, 'map', 'Map');
    late Map<String, String> saved;
    final importing = importCanvases(
      controller,
      testTransferImport(canvases: {'Map.canvas.json': CanvasDocument.empty()}),
      meanwhile: () async {
        await controller.rename('map', 'Renamed');
        await createCanvas(controller, 'new', 'Map', document: _document());
        saved = store.saved;
      },
    );

    await expectLater(importing, throwsA(isA<CanvasChanged>()));
    expect(store.saved, saved);
  });

  for (final (name, first) in [('the open canvas', false), ('an untouched first canvas', true)]) {
    test('work that arrives in $name after the question is not replaced', () async {
      if (!first) await createCanvas(controller, 'map', 'Map', document: _imageDocument([_referenceA]));
      final importing = importCanvases(
        controller,
        testTransferImport(canvases: {controller.openPath: _document()}),
        meanwhile: () async => controller.update(_imageDocument([_referenceB])),
      );
      await expectLater(importing, throwsA(isA<CanvasChanged>()));
      expect(controller.document, _imageDocument([_referenceB]));
      expect(store.document(controller.openId), _imageDocument([_referenceB]));
    });
  }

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
    attachments.failWrite = (path) => path == _referenceB;

    await expectLater(importCanvases(controller, candidate), failsWith('Image write failed: $_referenceB'));

    expect(attachments.writes, [_referenceA, _referenceB]);
    expect(store.writes, isEmpty);
  });

  test('an edit while pictures are stored is kept beside the imported canvas', () async {
    final write = attachments.pauseNextWrite();
    final importing = importCanvases(
      controller,
      testTransferImport(
        canvases: {
          'Imported.canvas.json': _imageDocument([_referenceA]),
        },
        attachments: {
          _referenceA: Uint8List.fromList([1]),
        },
      ),
    );
    await write.started.future;
    final typed = _document();
    controller.update(typed);
    write.release.complete();

    await importing;
    expect(controller.document, same(typed));
    expect(store.document(controller.openId), typed);
    expect(store.library.canvasPaths.keys, ['Untitled.canvas.json', 'Imported.canvas.json']);
  });

  test('a failed import over the open canvas leaves it and its later edits alone', () async {
    final stored = _document();
    controller.update(stored);
    late PausedCall save;
    final saving = Completer<void>();
    final importing = importCanvases(
      controller,
      testTransferImport(
        canvases: {
          'Untitled.canvas.json': _imageDocument([_referenceA]),
        },
        attachments: {
          _referenceA: Uint8List.fromList([1]),
        },
      ),
      meanwhile: () async {
        save = store.pauseNextSave();
        store.failSaves = true;
        saving.complete();
      },
    );
    final failure = expectLater(importing, throwsStateError);
    await saving.future;
    await save.started.future;
    expect(controller.document, same(stored));
    final typed = _document(CanvasBackgroundKind.dotGrid);
    controller.update(typed);
    save.release.complete();
    await failure;

    expect(controller.document, same(typed));
    expect(store.document(), stored);
    store.failSaves = false;
    await controller.save();
    expect(store.document(), typed);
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
        await importCanvases(controller, candidate, destination: testGitHubDestination);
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
