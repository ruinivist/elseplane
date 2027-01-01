import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('transfer values own unmodifiable collection and byte copies', () {
    const documentPath = 'Projects/Map.canvas.json';
    final input = Uint8List.fromList([1, 2, 3]);
    final tree = TransferTree(files: {documentPath: input}, directories: {'Projects'});
    input[0] = 9;

    expect(tree.files[documentPath], [1, 2, 3]);
    expect(() => tree.files[documentPath]![0] = 8, throwsUnsupportedError);
    expect(tree.files.clear, throwsUnsupportedError);
    expect(tree.directories.clear, throwsUnsupportedError);

    final candidate = TransferImport(
      canvases: {documentPath: CanvasLibrary.emptyDocument},
      attachmentPaths: {'Projects/attachments/123e4567-e89b-42d3-a456-426614174000.png'},
      readAttachment: (_) async => Uint8List(0),
      directories: {'Projects'},
      skippedCanvases: const [TransferIssue(path: 'Skipped.canvas.json', reason: 'Invalid JSON')],
    );
    expect(candidate.attachmentPaths.clear, throwsUnsupportedError);
    expect(candidate.skippedCanvases.clear, throwsUnsupportedError);

    final merge = TransferMerge(
      candidate: candidate,
      expectedChangeRevision: 7,
      overwritePaths: {'Projects/Map.canvas.json'},
    );
    expect(merge.overwritePaths.clear, throwsUnsupportedError);
    final result = TransferImportResult(
      skippedCanvases: candidate.skippedCanvases,
      writtenImagePaths: const ['Projects/attachments/image.png'],
      metadataSaved: false,
      failure: const TransferFailure(
        path: 'Projects/attachments/image.png',
        reason: 'Write failed',
        stage: TransferFailureStage.imageWrite,
      ),
    );
    expect(result.writtenImagePaths.clear, throwsUnsupportedError);
  });

  test('an export tree refuses stray files and oversized attachments', () {
    const image = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
    expect(() => TransferTree(files: {'README.md': Uint8List(1)}), throwsFormatException);
    expect(
      () => TransferTree(files: {image: Uint8List(attachmentMaximumBytes + 1)}),
      throwsA(isA<AttachmentTooLarge>()),
    );
  });
}
