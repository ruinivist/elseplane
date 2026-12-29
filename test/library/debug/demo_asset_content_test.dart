// Checks the checked-in demo ZIP and the example canvas of the README.

@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:elseplane/canvas/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/transfer/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bundled demo decodes to one root canvas with every referenced image', () async {
    final bytes = await File('assets/demo/canvas.elseplane.zip').readAsBytes();
    final transfer = await decodeTransfer(ZipTransferSource(bytes));

    expect(transfer.skippedCanvases, isEmpty);
    expect(transfer.canvases.keys, {'Demo.canvas.json'});
    final references = canvasAttachmentPaths(transfer.canvases.values.single.elements);
    expect(references, isNotEmpty);
    expect(transfer.attachments.keys, unorderedEquals(references));
  });

  test('the canvas linked from the README opens with every referenced image', () async {
    final directory = Directory('docs/examples/what-is-all-this-about');
    final source = await File('${directory.path}/what-is-all-this-about.canvas.json').readAsString();
    final document = CanvasDocument.fromJson(jsonDecode(source));
    final references = canvasAttachmentPaths(document.elements);
    expect(references, isNotEmpty);
    for (final reference in references) {
      expect(File('${directory.path}/$reference').existsSync(), isTrue, reason: reference);
    }
  });
}
