// Holds the open canvas, saves it, and runs every file action on the library.
// Used by Workspace, file presentation, GitHub sync and publishing.

import 'dart:async';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/project/demo_canvas.dart';
import 'package:elseplane/project/portable_paths.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

/// Whether this window still has the canvas it shows.
enum OpenCanvasState {
  open,

  /// Another window opened the canvas later.
  taken,

  /// Another window deleted the canvas.
  deleted,
}

/// What a person looks at while agreeing to delete something.
typedef SeenLibrary = ({CanvasLibrary library, StoredCanvases? stored, Claim? claim});

/// The open canvas is the only thing that may be unsaved. The store decides whether this window may still save it.
class LibraryController extends ChangeNotifier {
  LibraryController({
    required this._store,
    required this._attachments,
    required this._files,
    this._endField,
    this._report,
  }) {
    _stored = _document;
    _changedElsewhere = _store.changedElsewhere.listen((_) => unawaited(look()));
  }

  final CanvasStore _store;
  final Attachments _attachments;
  final CanvasProjectFiles _files;

  /// Passes on what the open field or a moving view still holds back.
  final VoidCallback? _endField;
  final ValueChanged<String>? _report;
  late final StreamSubscription<void> _changedElsewhere;

  // ---------- State ----------

  CanvasLibrary _library = CanvasLibrary.initial();
  late String _openId = _library.currentId;
  late String _openPath = _library.canvasPath(_openId);
  CanvasDocument _document = CanvasDocument.empty();

  /// The last stored version of the open canvas. There is unsaved work whenever [_document] is another object. An
  /// untouched first canvas counts as stored, until a file action needs it in the library.
  CanvasDocument? _stored;
  CanvasDocument? _committed;

  /// The canvas that this window opened last. The open canvas is another one until it is stored for the first time.
  Claim? _claim;
  Claim? get claim => _claim;
  bool get _isStored => _claim?.canvasId == _openId;
  OpenCanvasState _state = OpenCanvasState.open;

  Future<void> _lastTurn = Future.value();
  Timer? _saveTimer;
  Object? _saveError;
  var _disposed = false;
  final _contentSaved = StreamController<void>.broadcast(sync: true);

  /// The list as this window last read it, which holds the open canvas even before that is stored.
  CanvasLibrary get library => _library;
  String get openId => _openId;

  /// Where an export holds the open canvas.
  String get openPath => _openPath;

  /// The open canvas with everything that is not saved yet.
  CanvasDocument get document => _document;

  /// Once the canvas is taken or deleted, it holds no unsaved work and ignores edits.
  OpenCanvasState get state => _state;

  /// The open canvas as GitHub has it. Null without a GitHub baseline.
  CanvasDocument? get committed => _committed;

  /// Set while the open canvas cannot be saved in the background.
  Object? get saveError => _saveError;

  /// Fires after canvases or folders were stored, but not when another canvas opens.
  Stream<void> get contentSaved => _contentSaved.stream;

  /// Every canvas as stored, without unsaved work. Null if nothing is saved yet.
  Future<StoredCanvases?> readStored() => _store.readAll();

  /// What [delete] needs. Call it before asking, because another window may save newer work meanwhile.
  Future<SeenLibrary> see() async {
    final (library, claim) = (_library, _claim);
    return (library: library, stored: await readStored(), claim: claim);
  }

  // ---------- Opening ----------

  /// Opens the canvas this window had last. If nothing is saved yet, continues with an empty one.
  Future<void> load() => _inTurn(() async {
    if (await _store.open(null) case final opened?) _show(opened.library, opened.canvas);
    _notify();
  });

  /// Saves the open canvas and opens another one. If either fails, the open one stays. Takes a canvas back that another
  /// window opened.
  Future<void> openCanvas(String id) => _inTurn(() async {
    await _saveAll();
    if (id == _openId && _state == OpenCanvasState.open) return;
    final opened = await _store.open(id, leaving: _claim);
    if (opened == null) {
      await _look();
      throw const LibraryRefusal('This no longer exists.');
    }
    _show(opened.library, opened.canvas, keepEqual: true);
    _notify();
  });

