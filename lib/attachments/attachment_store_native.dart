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
  Future<void> write(String path, Uint8List bytes) async {
    validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel: $path');
    final file = await _file(path, create: true);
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
  Future<Uint8List> read(String path) async {
    final file = await _file(path);
    final reader = await file.open();
    try {
      final length = await reader.length();
      final message = 'Attachment exceeds $attachmentMaximumLabel: $path';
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

  @override
  Future<Uint8List?> readIfExists(String path) async {
    try {
      return await read(path);
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<void> delete(String path) async {
    final file = await _file(path);
    try {
      await file.delete();
    } on PathNotFoundException {
      // On Linux delete can report a missing file for an inaccessible parent.
      try {
        await file.resolveSymbolicLinks();
      } on PathNotFoundException {
        return;
      }
      rethrow;
    }
  }

  Future<File> _file(String path, {bool create = false}) async {
    validateAttachmentPath(path);
    final segments = path.split('/');
    var current = _root.path;
    for (final segment in segments) {
      final type = FileSystemEntity.typeSync(current, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        if (create) await Directory(current).create();
      } else if (type != FileSystemEntityType.directory) {
        throw FileSystemException('Expected attachment directory', current);
      }
      current = p.join(current, segment);
    }
    // A notFound type can also mean access denied. Let open/delete report the error.
    final file = File(current);
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.file && type != FileSystemEntityType.notFound) {
      throw FileSystemException('Expected regular attachment file', file.path);
    }
    return file;
  }
}
