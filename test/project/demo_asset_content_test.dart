// Checks the checked-in demo ZIP and the example canvas of the README.

@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_fixtures.dart';

void main() {
  test('bundled demo decodes to one root canvas with every referenced image', () async {
    final bytes = await File('assets/demo/canvas.elseplane.zip').readAsBytes();
    final transfer = await decodeTransfer(ZipTransferSource(bytes));

    expect(transfer.skippedCanvases, isEmpty);
    expect(transfer.canvases.keys, {'Demo.canvas.json'});
    final references = canvasAttachmentPaths(transfer.canvases.values.single.elements);
    expect(references, isNotEmpty);
    expect(transfer.attachmentPaths, unorderedEquals(references));
  });

  test('the canvas linked from the README imports with every picture and exports to the same tree', () async {
    final root = Directory('docs/examples');
    final tree = {
      for (final file in root.listSync(recursive: true).whereType<File>())
        file.path.substring(root.path.length + 1).replaceAll(r'\', '/'): file.readAsBytesSync(),
    };
    final files = TestProjectFiles();
    final library = LibraryController(
      store: TestCanvasStore.empty(),
      attachments: Attachments(TestAttachmentStore()),
      files: files,
    );
    addTearDown(library.dispose);
    await library.load();
    final merge = await library.previewTransferImport(
      await decodeTransfer(ZipTransferSource(encodeTransferZip(TransferTree(files: tree)))),
    );
    expect(merge.candidate.skippedCanvases, isEmpty);
    expect(merge.candidate.attachmentPaths, hasLength(3));
    expect((await library.importTransfer(merge, confirmedOverwritePaths: const {})).metadataSaved, isTrue);

    await library.openCanvas(library.library.files.singleWhere((file) => file.parentId != null).id);
    await library.exportCanvas();
    final exported = ZipTransferSource(files.saved!.bytes);
    final paths = [
      for (final entry in await exported.entries())
        if (entry.kind == TransferEntryKind.regularFile) entry.path,
    ];
    expect(paths, unorderedEquals(tree.keys));
    for (final MapEntry(key: path, value: bytes) in tree.entries) {
      final result = await exported.read(path);
      if (path.endsWith('.canvas.json')) {
        expect(jsonDecode(utf8.decode(result)), jsonDecode(utf8.decode(bytes)));
      } else {
        expect(result, bytes, reason: path);
      }
    }
  });
}