  /// With [keepEqual], the same canvas with the same content keeps its document object, and so its editor and Undo.
  void _show(CanvasLibrary library, OpenedCanvas canvas, {bool keepEqual = false}) {
    final keep = keepEqual && canvas.claim.canvasId == _openId && canvas.document.hasSameContentAs(_document);
    _claim = canvas.claim;
    _openId = canvas.claim.canvasId;
    _state = OpenCanvasState.open;
    if (!keep) _document = canvas.document;
    _stored = _document;
    _committed = canvas.committed;
    _updateLibrary(library);
  }

  void _updateLibrary(CanvasLibrary latest) {
    _library = _isStored ? latest : _withOpen(latest);
    // Another window may have deleted the open canvas. It keeps its last path.
    if (_library.hasCanvas(_openId)) _openPath = _library.canvasPath(_openId);
  }

  /// Adds the open canvas under a name that is still free, outside all folders if its own is gone.
  CanvasLibrary _withOpen(CanvasLibrary latest) {
    final folder = latest.folderPaths[parentPath(_openPath)];
    final name = latest.freeName(canvasNameFromPath(_openPath), folder);
    return latest.add(LibraryEntry(id: _openId, name: name, isFolder: false, parentId: folder));
  }

  // ---------- Other windows ----------

  /// Reads the list again and checks whether this window still has its canvas. Returns false if that fails. The next
  /// look or save then shows what changed.
  Future<bool> look() async {
    var seen = true;
    try {
      await _inTurn(_look);
    } on Object catch (error) {
      debugPrint('Could not look at the library again: $error');
      seen = false;
    }
    if (!identical(_document, _stored)) await autosave();
    return seen;
  }

  Future<void> _look() async {
    final seen = await _store.look(_claim);
    if (seen == null) {
      if (_claim == null) return;
      throw StateError('The library no longer exists');
    }
    final (:library, :state) = seen;
    if (!_isStored || state == ClaimState.mine) {
      final before = _library;
      await _follow(library);
      if (!_library.isSameAs(before)) _notify();
      return;
    }

    // Free means that the other window moved on, or that an import replaced the canvas.
    ({CanvasLibrary library, OpenedCanvas canvas})? back;
    if (state == ClaimState.free) {
      try {
        back = await _store.open(_openId, onlyIfFree: true);
      } on FormatException {
        // Nobody can read the original any more, but the unsaved work still needs a place.
        if (_document.hasSameContentAs(_stored!)) rethrow;
      }
    }

    // Nothing waits from here on, so an edit is either part of the unsaved work or comes too late.
    _endField?.call();
    final replaced = back != null && !back.canvas.document.hasSameContentAs(_stored!);
    final reason = state == ClaimState.deleted
        ? 'deleted'
        : replaced
        ? 'replaced'
        : 'opened';
    _updateLibrary(library);
    if (!_document.hasSameContentAs(_stored!)) {
      // Storing the copy lets go of the original.
      if (back != null) _claim = back.canvas.claim;
      _continueInCopy(library);
      _report?.call(
        'This canvas was $reason in another window. Your unsaved changes are in “${_library.file(_openId).name}”.',
      );
    } else if (back != null) {
      final wasOpen = _state == OpenCanvasState.open;
      _show(back.library, back.canvas, keepEqual: true);
      if (replaced && wasOpen) _report?.call('This canvas was replaced in another window.');
    } else {
      _state = state == ClaimState.deleted ? OpenCanvasState.deleted : OpenCanvasState.taken;
      // Only the view may have moved, which is not worth a copy.
      _stored = _document;
      _saveError = null;
    }
    _notify();
  }

  /// Takes over the latest list while this window keeps its canvas, which another window may have committed to GitHub.
  Future<void> _follow(CanvasLibrary latest) async {
    final before = _library.find(_openId)?.githubBaseline;
    _updateLibrary(latest);
    final after = _library.find(_openId)?.githubBaseline;
    if (after == null || after.path == before?.path && after.destination.isSameBranch(before!.destination)) return;
    _committed = await _store.readCommitted(_openId);
  }

