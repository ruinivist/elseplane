import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';

/// Keeps a portable inventory, materializing only one file at a time.
final class MirrorSource {
  MirrorSource(this._attachments);

  final AttachmentStore _attachments;
  Map<String, String> _files = const {};
  Set<String> _directories = const {};
  Map<String, CanvasDocument> _documents = const {};
  Map<String, Set<String>> _references = const {};
  Set<String> _checkedImages = {};

  Map<String, String> get files => _files;
  Set<String> get directories => _directories;

  Future<void> prepare(CanvasLibrary library, Set<String> changedImages, {bool full = false}) async {
    // Invalidate even cached absences before any operation that can fail.
    if (full) {
      _checkedImages.clear();
    } else {
      _checkedImages.removeAll(changedImages);
    }
    final paths = transferPaths(library, TransferScope.wholeLibrary);
    final files = <String, String>{};
    final references = <String, Set<String>>{};
    final images = <String>{};
    for (final entry in paths.documents.entries) {
      final path = entry.key;
      final document = entry.value;
      if (!full && identical(document, _documents[path])) {
        files[path] = _files[path]!;
        references[path] = _references[path]!;
      } else {
        files[path] = _digest(encodeTransferDocument(document));
        references[path] = transferImagePaths(path, document);
      }
      images.addAll(references[path]!);
    }
    for (final path in images) {
      if (_checkedImages.contains(path)) {
        final digest = _files[path];
        if (digest != null) files[path] = digest;
      } else {
        final bytes = await readTransferImage(_attachments, path);
        if (bytes != null) files[path] = _digest(bytes);
      }
    }

    _directories = validateTransferEntries([
      for (final path in paths.directories) TransferEntry(path: path, kind: TransferEntryKind.directory),
      for (final path in files.keys) TransferEntry(path: path, kind: TransferEntryKind.regularFile),
    ]);
    _files = Map.unmodifiable(files);
    _documents = paths.documents;
    _references = references;
    _checkedImages = images;
  }

  Future<Uint8List> read(String path) async {
    final expected = _files[path];
    if (expected == null) throw FormatException('Unknown mirror path: $path');
    final document = _documents[path];
    final bytes = document == null ? await readTransferImage(_attachments, path) : encodeTransferDocument(document);
    if (bytes == null || _digest(bytes) != expected) {
      _checkedImages.remove(path);
      throw StateError('Mirror source changed: $path');
    }
    return bytes;
  }
}

String _digest(Uint8List bytes) => sha256.convert(bytes).toString();
