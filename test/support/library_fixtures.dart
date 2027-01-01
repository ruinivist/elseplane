// Shared library fixtures: a GitHub destination, and in-memory library,
// attachment and project-file stores that record calls and can fail or pause
// them. Keep fakes that model one specific failure beside the test that needs them.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_import.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/project/canvas_transfer.dart';

const testGitHubDestination = GitHubDestination(
  accountId: 1,
  repositoryId: 2,
  owner: 'owner',
  repository: 'repo',
  branch: 'main',
);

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
  skipped: const [],
);

/// Imports [source] as if the person agreed to the whole plan. [meanwhile] runs between the question and the answer.
Future<ImportPlan> importCanvases(
  LibraryController library,
  TransferImport source, {
  Future<void> Function()? meanwhile,
  GitHubDestination? destination,
}) async {
  final seen = await seeBeforeImport(library);
  final plan = planImport(seen.library, (documents: source.canvases, directories: source.directories));
  await meanwhile?.call();
  return await applyImport(library, source, plan, seen: seen, destination: destination);
}

/// One call held open by a test. Wait for [started], then complete [release].
class PausedCall {
  final started = Completer<void>();
  final release = Completer<void>();

  Future<void> run() {
    started.complete();
    return release.future;
  }
}

/// A canvas or folder to put in a [TestCanvasStore].
typedef TestFile = ({LibraryEntry entry, CanvasDocument? document, CanvasDocument? committed});

/// Pass [committed], the document as GitHub has it, together with [githubBaseline].
TestFile testCanvas(
  String id,
  String name, {
  CanvasDocument? document,
  String? parentId,
  GitHubBaseline? githubBaseline,
  CanvasDocument? committed,
}) => (
  entry: LibraryEntry(id: id, name: name, isFolder: false, parentId: parentId, githubBaseline: githubBaseline),
  document: document ?? CanvasDocument.empty(),
  committed: committed,
);

TestFile testFolder(String id, String name, {String? parentId}) => (
  entry: LibraryEntry(id: id, name: name, isFolder: true, parentId: parentId),
  document: null,
  committed: null,
);

/// Creates, opens and saves a canvas that holds [document].
Future<void> createCanvas(
  LibraryController library,
  String id,
  String name, {
  CanvasDocument? document,
  String? parentId,
}) async {
  await library.create(LibraryEntry(id: id, name: name, isFolder: false, parentId: parentId));
  if (document != null) library.update(document);
  await library.save();
}

/// Keeps the records of a library in memory. Every test window on it follows the rules of the real stores.
class TestCanvasStore extends CanvasStore {
  /// Holds one canvas.
  TestCanvasStore([CanvasDocument? document]) : this.holding([testCanvas('only', 'Untitled', document: document)]);

  /// Opens the first canvas, unless [currentId] names another.
  TestCanvasStore.holding(List<TestFile> files, {String? currentId, GitHubDestination? githubDestination}) {
    final library = CanvasLibrary(
      files: [for (final file in files) file.entry],
      currentId: currentId ?? files.firstWhere((file) => file.document != null).entry.id,
      githubDestination: githubDestination,
    )..validate();
    _records = {
      _list: jsonEncode(library.toJson()),
      for (final (:entry, :document, :committed) in files) ...{
        if (document != null) _key(RecordKind.documents, entry.id): jsonEncode(document.toJson()),
        if (committed != null) _key(RecordKind.committed, entry.id): jsonEncode(committed.toJson()),
      },
    };
  }

  /// Holds nothing until the first save, as on first launch.
  TestCanvasStore.empty();

  static const _list = 'list';
  static String _key(RecordKind kind, String id) => '${kind.name}/$id';

  Map<String, String> _records = {};
  Future<void> _last = Future.value();

  // ---------- What is stored ----------

  CanvasLibrary get library => CanvasLibrary.fromJson(jsonDecode(_records[_list]!));
  LibraryEntry get current => library.file(library.currentId);