  /// Turns the unsaved work into a new canvas beside the one that this window lost. Saving stores it like a first canvas.
  void _continueInCopy(CanvasLibrary library) {
    _openId = const Uuid().v4();
    _openPath = joinPath(parentPath(_openPath), '${canvasNameFromPath(_openPath)} copy$canvasFileSuffix');
    // Another object, so that the editor starts afresh.
    _document = _document.copyWith();
    _stored = _committed = null;
    _updateLibrary(library);
  }

  // ---------- Saving ----------

  /// Takes each change of the open canvas and saves it 0.3 seconds after the last one.
  void update(CanvasDocument next) {
    if (_disposed || _state != OpenCanvasState.open) return;
    final untouched = !_isStored && identical(_document, _stored) && next.hasSameContentAs(_document);
    _document = next;
    if (untouched) {
      // Moving around a canvas that was never stored is no reason to store it.
      _stored = next;
    } else {
      _saveAfter(const Duration(milliseconds: 300));
    }
  }

  void _saveAfter(Duration delay) {
    _saveTimer?.cancel();
    _saveTimer = Timer(delay, () {
      _saveTimer = null;
      unawaited(autosave());
    });
  }

  /// The open canvas with what the open field still held back, which ends the field.
  CanvasDocument captureDocument() {
    _endField?.call();
    return _document;
  }

  /// Saves without anyone waiting for the result, and reports a failure in [saveError]. An open field stays open.
  Future<void> autosave() async {
    try {
      await _inTurn(_saveAll);
    } on Object catch (error) {
      _saveError = error;
      _notify();
    }
  }

  /// Ends the open field and returns when nothing is unsaved, including edits made meanwhile. After a failure, tries
  /// again in 5 seconds.
  Future<void> save() {
    _endField?.call();
    return _inTurn(_saveAll);
  }

  /// Runs one operation at a time, so that none meets a canvas that another one is just opening or losing.
  Future<void> _inTurn(Future<void> Function() operation) {
    final turn = _lastTurn.then((_) => operation());
    _lastTurn = turn.then((_) {}, onError: (Object _) {});
    return turn;
  }

