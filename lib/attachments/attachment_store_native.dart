// Persists attachment bytes beneath the private desktop media directory.

import 'dart:io';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class FileAttachmentStore implements AttachmentStore {
  FileAttachmentStore(this._root);

  final Directory _root;

  @override
  Future<void> write(String reference, Uint8List bytes) async {
    validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel: $reference');
    final file = await _file(reference, create: true);
    final temporary = File('${file.path}.${const Uuid().v4()}.tmp');
    await temporary.create(exclusive: true);
    try {
      final writer = await temporary.open(mode: FileMode.write);
      try {
        await writer.writeFrom(bytes);
        await writer.flush();
      } on Object catch (_) {
        try {
          await writer.close();
        } on Object catch (_) {}
        rethrow;
      }
      await writer.close();
      await temporary.rename(file.path);
    } on Object catch (_) {
      try {
        await temporary.delete();
      } on Object catch (_) {}
      rethrow;
    }
  }

  @override
  Future<Uint8List?> readIfExists(String reference) async {
    try {
      return await _read(reference);
    } on PathNotFoundException {
      return null;
    }
  }

  Future<Uint8List> _read(String reference) async {
    final file = await _file(reference);
    final reader = await file.open();
    try {
      final length = await reader.length();
      final message = 'Attachment exceeds $attachmentMaximumLabel: $reference';
      validateAttachmentSize(length, message);
      final bytes = Uint8List(length);
      var offset = 0;
      while (offset < length) {
        final count = await reader.readInto(bytes, offset);
        if (count == 0) throw FileSystemException('Truncated attachment', file.path);
        offset += count;
      }
      final extra = await reader.readByte() != -1;
      validateAttachmentSize(offset + (extra ? 1 : 0), message);
      if (extra) throw FileSystemException('Attachment grew during read', file.path);
      return bytes;
    } finally {
      await reader.close();
    }
  }

  Future<File> _file(String reference, {bool create = false}) async {
    validateAttachmentReference(reference);
    final file = File(p.join(_root.path, reference));
    for (final directory in [_root, file.parent]) {
      final type = FileSystemEntity.typeSync(directory.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        if (create) await directory.create();
      } else if (type != FileSystemEntityType.directory) {
        throw FileSystemException('Expected attachment directory', directory.path);
      }
    }
    // A notFound type can also mean access denied. Let open report the error.
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.file && type != FileSystemEntityType.notFound) {
      throw FileSystemException('Expected regular attachment file', file.path);
    }
    return file;
  }
}
