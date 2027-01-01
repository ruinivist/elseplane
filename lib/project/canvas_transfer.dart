// Defines shared transfer values, codecs, and literal path validation.

import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';

const _canvasDocumentSuffix = '.canvas.json';

/// GitHub's own limit for one file. See docs/specs/size-limits.md.
const int canvasDocumentMaximumBytes = 100 * 1024 * 1024;

enum TransferScope { currentCanvas, wholeLibrary }

final class TransferTree {
  TransferTree({required Map<String, Uint8List> files, Set<String> directories = const {}})
    : files = Map.unmodifiable({for (final entry in files.entries) entry.key: _immutableBytes(entry.value)}),
      directories = Set.unmodifiable(directories) {
    validateTransferEntries([
      for (final path in this.files.keys) TransferEntry(path: path, kind: TransferEntryKind.regularFile),
      for (final path in this.directories) TransferEntry(path: path, kind: TransferEntryKind.directory),
    ]);
  }

  final Map<String, Uint8List> files;
  final Set<String> directories;
}

enum TransferEntryKind { regularFile, directory, unsupported }

final class TransferEntry {
  TransferEntry({required this.path, required this.kind, this.size}) {
    validateTransferPath(path);
  }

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
    : _path = _canvasPathFromName(name),
      _bytes = _immutableBytes(bytes);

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
       skippedCanvases = List.unmodifiable(skippedCanvases) {
    validateTransferEntries([
      for (final path in this.canvases.keys) TransferEntry(path: path, kind: TransferEntryKind.regularFile),
      for (final path in this.attachmentPaths) TransferEntry(path: path, kind: TransferEntryKind.regularFile),
      for (final path in this.directories) TransferEntry(path: path, kind: TransferEntryKind.directory),
    ]);
  }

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

final class TransferMerge {
  TransferMerge({required this.candidate, required this.expectedChangeRevision, required Set<String> overwritePaths})
    : overwritePaths = Set.unmodifiable(overwritePaths);

  final TransferImport candidate;
  final int expectedChangeRevision;
  final Set<String> overwritePaths;
}

final class TransferImportResult {
  TransferImportResult({
    required List<TransferIssue> skippedCanvases,
    required List<String> writtenImagePaths,
    required this.metadataSaved,
    this.failure,
  }) : skippedCanvases = List.unmodifiable(skippedCanvases),
       writtenImagePaths = List.unmodifiable(writtenImagePaths);