  Future<void> _saveAll() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      while (!identical(_document, _stored)) {
        final document = _document;
        if (!_isStored) {
          await _storeFirst(document);
        } else if (await _store.saveDocument(_claim!, document)) {
          _stored = document;
        } else {
          // Continues with a copy, or with nothing left to save.
          await _look();
          continue;
        }
        _contentSaved.add(null);
      }
    } on Object {
      // A newer edit may already have its own, earlier save waiting.
      if (!_disposed && _saveTimer == null) _saveAfter(const Duration(seconds: 5));
      rethrow;
    }
    _saveTimer?.cancel();
    _saveTimer = null;
    _saveError = null;
    _notify();
  }

  Future<void> _storeFirst(CanvasDocument document) async {
    final id = _openId;
    final (:library, :opened) = await _store.change(
      (latest) => LibraryChange(
        latest == null ? _library : _withOpen(latest),
        documents: {id: document},
        open: id,
      ),
      leaving: _claim,
    );
    _claim = opened!.claim;
    _stored = document;
    _updateLibrary(library);
  }

  // ---------- File actions ----------

  /// Opens a new canvas, unless [open] is false.
  Future<void> create(LibraryEntry entry, {bool open = true}) => _change((library) {
    _checkName(library, entry.name, entry.parentId, isFolder: entry.isFolder);
    return LibraryChange(
      library.add(entry.copyWith(name: entry.name.trim())),
      documents: {if (!entry.isFolder) entry.id: CanvasDocument.empty()},
      open: open && !entry.isFolder ? entry.id : null,
    );
  });

  Future<void> rename(String id, String name) => _change((library) {
    final file = library.file(id);
    _checkName(library, name, file.parentId, exceptId: id, isFolder: file.isFolder);
    return LibraryChange(library.replace(file.copyWith(name: name.trim())));
  });

  Future<void> move(String id, {required String? parentId, String? beforeId}) =>
      _change((library) => LibraryChange(library.move(id, parentId: parentId, beforeId: beforeId)));

  /// Deletes a canvas or a folder with everything in it, unless another window added something or saved newer work since
  /// [seen]. If the open canvas goes too, opens the first one left, or a new one.
  Future<void> delete(String id, {required SeenLibrary seen}) async {
    try {
      await _change((library) => _deletion(library, id, seen));
    } on CanvasChanged {
      final kind = seen.library.file(id).isFolder ? 'folder' : 'canvas';
      throw LibraryRefusal('This $kind changed in another window. Check it and delete it again.');
    }
  }

  LibraryChange _deletion(CanvasLibrary library, String id, SeenLibrary seen) {
    final deleted = library.idsWithin(library.file(id).id);
    if (!seen.library.idsWithin(id).containsAll(deleted)) throw const CanvasChanged();
    var remaining = library.copyWith(files: library.files.where((file) => !deleted.contains(file.id)).toList());
    final blank = remaining.canvases.isEmpty
        ? LibraryEntry(id: const Uuid().v4(), name: remaining.freeName('Untitled'), isFolder: false)
        : null;
    if (blank != null) remaining = remaining.add(blank);
    final open = remaining.hasCanvas(_openId) ? _openId : remaining.canvases.first.id;
    return LibraryChange(
      remaining.hasCanvas(remaining.currentId) ? remaining : remaining.copyWith(currentId: open),
      documents: {?blank?.id: CanvasDocument.empty()},
      expected: {
        for (final canvas in library.canvases)
          if (deleted.contains(canvas.id)) canvas.id: ?_seenText(canvas.id, seen),
      },
      open: deleted.contains(_openId) ? open : null,
    );
  }

  /// The stored text that the person saw. As long as this window has kept its canvas, that is what it stored last.
  String? _seenText(String id, SeenLibrary seen) {
    if (id == _openId && _state == OpenCanvasState.open && _claim == seen.claim) return encodeStoredCanvas(_stored!);
    final stored = seen.stored;
    return stored != null && stored.library.hasCanvas(id) ? stored.text(id) : null;
  }

  void _checkName(CanvasLibrary library, String name, String? parentId, {required bool isFolder, String? exceptId}) {
    final error = library.nameError(name, parentId, exceptId: exceptId, isFolder: isFolder);
    if (error != null) throw FormatException(error);
  }

  Future<void> setGitHubDestination(GitHubDestination destination) =>
      _change((library) => LibraryChange(library.copyWith(githubDestination: destination)));

  /// Records that GitHub has [document]. Does nothing if the canvas was deleted meanwhile.
  Future<void> saveGitHubBaseline(String id, GitHubBaseline baseline, CanvasDocument document) => _change((library) {
    if (!library.hasCanvas(id)) return LibraryChange(library);
    return LibraryChange(
      library.replace(library.file(id).copyWith(githubBaseline: baseline)),
      committed: {id: document},
    );
  });

  /// Runs one file action on the latest list, after saving the open canvas. If either fails, nothing changes. Throws a
  /// [LibraryRefusal] if [apply] throws a [FormatException].
  Future<void> _change(LibraryChange Function(CanvasLibrary library) apply) => _inTurn(() async {
    if (!_isStored) _stored = null;
    await _saveAll();
    late LibraryChange change;
    final ({CanvasLibrary library, OpenedCanvas? opened}) result;
    try {
      result = await _store.change((latest) {
        if (latest == null) throw StateError('The library no longer exists');
        try {
          return change = apply(latest);
        } on FormatException catch (error) {
          throw LibraryRefusal(error.message);
        }
      }, leaving: _claim);
    } on Exception catch (error, stackTrace) {
      // Another window may have changed what the person sees.
      if (error is LibraryRefusal || error is CanvasChanged) await _look();
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (result.opened case final opened?) {
      _show(result.library, opened);
    } else {
      await _follow(result.library);
      _committed = change.committed[_openId] ?? _committed;
      if (!_library.hasCanvas(_openId)) await _look();
    }
    // At once: until the editor is replaced, it would report its edits for the canvas that just opened.
    _notify();
    _contentSaved.add(null);
  });

  // ---------- Transfers ----------

  Future<TransferSource?> readTransferSource() async {
    final selected = await _files.open();
    return selected == null ? null : transferSourceFromFile(name: selected.name, bytes: selected.bytes);
  }

  Future<TransferMerge> previewTransferImport(TransferImport candidate) async {
    await look();
    await save();
    final overwrites = _merge(_library, candidate).overwrites;
    final stored = overwrites.isEmpty ? null : await readStored();
    return TransferMerge(
      candidate: candidate,
      overwrites: overwrites.map((path, id) {
        final isStored = stored != null && stored.library.hasCanvas(id);
        return MapEntry(path, (id: id, text: isStored ? stored.text(id) : null));
      }),
    );
  }

  /// Adds the canvases and folders of [merge] to the library. It replaces only the canvases that [merge] names, and only
  /// while they hold what they held then.
  Future<TransferImportResult> importTransfer(TransferMerge merge, {GitHubDestination? githubDestination}) async {
    final candidate = merge.candidate;
    TransferImportResult result({bool saved = false, TransferFailure? failure}) => TransferImportResult(
      skippedCanvases: candidate.skippedCanvases,
      metadataSaved: saved,
      failure: failure,
    );

    await save();
    if (candidate.canvases.isEmpty &&
        _merge(_library, candidate).change.library.files.length == _library.files.length) {
      return result();
    }
    return await _attachments.holdAdded(() async {
      try {
        final documents = await _storeAttachments(candidate);
        // Another window may have taken the open canvas meanwhile. The import must not take it back.
        await look();
        await _change((library) {
          final (:change, :overwrites) = _merge(
            library,
            candidate,
            documents: documents,
            githubDestination: githubDestination,
          );
          if (overwrites.entries.any((entry) => merge.overwrites[entry.key]?.id != entry.value)) {
            throw const CanvasChanged();
          }
          return LibraryChange(
            change.library,
            documents: change.documents,
            expected: {for (final (:id, :text) in merge.overwrites.values) id: ?text},
            committed: change.committed,
            open: change.open,
          );
        });
        return result(saved: true);
      } on _AttachmentNotStored catch (error) {
        return result(
          failure: TransferFailure(
            reason: 'Image write failed',
            path: error.path,
            stage: TransferFailureStage.imageWrite,
          ),
        );
      } on Object catch (error) {
        return result(
          failure: TransferFailure(
            reason: error is CanvasChanged ? 'Library changed during import' : 'Library save failed',
            stage: TransferFailureStage.publication,
          ),
        );
      }
    });
  }

  /// Stores the attachments of [candidate] and returns its documents. Where a name already holds another file, the
  /// documents that use it get the name that the new file was stored under.
  Future<Map<String, CanvasDocument>> _storeAttachments(TransferImport candidate) async {
    final documents = {...candidate.canvases};
    late final imagePaths = {
      for (final MapEntry(key: canvas, value: document) in candidate.canvases.entries)
        canvas: transferImagePaths(canvas, document),
    };
    for (final path in candidate.attachmentPaths.toList()..sort()) {
      try {
        final reference = attachmentReference(path);
        final used = await _attachments.adopt(reference, await candidate.readAttachment(path));
        if (used == reference) continue;
        for (final MapEntry(key: canvas, value: paths) in imagePaths.entries) {
          if (!paths.contains(path)) continue;
          documents[canvas] = renameAttachment(documents[canvas]!, from: reference, to: used);
        }
      } on Object {
        throw _AttachmentNotStored(path);
      }
    }
    return documents;
  }

  /// Opens the open canvas again if the import replaces it.
  ({LibraryChange change, Map<String, String> overwrites}) _merge(
    CanvasLibrary current,
    TransferImport candidate, {
    GitHubDestination? githubDestination,
    Map<String, CanvasDocument>? documents,
  }) {
    final folderIds = current.folderPaths;
    final canvasIds = current.canvasPaths;
    final overwrites = {
      for (final path in candidate.canvases.keys) path: ?canvasIds[path],
    };
    final directoryPaths = {
      ...candidate.directories,
      for (final path in [...candidate.directories, ...candidate.canvases.keys]) ...foldersAbove(path),
    };

    var library = current;
    // A folder sorts before everything inside it.
    for (final path in directoryPaths.toList()..sort()) {
      if (folderIds.containsKey(path)) continue;
      final id = folderIds[path] = const Uuid().v4();
      library = library.add(
        LibraryEntry(id: id, name: path.split('/').last, isFolder: true, parentId: folderIds[parentPath(path)]),
      );
    }

    final imported = <String, CanvasDocument>{};
    final committed = <String, CanvasDocument>{};
    for (final path in candidate.canvases.keys.toList()..sort()) {
      final id = canvasIds[path] ?? const Uuid().v4();
      if (!canvasIds.containsKey(path)) {
        library = library.add(
          LibraryEntry(
            id: id,
            name: canvasNameFromPath(path),
            isFolder: false,
            parentId: folderIds[parentPath(path)],
          ),
        );
      }
      imported[id] = (documents ?? candidate.canvases)[path]!;
      if (githubDestination != null) {
        library = library.replace(
          library.file(id).copyWith(githubBaseline: (destination: githubDestination, path: path)),
        );
        // The baseline keeps the document as GitHub has it.
        committed[id] = candidate.canvases[path]!;
      }
    }
    library.validatePaths();
    return (
      change: LibraryChange(
        library,
        documents: imported,
        committed: committed,
        open: _state == OpenCanvasState.open && imported.containsKey(_openId) ? _openId : null,
      ),
      overwrites: overwrites,
    );
  }

  /// Exports the open canvas, including unsaved work.
  Future<bool> exportCanvas() => _export(singleTransferCanvas(_openPath, captureDocument()), 'canvas.elseplane.zip');

  /// Exports every canvas as stored, and the open one including unsaved work.
  Future<bool> exportLibrary() async {
    final live = _state == OpenCanvasState.open ? {_openId: captureDocument()} : const <String, CanvasDocument>{};
    final stored = await readStored();
    final library = switch (stored) {
      null => _library,
      final stored => _isStored ? stored.library : _withOpen(stored.library),
    };
    return await _export((
      documents: library.canvasPaths.map((path, id) => MapEntry(path, live[id] ?? stored!.document(id))),
      directories: library.folderPaths.keys.toSet(),
    ), 'library.elseplane.zip');
  }

  Future<bool> _export(TransferCanvases canvases, String name) async {
    final tree = await encodeTransfer(canvases, _attachments);
    return await _files.save(encodeTransferZip(tree), suggestedName: name, mimeType: 'application/zip');
  }

  Future<void> createDemo() async {
    if (!kDebugMode) throw UnsupportedError('Demo is only available in debug builds');
    await save();
    final document = (await _storeAttachments(await loadDemoCanvas()))['Demo.canvas.json']!;
    final id = const Uuid().v4();
    await _change(
      (library) => LibraryChange(
        library.add(LibraryEntry(id: id, name: library.freeName('Demo'), isFolder: false)),
        documents: {id: document},
        open: id,
      ),
    );
  }

  // ---------- Lifetime ----------

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    unawaited(_changedElsewhere.cancel());
    unawaited(_inTurn(_saveAll).catchError((Object error) => debugPrint('Could not save canvas on disposal: $error')));
    super.dispose();
  }
}

/// A file action that the latest list does not allow. The person reads [message].
final class LibraryRefusal extends FormatException {
  const LibraryRefusal(super.message);
}

final class _AttachmentNotStored implements Exception {
  const _AttachmentNotStored(this.path);

  final String path;
}
