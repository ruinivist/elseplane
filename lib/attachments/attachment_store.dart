// Defines attachment storage operations and shared path handling.
// Used by platform stores, media nodes, and project transfer flows.

import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_reference.dart';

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

/// Defines byte storage shared by editor resources and library transfers.
/// Implemented by platform attachment stores.
abstract interface class AttachmentStore {
  Future<void> write(String path, Uint8List bytes);

  Future<void> delete(String path);

  Future<Uint8List> read(String path);

  Future<Uint8List?> readIfExists(String path);
}

// ---------- Path validation ----------

String attachmentFileName(String path) {
  validateAttachmentPath(path);
  return path.split('/').last;
}

void validateAttachmentPath(String rootRelativePath) {
  final segments = _validateDirectoryPath(rootRelativePath, allowEmpty: false);
  if (segments.length < 2 ||
      segments[segments.length - 2] != 'attachments' ||
      !_attachmentFilePattern.hasMatch(segments.last)) {
    throw const FormatException('Invalid attachment path');
  }
}

String resolveAttachmentPath(String canvasDirectory, String reference) {
  if (!isCanvasAttachmentReference(reference)) {
    throw const FormatException('Invalid canvas attachment reference');
  }
  final directory = _validateDirectoryPath(canvasDirectory, allowEmpty: true);
  final path = [...directory, reference].join('/');
  validateAttachmentPath(path);
  return path;
}

/// Validates a literal root-relative directory, with the root represented by ''.
void validateAttachmentDirectory(String canvasDirectory) {
  _validateDirectoryPath(canvasDirectory, allowEmpty: true);
}

final _attachmentFilePattern = RegExp('^$attachmentLeafPattern\$');
final _uriSchemePattern = RegExp('^[A-Za-z][A-Za-z0-9+.-]*:');
final _drivePrefixPattern = RegExp('^[A-Za-z]:');
final _controlCharactersPattern = RegExp(r'[\u0000-\u001F\u007F-\u009F]');

List<String> _validateDirectoryPath(String path, {required bool allowEmpty}) {
  if (path.isEmpty) {
    if (allowEmpty) return const [];
    throw const FormatException('Invalid attachment path');
  }
  if (path.startsWith('/') ||
      path.endsWith('/') ||
      path.contains(r'\') ||
      _controlCharactersPattern.hasMatch(path) ||
      _uriSchemePattern.hasMatch(path)) {
    throw const FormatException('Invalid attachment path');
  }

  final segments = path.split('/');
  if (segments.any(
    (segment) => segment.isEmpty || segment == '.' || segment == '..' || _drivePrefixPattern.hasMatch(segment),
  )) {
    throw const FormatException('Invalid attachment path');
  }
  return segments;
}
