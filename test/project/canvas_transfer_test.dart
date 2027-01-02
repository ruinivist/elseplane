import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an export tree refuses stray files and oversized attachments', () {
    const image = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
    expect(() => TransferTree(files: {'README.md': Uint8List(1)}), throwsFormatException);
    expect(
      () => TransferTree(files: {image: Uint8List(attachmentMaximumBytes + 1)}),
      throwsA(isA<AttachmentTooLarge>()),
    );
  });
}
