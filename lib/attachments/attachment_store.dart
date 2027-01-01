// Defines attachment storage operations and the size limit.

import 'dart:typed_data';

export 'attachment_reference.dart';

// ---------- Limits ----------

/// Stays below the size where GitHub's blob API rejects uploads. See docs/specs/size-limits.md.
const int attachmentMaximumBytes = 40 * 1000 * 1000;
const String attachmentMaximumLabel = '40 MB';

/// Tells an oversized file apart from an invalid one, so the user can be told the limit.
final class AttachmentTooLarge extends FormatException {
  const AttachmentTooLarge(super.message);
}

void validateAttachmentSize(int byteLength, String errorMessage) {
  if (byteLength > attachmentMaximumBytes) throw AttachmentTooLarge(errorMessage);
}

// ---------- Storage contract ----------

/// Keeps bytes under attachment references. Implemented for each platform, and used only through `Attachments`.
abstract class AttachmentStore {
  Future<void> write(String reference, Uint8List bytes);

  Future<Uint8List?> readIfExists(String reference);

  /// Runs [action] while no other window runs one for [reference]. Only the browser has several windows.
  Future<T> withLock<T>(String reference, Future<T> Function() action) => action();
}
