// Persists attachment bytes in the browser origin-private file system.
// Selected by app composition for the web workspace.

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:web/web.dart';

// ---------- Browser storage ----------

class PlatformAttachmentStore implements AttachmentStore {
  PlatformAttachmentStore({
    Future<FileSystemDirectoryHandle> Function()? rootLookup,
  }) : _rootLookup = rootLookup ?? _lookupRoot;

  final Future<FileSystemDirectoryHandle> Function() _rootLookup;

  // ---------- Public API ----------

  @override
  Future<void> write(String reference, Uint8List bytes) async {
    validateAttachmentReference(reference);
    validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel: $reference');
    final file = await _file(reference, create: true);
    final writable = await file.createWritable().toDart;
    try {
      await writable.write(Uint8List.fromList(bytes).toJS).toDart;
      await writable.close().toDart;
    } on Object catch (error, stackTrace) {
      try {
        await writable.abort().toDart;
      } on Object catch (_) {}
      // In a Wasm build, `rethrow` after an inner `catch` stops the app.
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  @override
  Future<Uint8List?> readIfExists(String reference) async {
    validateAttachmentReference(reference);
    final File file;
    try {
      file = await (await _file(reference, create: false)).getFile().toDart;
    } on Object catch (error) {
      if (_isNotFound(error)) return null;
      rethrow;
    }
    validateAttachmentSize(file.size, 'Attachment exceeds $attachmentMaximumLabel: $reference');
    final bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
    validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel: $reference');
    return bytes;
  }

  // ---------- Private helpers ----------

  Future<FileSystemFileHandle> _file(String reference, {required bool create}) async {
    final [folder, name] = reference.split('/');
    final root = await _rootLookup();
    final directory = await root.getDirectoryHandle(folder, FileSystemGetDirectoryOptions(create: create)).toDart;
    return await directory.getFileHandle(name, FileSystemGetFileOptions(create: create)).toDart;
  }

  static Future<FileSystemDirectoryHandle> _lookupRoot() => window.navigator.storage.getDirectory().toDart;

  static bool _isNotFound(Object error) => error.isA<DOMException>() && (error as DOMException).name == 'NotFoundError';
}
