// Defines shared transfer values and their JSON encoding.

import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/project/portable_paths.dart';

/// GitHub's own limit for one file. See docs/specs/size-limits.md.
const int canvasDocumentMaximumBytes = 100 * 1024 * 1024;

/// Canvases by path, with the folders to keep even when empty.
typedef TransferCanvases = ({Map<String, CanvasDocument> documents, Set<String> directories});

/// One canvas with the folders above it.
TransferCanvases singleTransferCanvas(String path, CanvasDocument document) =>
    (documents: {path: document}, directories: foldersAbove(path).toSet());

/// Checked files ready to export. Nothing that receives one needs to check its paths or sizes again.
final class TransferTree {
  TransferTree({required Map<String, Uint8List> files, Set<String> directories = const {}})
    : files = Map.unmodifiable({for (final entry in files.entries) entry.key: _immutableBytes(entry.value)}),
      directories = Set.unmodifiable(directories) {
    checkLibraryTree(files: this.files.keys, folders: this.directories);
    this.files.forEach((path, bytes) => _validateFileSize(path, portableFileKind(path), bytes.length));
  }

  final Map<String, Uint8List> files;
  final Set<String> directories;
}

enum TransferEntryKind { regularFile, directory, unsupported }

/// One entry as its source lists it. [decodeTransfer] checks the path.
final class TransferEntry {
  const TransferEntry({required this.path, required this.kind, this.size});

  final String path;
  final TransferEntryKind kind;
  final int? size;
}

abstract interface class TransferSource {
  Future<List<TransferEntry>> entries();

  /// Whether [read] is local and repeatable, so an import need not keep every file in memory.
  bool get canReadAgain;

  Future<Uint8List> read(String path);
}

/// A selected standalone document, represented as one root canvas file.
final class StandaloneCanvasTransferSource implements TransferSource {
  StandaloneCanvasTransferSource({required String name, required Uint8List bytes})
    : _path = name,
      _bytes = _immutableBytes(bytes) {
    if (name.contains('/') || portableFileKind(name) != PortableFileKind.canvas) {
      throw const FormatException('Invalid canvas filename');
    }
  }

  final String _path;
  final Uint8List _bytes;

  @override
  bool get canReadAgain => true;

  @override
  Future<List<TransferEntry>> entries() async => [
    TransferEntry(path: _path, kind: TransferEntryKind.regularFile, size: _bytes.length),
  ];

  @override
  Future<Uint8List> read(String path) async {
    if (path != _path) throw FormatException('Unknown transfer path: $path');
    return Uint8List.fromList(_bytes);
  }
}

/// The decoded part of a source that [decodeTransfer] has checked.
final class TransferImport {
  TransferImport({
    required Map<String, CanvasDocument> canvases,
    required Set<String> attachmentPaths,
    required this.readAttachment,
    required Set<String> directories,
    required List<TransferIssue> skippedCanvases,
  }) : canvases = Map.unmodifiable(canvases),
       attachmentPaths = Set.unmodifiable(attachmentPaths),
       directories = Set.unmodifiable(directories),
       skippedCanvases = List.unmodifiable(skippedCanvases);

  final Map<String, CanvasDocument> canvases;

  /// Available attachments that [canvases] refer to, already checked for size and damage.
  final Set<String> attachmentPaths;

  /// Reads one of [attachmentPaths]. Callers should hold one file at a time.
  final Future<Uint8List> Function(String path) readAttachment;
  final Set<String> directories;
  final List<TransferIssue> skippedCanvases;
}

final class TransferIssue {
  const TransferIssue({required this.path, required this.reason});

  final String path;
  final String reason;
}

/// A canvas as it was stored when the person agreed to replace it. An untouched first canvas has no text yet.
typedef ReplacedCanvas = ({String id, String? text});

/// An import, and the canvases of the library that it replaces.
final class TransferMerge {
  TransferMerge({required this.candidate, required Map<String, ReplacedCanvas> overwrites})
    : overwrites = Map.unmodifiable(overwrites);