  final List<TransferIssue> skippedCanvases;
  final List<String> writtenImagePaths;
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

({Map<String, CanvasDocument> documents, Set<String> directories}) transferPaths(
  CanvasLibrary captured,
  TransferScope scope,
) {
  final documents = <String, CanvasDocument>{};
  final directories = <String>{};
  final canvases = switch (scope) {
    TransferScope.currentCanvas => [captured.current],
    TransferScope.wholeLibrary => captured.files.where((file) => !file.isFolder).toList(),
  };

  if (scope == TransferScope.wholeLibrary) {
    captured.validatePaths();
    directories.addAll(
      captured.files
          .where((file) => file.isFolder)
          .map((file) => captured.path(file.id).map((part) => part.name).join('/')),
    );
  } else {
    for (final folder in captured.path(captured.currentId).where((file) => file.isFolder)) {
      if (folder.name == 'attachments' || folder.name == '.git') {
        throw FormatException('Reserved folder name: ${folder.name}');
      }
      directories.add(captured.path(folder.id).map((part) => part.name).join('/'));
    }
  }

  for (final canvas in canvases) {
    final documentPath = captured.serializedPath(canvas.id);
    validateTransferPath(documentPath);
    documents[documentPath] = canvas.document!;
  }
  return (documents: documents, directories: directories);
}

Uint8List encodeTransferDocument(CanvasDocument document) =>
    utf8.encode(const JsonEncoder.withIndent('  ').convert(document.toJson()));

Set<String> transferImagePaths(String documentPath, CanvasDocument document) {
  final parent = documentPath.split('/')..removeLast();
  final directory = parent.join('/');
  return {
    for (final reference in canvasAttachmentPaths(document.elements)) resolveAttachmentPath(directory, reference),
  };
}

Future<Uint8List?> readTransferImage(AttachmentStore attachments, String path) async {
  final bytes = await attachments.readIfExists(path);
  if (bytes != null) validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel: $path');
  return bytes;
}

/// Encodes the captured library snapshot as direct document JSON and images.
Future<TransferTree> encodeTransfer(
  CanvasLibrary captured,
  AttachmentStore attachments,
  TransferScope scope,
) async {
  final paths = transferPaths(captured, scope);
  final files = <String, Uint8List>{};
  final imagePaths = <String>{};
  for (final entry in paths.documents.entries) {
    final document = encodeTransferDocument(entry.value);
    _validateDocumentSize(document.length, entry.key);
    files[entry.key] = document;
    imagePaths.addAll(transferImagePaths(entry.key, entry.value));
  }

  for (final path in imagePaths.toList()..sort()) {
    final bytes = await readTransferImage(attachments, path);
    if (bytes == null) continue;
    files[path] = bytes;
  }

  return TransferTree(files: files, directories: paths.directories);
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
  final directories = validateTransferEntries(sourceEntries);
  final entriesByPath = {for (final entry in sourceEntries) entry.path: entry};
  final imagePaths = <String>{};
  final documentPaths = <String>[];
  for (final entry in sourceEntries) {
    if (entry.kind == TransferEntryKind.directory) {
      if (entry.size != null && entry.size != 0) {
        throw FormatException('Invalid transfer directory size: ${entry.path}');
      }
      continue;
    }
    final size = entry.size;
    final isDocument = _isCanvasPath(entry.path);
    final isImage = _isAttachmentPath(entry.path);
    if (size == null && (_insideGitMetadata(entry.path) || (!isDocument && !isImage))) {
      throw FormatException('Missing transfer entry size: ${entry.path}');
    }
    if (isImage) {
      validateAttachmentPath(entry.path);
      final segments = entry.path.split('/');
      if (segments.take(segments.length - 2).any((segment) => segment == 'attachments')) {
        throw FormatException('Invalid attachment path: ${entry.path}');
      }
      if (size != null) validateAttachmentSize(size, 'Attachment exceeds $attachmentMaximumLabel: ${entry.path}');
    }
    if (_insideGitMetadata(entry.path)) continue;
    if (isDocument) {
      if (_insideAttachmentNamespace(entry.path)) {
        throw FormatException('Canvas inside attachments namespace: ${entry.path}');
      }
      final fileName = entry.path.split('/').last;
      final name = fileName.substring(0, fileName.length - _canvasDocumentSuffix.length);
      if (name.isEmpty || name.trim().isEmpty) throw FormatException('Invalid canvas path: ${entry.path}');
      if (size != null) _validateDocumentSize(size, entry.path);
      documentPaths.add(entry.path);
    } else if (isImage) {
      imagePaths.add(entry.path);
    }
  }

  Future<Uint8List> read(String path) async {
    final bytes = await source.read(path);
    final declaredSize = entriesByPath[path]!.size;
    if (declaredSize != null && bytes.length != declaredSize) {
      throw FormatException('Transfer entry size mismatch: $path');
    }
    if (imagePaths.contains(path)) {
      validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel: $path');
    } else {
      _validateDocumentSize(bytes.length, path);
    }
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
  final explorerDirectories = directories.where(
    (path) => !_insideGitMetadata(path) && !_insideAttachmentNamespace(path),
  );
  return TransferImport(
    canvases: canvases,
    attachmentPaths: attachmentPaths,
    readAttachment: source.canReadAgain ? read : (path) async => held[path]!,
    directories: explorerDirectories.toSet(),
    skippedCanvases: skipped,
  );
}

void _checkTransferDecodeCurrent(bool Function()? isCurrent) {
  if (isCurrent != null && !isCurrent()) throw const _TransferDecodeCancelled();
}

void _validateDocumentSize(int byteLength, String path) {
  if (byteLength > canvasDocumentMaximumBytes) throw FormatException('Canvas exceeds 100 MiB: $path');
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

String _canvasPathFromName(String name) {
  if (!name.endsWith(_canvasDocumentSuffix)) throw const FormatException('Unsupported transfer file');
  final canvasName = name.substring(0, name.length - _canvasDocumentSuffix.length);
  if (canvasName.isEmpty || canvasName.trim().isEmpty || canvasName.contains('/') || canvasName.contains(r'\')) {
    throw const FormatException('Invalid canvas filename');
  }
  final path = '$canvasName$_canvasDocumentSuffix';
  validateTransferPath(path);
  return path;
}

bool _isCanvasPath(String path) => path.endsWith(_canvasDocumentSuffix);

bool _isAttachmentPath(String path) {
  final segments = path.split('/');
  return segments.length >= 2 && segments[segments.length - 2] == 'attachments';
}

bool _insideGitMetadata(String path) => path.split('/').contains('.git');

bool _insideAttachmentNamespace(String path) => path.split('/').contains('attachments');

/// Validates one literal root-relative transfer path without normalizing it.
void validateTransferPath(String path) {
  if (path.isEmpty) throw const FormatException('Invalid transfer path');
  validateAttachmentDirectory(path);
}

/// Validates exact entries and returns all explicit and implied directories.
Set<String> validateTransferEntries(Iterable<TransferEntry> entries) {
  final seen = <String>{};
  final files = <String>{};
  final directories = <String>{};

  for (final entry in entries) {
    validateTransferPath(entry.path);
    if (!seen.add(entry.path)) throw FormatException('Duplicate transfer path: ${entry.path}');
    if (entry.kind == TransferEntryKind.directory) {
      directories.add(entry.path);
    } else {
      files.add(entry.path);
    }
    final segments = entry.path.split('/');
    for (var length = 1; length < segments.length; length++) {
      directories.add(segments.take(length).join('/'));
    }
  }

  final conflicts = files.intersection(directories).toList()..sort();
  if (conflicts.isNotEmpty) throw FormatException('Conflicting transfer path: ${conflicts.first}');
  return Set.unmodifiable(directories);
}

Uint8List _immutableBytes(Uint8List bytes) => Uint8List.fromList(bytes).asUnmodifiableView();
