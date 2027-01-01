// Shared library fixtures: a GitHub destination, and in-memory library,
// attachment and project-file stores that record calls and can fail or pause
// them. Keep fakes that model one specific failure beside the test that needs them.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/project/canvas_transfer.dart';

const testGitHubDestination = GitHubDestination(
  accountId: 1,
  repositoryId: 2,
  owner: 'owner',
  repository: 'repo',
  branch: 'main',
);

/// Metadata as older versions saved it, for a library where only canvas `a` has a baseline. That one also holds a hash
/// of its attachment, and canvas `b` has a baseline that is only hashes.
String olderLibraryMetadata(String metadata) {
  final json = jsonDecode(metadata) as Map<String, dynamic>;
  final entries = {for (final entry in (json['entries'] as List).cast<Map<String, dynamic>>()) entry['id']: entry};
  final attachments = {'School/attachments/00000000-0000-4000-8000-000000000000.png': '0' * 64};
  final baseline = (entries['a']!['githubBaseline'] as Map<String, dynamic>)..['attachments'] = attachments;
  entries['b']!['githubBaseline'] = {...baseline, 'document': '0' * 64};
  return jsonEncode(json);
}

/// An import whose attachments are already in memory.
TransferImport testTransferImport({
  required Map<String, CanvasDocument> canvases,
  Map<String, Uint8List> attachments = const {},
  Set<String> directories = const {},
}) => TransferImport(
  canvases: canvases,
  attachmentPaths: attachments.keys.toSet(),
  readAttachment: (path) async => attachments[path]!,
  directories: directories,
  skippedCanvases: const [],
);

/// One call held open by a test. Wait for [started], then complete [release].
class PausedCall {
  final started = Completer<void>();
  final release = Completer<void>();

  Future<void> run() {
    started.complete();
    return release.future;
  }
}

/// Keeps the library in memory. A saved library is what the next load returns.
class TestLibraryStore implements LibraryStore {
  TestLibraryStore([CanvasDocument? document]) : _stored = CanvasLibrary.initial(document);
  TestLibraryStore.withLibrary(CanvasLibrary library) : _stored = library;

  /// Holds nothing until the first save, as on first launch.
  TestLibraryStore.empty();

  CanvasLibrary? _stored;
  CanvasLibrary get library => _stored!;
  set library(CanvasLibrary value) => _stored = value;

  /// The open canvas in the last successful save, or null before one.
  CanvasDocument? persisted;

  /// Every attempted save, including failed ones.
  final writes = <({CanvasLibrary? previous, CanvasLibrary next})>[];
  bool failSaves = false;

  /// Creates the error for each failed save. Real stores never reuse one.
  Object Function() saveError = () => StateError('storage unavailable');
  PausedCall? _pausedSave;

  PausedCall pauseNextSave() => _pausedSave = PausedCall();

  @override
  Future<CanvasLibrary?> load() async => _stored;

  @override
  Future<void> save(CanvasLibrary next, {required CanvasLibrary? previous}) async {
    writes.add((previous: previous, next: next));
    final paused = _pausedSave;
    _pausedSave = null;
    await paused?.run();
    if (failSaves) Error.throwWithStackTrace(saveError(), StackTrace.current);
    _stored = next;
    persisted = next.current.document;
  }
}

class TestAttachmentStore implements AttachmentStore {
  TestAttachmentStore([Map<String, Uint8List> initial = const {}]) : files = {...initial};

  final Map<String, Uint8List> files;

  /// Every attempted read and write, including failed ones.
  final reads = <String>[];
  final writes = <String>[];
  bool Function(String path) failRead = (_) => false;

  /// A failed write keeps its bytes, like a browser file that fails on close.
  bool Function(String path) failWrite = (_) => false;
  PausedCall? _pausedWrite;

  /// The paused write has already stored its bytes.
  PausedCall pauseNextWrite() => _pausedWrite = PausedCall();

  @override
  Future<void> write(String path, Uint8List bytes) async {
    writes.add(path);
    files[path] = bytes;
    final paused = _pausedWrite;
    _pausedWrite = null;
    await paused?.run();
    if (failWrite(path)) throw StateError('write failed');
  }

  @override
  Future<Uint8List?> readIfExists(String path) async {
    reads.add(path);
    if (failRead(path)) throw StateError('read failed');
    return files[path];
  }
}

/// Records the last save and reports it as cancelled. Opening selects nothing.
class TestProjectFiles implements CanvasProjectFiles {
  ({Uint8List bytes, String name, String mimeType})? saved;

  @override
  Future<({String name, Uint8List bytes})?> open() async => null;

  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    saved = (bytes: bytes, name: suggestedName, mimeType: mimeType);
    return false;
  }
}