  final TransferImport candidate;

  /// Each replaced canvas by its path. By the time the import runs, it may hold newer work, or another canvas may have
  /// that path.
  final Map<String, ReplacedCanvas> overwrites;
  Set<String> get overwritePaths => overwrites.keys.toSet();
}

final class TransferImportResult {
  TransferImportResult({
    required List<TransferIssue> skippedCanvases,
    required this.metadataSaved,
    this.failure,
  }) : skippedCanvases = List.unmodifiable(skippedCanvases);

  final List<TransferIssue> skippedCanvases;
  final bool metadataSaved;
  final TransferFailure? failure;
}

enum TransferFailureStage { preparation, imageWrite, publication }

final class TransferFailure {
  const TransferFailure({required this.reason, required this.stage, this.path});

  final String? path;
  final String reason;
  final TransferFailureStage stage;
}

Uint8List encodeTransferDocument(CanvasDocument document) =>
    utf8.encode(const JsonEncoder.withIndent('  ').convert(document.toJson()));

/// Where a tree holds the attachments of the canvas at [documentPath].
Set<String> transferImagePaths(String documentPath, CanvasDocument document) {
  final directory = parentPath(documentPath);
  return {for (final reference in canvasAttachmentPaths(document.elements)) joinPath(directory, reference)};
}

/// Reads the stored file that belongs at [path] in a tree.
Future<Uint8List?> readTransferImage(Attachments attachments, String path) async {
  final bytes = await attachments.read(attachmentReference(path));
  if (bytes != null) validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel: $path');
  return bytes;
}

/// Encodes canvases as JSON files, together with the images they use.
Future<TransferTree> encodeTransfer(TransferCanvases canvases, Attachments attachments) async {
  final files = <String, Uint8List>{};
  final imagePaths = <String>{};
  for (final MapEntry(key: path, value: document) in canvases.documents.entries) {
    files[path] = encodeTransferDocument(document);
    imagePaths.addAll(transferImagePaths(path, document));
  }

  for (final path in imagePaths.toList()..sort()) {
    final bytes = await readTransferImage(attachments, path);
    if (bytes != null) files[path] = bytes;
  }

  return TransferTree(files: files, directories: canvases.directories);
}

