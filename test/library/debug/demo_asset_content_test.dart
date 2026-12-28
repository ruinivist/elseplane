// Checks the checked-in demo ZIP independently of the browser asset channel.

@TestOn('vm')
library;

import 'dart:io';

import 'package:elseplane/canvas/attachment_references.dart';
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
}
