import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/portable_paths.dart';

/// Keeps a portable inventory, materializing only one file at a time.
final class MirrorSource {
  MirrorSource(this._attachments);

  final Attachments _attachments;
  Map<String, String> _files = const {};
  Set<String> _directories = const {};

  /// The stored text of each canvas, by path.
  Map<String, String> _canvases = const {};
  Map<String, Set<String>> _references = const {};

  Map<String, String> get files => _files;
  Set<String> get directories => _directories;

  /// Whether the tree lacks a picture or PDF that a canvas uses under [reference].
  bool lacks(String reference) => _references.values.any(
    (paths) => paths.any((path) => attachmentReference(path) == reference && !_files.containsKey(path)),
  );

  /// Decodes and reads only what is new or was missing, unless [full] is set.
  Future<void> prepare(StoredCanvases stored, {bool full = false}) async {
    final canvases = stored.library.canvasPaths.map((path, id) => MapEntry(path, stored.text(id)));
    final files = <String, String>{};
    final references = <String, Set<String>>{};
    final images = <String>{};
    for (final MapEntry(key: path, value: text) in canvases.entries) {
      if (!full && text == _canvases[path]) {
        files[path] = _files[path]!;
        references[path] = _references[path]!;
      } else {
        final document = decodeStoredCanvas(text);
        files[path] = _digest(encodeTransferDocument(document));
        references[path] = transferImagePaths(path, document);
      }
      images.addAll(references[path]!);
    }
    for (final path in images) {
      final known = full ? null : _files[path];
      if (known != null) {
        files[path] = known;
        continue;
      }
      final bytes = await readTransferImage(_attachments, path);
      if (bytes != null) files[path] = _digest(bytes);
    }

    _directories = checkLibraryTree(files: files.keys, folders: stored.library.folderPaths.keys);
    _files = Map.unmodifiable(files);
    _canvases = canvases;
    _references = references;
  }

  Future<Uint8List> read(String path) async {
    final expected = _files[path];
    if (expected == null) throw FormatException('Unknown mirror path: $path');
    final canvas = _canvases[path];
    final bytes = canvas == null
        ? await readTransferImage(_attachments, path)
        : encodeTransferDocument(decodeStoredCanvas(canvas));
    if (bytes == null || _digest(bytes) != expected) throw StateError('Mirror source changed: $path');
    return bytes;
  }
}

String _digest(Uint8List bytes) => sha256.convert(bytes).toString();