/// Validates a source, decodes its supported canvases and checks the attachments they use.
Future<TransferImport> decodeTransfer(
  TransferSource source, {
  int maxConcurrentReads = 1,
  bool Function()? isCurrent,
}) async {
  if (maxConcurrentReads < 1) throw ArgumentError.value(maxConcurrentReads, 'maxConcurrentReads');
  final sourceEntries = await source.entries();
  _checkTransferDecodeCurrent(isCurrent);
  for (final entry in sourceEntries) {
    if (entry.kind == TransferEntryKind.unsupported) {
      throw FormatException('Unsupported transfer entry: ${entry.path}');
    }
    if (entry.size != null && entry.size! < 0) {
      throw FormatException('Invalid transfer entry size: ${entry.path}');
    }
  }
  final directories = checkPortableTree(
    files: sourceEntries.where((entry) => entry.kind == TransferEntryKind.regularFile).map((entry) => entry.path),
    folders: sourceEntries.where((entry) => entry.kind == TransferEntryKind.directory).map((entry) => entry.path),
  );
  final sizes = <String, int?>{};
  final imagePaths = <String>{};
  final documentPaths = <String>[];
  for (final TransferEntry(:path, kind: entryKind, :size) in sourceEntries) {
    if (entryKind == TransferEntryKind.directory) {
      if (size != null && size != 0) throw FormatException('Invalid transfer directory size: $path');
      continue;
    }
    final kind = portableFileKind(path);
    if (size != null) _validateFileSize(path, kind, size);
    sizes[path] = size;
    switch (kind) {
      case PortableFileKind.canvas:
        documentPaths.add(path);
      case PortableFileKind.attachment:
        imagePaths.add(path);
      case PortableFileKind.other:
        if (size == null) throw FormatException('Missing transfer entry size: $path');
    }
  }

  Future<Uint8List> read(String path) async {
    final bytes = await source.read(path);
    final declaredSize = sizes[path];
    if (declaredSize != null && bytes.length != declaredSize) {
      throw FormatException('Transfer entry size mismatch: $path');
    }
    _validateFileSize(path, portableFileKind(path), bytes.length);
    return bytes;
  }

  Future<void> readEach(Iterable<String> paths, void Function(String path, Uint8List bytes) onRead) async {
    final pending = paths.toList()..sort();
    var next = 0;
    var stopped = false;

    Future<void> worker() async {
      try {
        while (!stopped) {
          _checkTransferDecodeCurrent(isCurrent);
          if (next == pending.length) return;
          final path = pending[next++];
          final bytes = await read(path);
          _checkTransferDecodeCurrent(isCurrent);
          if (!stopped) onRead(path, bytes);
        }
      } on Object {
        stopped = true;
        rethrow;
      }
    }

    final workerCount = pending.length < maxConcurrentReads ? pending.length : maxConcurrentReads;
    await Future.wait<void>([for (var index = 0; index < workerCount; index++) worker()], eagerError: true);
    _checkTransferDecodeCurrent(isCurrent);
  }

  final decoded = <String, ({CanvasDocument? document, TransferIssue? issue})>{};
  await readEach(documentPaths, (path, bytes) => decoded[path] = _decodeCanvas(path, bytes));
  final canvases = <String, CanvasDocument>{};
  final skipped = <TransferIssue>[];
  for (final path in documentPaths) {
    final (:document, :issue) = decoded[path]!;
    if (document != null) {
      canvases[path] = document;
    } else {
      skipped.add(issue!);
    }
  }

  final attachmentPaths = {
    for (final entry in canvases.entries) ...transferImagePaths(entry.key, entry.value),
  }.intersection(imagePaths);
  final held = <String, Uint8List>{};
  await readEach(attachmentPaths, (path, bytes) {
    if (!source.canReadAgain) held[path] = bytes;
  });
  return TransferImport(
    canvases: canvases,
    attachmentPaths: attachmentPaths,
    readAttachment: source.canReadAgain ? read : (path) async => held[path]!,
    directories: directories.where((path) => !path.split('/').any(isReservedFolder)).toSet(),
    skippedCanvases: skipped,
  );
}

void _checkTransferDecodeCurrent(bool Function()? isCurrent) {
  if (isCurrent != null && !isCurrent()) throw const _TransferDecodeCancelled();
}

void _validateFileSize(String path, PortableFileKind kind, int byteLength) {
  switch (kind) {
    case PortableFileKind.canvas:
      if (byteLength > canvasDocumentMaximumBytes) throw FormatException('Canvas exceeds 100 MiB: $path');
    case PortableFileKind.attachment:
      validateAttachmentSize(byteLength, 'Attachment exceeds $attachmentMaximumLabel: $path');
    case PortableFileKind.other:
  }
}

final class _TransferDecodeCancelled implements Exception {
  const _TransferDecodeCancelled();
}

({CanvasDocument? document, TransferIssue? issue}) _decodeCanvas(String path, Uint8List bytes) {
  late final String source;
  try {
    source = utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    return (document: null, issue: TransferIssue(path: path, reason: 'Invalid UTF-8'));
  }

  late final Object? json;
  try {
    json = jsonDecode(source);
  } on FormatException {
    return (document: null, issue: TransferIssue(path: path, reason: 'Invalid JSON'));
  }
  if (json case {'version': final int version} when version != CanvasDocument.version) {
    return (document: null, issue: TransferIssue(path: path, reason: 'Unsupported canvas schema'));
  }
  try {
    return (document: CanvasDocument.fromJson(json), issue: null);
  } on FormatException {
    return (document: null, issue: TransferIssue(path: path, reason: 'Invalid canvas schema'));
  }
}

Uint8List _immutableBytes(Uint8List bytes) => Uint8List.fromList(bytes).asUnmodifiableView();
