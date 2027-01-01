import 'package:elseplane/attachments/attachment_reference.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const reference = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';

  test('a reference is exactly one named file in attachments', () {
    expect(isCanvasAttachmentReference(reference), isTrue);
    for (final value in [
      '',
      '/$reference',
      '$reference/',
      '$reference/more',
      'School/$reference',
      '../$reference',
      'https://example.com/$reference',
      'attachments/123E4567-e89b-42d3-a456-426614174000.png',
      'attachments/123e4567-e89b-42d3-a456-426614174000.PNG',
      'attachments/123e4567-e89b-42d3-a456-426614174000.svg',
      'attachments/not-a-uuid.png',
    ]) {
      expect(isCanvasAttachmentReference(value), isFalse, reason: value);
    }
  });
}
