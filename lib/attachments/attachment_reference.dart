// Canvas-relative attachment references shared by document values and storage.
const attachmentLeafPattern =
    r'[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.(?:png|jpg|gif|webp|pdf)';
final attachmentPathPattern = RegExp('^attachments/$attachmentLeafPattern\$');

bool isCanvasAttachmentReference(String value) => attachmentPathPattern.hasMatch(value);
bool isPdfReference(String value) => value.endsWith('.pdf') && isCanvasAttachmentReference(value);
bool isImageReference(String value) => !value.endsWith('.pdf') && isCanvasAttachmentReference(value);

void validateAttachmentReference(String value) {
  if (!isCanvasAttachmentReference(value)) throw const FormatException('Invalid canvas attachment reference');
}