  /// The canvas with this ID, or else the one that a new window opens.
  CanvasDocument document([String? id]) => _document(RecordKind.documents, id ?? library.currentId)!;
  CanvasDocument? committed(String id) => _document(RecordKind.committed, id);
  CanvasDocument? _document(RecordKind kind, String id) {
    final text = _records[_key(kind, id)];
    return text == null ? null : CanvasDocument.fromJson(jsonDecode(text));
  }

  /// Every record except claims.
  Map<String, String> get saved => {
    for (final MapEntry(:key, :value) in _records.entries)
      if (!key.startsWith(RecordKind.claims.name)) key: value,
  };

  /// The open canvas once any document was stored, or null before that.
  CanvasDocument? get persisted => _documentWritten ? document() : null;
  var _documentWritten = false;

  // ---------- Recording and failing ----------

  void damage(String id) => _records[_key(RecordKind.documents, id)] = 'damaged';

  /// Loses a record as Chromium does when its file is gone: each transaction that reads it fails as a whole.
  void lose(RecordKind kind, String id) => _lost.add(_key(kind, id));
  final _lost = <String>{};

  /// The records of every attempt to change more than claims, including failed ones: `list`, `documents/a` and so on.
  final writes = <Set<String>>[];

  /// Every record that was read, by the same names.
  final reads = <String>{};
  bool failSaves = false;

  /// Creates the error for each failed save. Real stores never reuse one.
  Object Function() saveError = () => StateError('storage unavailable');
  PausedCall? _pausedSave;

  /// Opening a canvas counts too, because it writes a claim.
  PausedCall pauseNextSave() => _pausedSave = PausedCall();

  @override
  Future<T> transaction<T>(Future<T> Function(StoreRecords records) action, {required bool write}) {
    final result = _last.then((_) async {
      final records = _TestRecords({..._records}, reads, _lost);
      final value = await action(records);
      if (records.metLost) throw StateError('the browser ended the transaction');
      if (!write) return value;
      if (records.written.isNotEmpty) writes.add(records.written);
      final paused = _pausedSave;
      _pausedSave = null;
      await paused?.run();
      if (failSaves) Error.throwWithStackTrace(saveError(), StackTrace.current);
      _records = records.values;
      _lost.removeAll(records.written);
      _documentWritten |= records.written.any((key) => key.startsWith(RecordKind.documents.name));
      return value;
    });
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  final _messages = StreamController<void>.broadcast();

  /// Tells every window to look again. Without it, a test shows what happens when the message is missing.
  void announce() => _messages.add(null);

  @override
  Stream<void> get changedElsewhere => _messages.stream;
  @override
  String? get lastOpened => null;
  @override
  void rememberOpened(String id) {}
}

class _TestRecords implements StoreRecords {
  _TestRecords(this.values, this._reads, this._lost);

  final Map<String, String> values;
  final Set<String> _reads;
  final Set<String> _lost;
  bool metLost = false;
  final written = <String>{};

  String? _read(String key) {
    _reads.add(key);
    if (_lost.contains(key)) {
      metLost = true;
      throw FormatException('lost: $key');
    }
    return values[key];
  }

  void _change(String key, String? text) {
    text == null ? values.remove(key) : values[key] = text;
    if (!key.startsWith(RecordKind.claims.name)) written.add(key);
  }

  @override
  Future<String?> readList() async => _read(TestCanvasStore._list);
  @override
  void writeList(String text) => _change(TestCanvasStore._list, text);
  @override
  Future<String?> read(RecordKind kind, String id) async => _read(TestCanvasStore._key(kind, id));
  @override
  Future<Map<String, String>> readAll(RecordKind kind) async => {
    for (final key in values.keys)
      if (key.startsWith('${kind.name}/')) key.substring(kind.name.length + 1): _read(key)!,
  };
  @override
  void put(RecordKind kind, String id, String text) => _change(TestCanvasStore._key(kind, id), text);
  @override
  void delete(RecordKind kind, String id) => _change(TestCanvasStore._key(kind, id), null);
}

class TestAttachmentStore extends AttachmentStore {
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

  /// Holds each save until it completes.
  Completer<void>? saving;

  @override
  Future<({String name, Uint8List bytes})?> open() async => null;

  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    saved = (bytes: bytes, name: suggestedName, mimeType: mimeType);
    await saving?.future;
    return false;
  }
}
