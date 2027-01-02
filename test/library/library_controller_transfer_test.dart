import 'dart:typed_data';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_fixtures.dart';

const _referenceA = 'attachments/00000000-0000-4000-8000-000000000001.png';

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

  test('current and library exports use one root-relative transfer ZIP', () async {
    await controller.create(testFolder('projects', 'Projects').entry);
    await controller.create(testFolder('empty', 'Empty', parentId: 'projects').entry);
    await createCanvas(controller, 'map', 'Map', parentId: 'projects', document: _imageDocument([_referenceA]));
    attachments.files[_referenceA] = Uint8List.fromList([7]);

    expect(await controller.exportCanvas(), isFalse);
    expect(files.saved?.name, 'canvas.elseplane.zip');
    expect(files.saved?.mimeType, 'application/zip');
    final current = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
    expect(current.canvases.keys.toSet(), {'Projects/Map.canvas.json'});
    expect(current.attachmentPaths, {'Projects/$_referenceA'});

    expect(await controller.exportLibrary(), isFalse);
    expect(files.saved?.name, 'library.elseplane.zip');
    final whole = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
    expect(whole.canvases.keys.toSet(), {'Untitled.canvas.json', 'Projects/Map.canvas.json'});
    expect(whole.attachmentPaths, {'Projects/$_referenceA'});
    expect(whole.directories, {'Projects/Empty'});
  });
}

CanvasDocument _imageDocument(List<String> references) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    for (var index = 0; index < references.length; index++)
      MediaElementData(id: 'image-$index', position: Offset.zero, width: 120, url: references[index]),
  ],
);
