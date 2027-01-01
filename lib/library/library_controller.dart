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

/// The open canvas is the only thing that may be unsaved. The store decides whether this window may still save it.
class LibraryController extends ChangeNotifier {
  LibraryController({
    required CanvasStore store,
    required Attachments attachments,
    required CanvasProjectFiles files,
  }) : // Public names cannot use private initializing formals.
       // Public named parameters must stay separate from private fields.
       // ignore: prefer_initializing_formals
       _store = store,
       // Public names cannot use private initializing formals.
       // ignore: prefer_initializing_formals
       _attachments = attachments,
       // Public names cannot use private initializing formals.
       // ignore: prefer_initializing_formals
       _files = files;

  final CanvasStore _store;
  final Attachments _attachments;
  final CanvasProjectFiles _files;

  // ---------- State ----------

  CanvasLibrary _library = CanvasLibrary.initial();
  late String _openId = _library.currentId;
  late String _openPath = _library.canvasPath(_openId);
  CanvasDocument _document = CanvasDocument.empty;

  /// The last stored version of the open canvas. There is unsaved work whenever [_document] is another object.
  CanvasDocument _stored = CanvasDocument.empty;
  CanvasDocument? _committed;

  /// Null until the open canvas is stored for the first time.
  Claim? _claim;

  Future<void>? _saving;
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

  /// The open canvas as GitHub has it. Null without a GitHub baseline.
  CanvasDocument? get committed => _committed;

  /// Set while the open canvas cannot be saved in the background.
  Object? get saveError => _saveError;

  /// Fires after canvases or folders were stored, but not when another canvas opens.
  Stream<void> get contentSaved => _contentSaved.stream;

  /// Every canvas as stored, without unsaved work. Null if nothing is saved yet.
  Future<StoredCanvases?> readStored() => _store.readAll();

  // ---------- Opening ----------

  /// Opens the canvas this window had last. If nothing is saved yet, continues with an empty one.
  Future<void> load() async {
    if (await _store.open(null) case final opened?) _show(opened.library, opened.canvas, opened.canvas.document);
    _notify();
  }

  /// Saves the open canvas and opens another one. If either fails, the open one stays.
  Future<void> openCanvas(String id) async {
    await save();
    if (id == _openId) return;
    final opened = await _store.open(id, leaving: _claim);
    if (opened == null) throw StateError('This canvas no longer exists.');
    _show(opened.library, opened.canvas, opened.canvas.document);
    _notify();
  }

  void _show(CanvasLibrary library, OpenedCanvas canvas, CanvasDocument document) {
    _claim = canvas.claim;
    _openId = canvas.claim.canvasId;
    _stored = canvas.document;
    _document = document;
    _committed = canvas.committed;
    _updateLibrary(library);
  }

  void _updateLibrary(CanvasLibrary library) {
    _library = library;
    // Another window may have deleted the open canvas. It keeps its last path.
    if (library.hasCanvas(_openId)) _openPath = library.canvasPath(_openId);
  }

  // ---------- Saving ----------

  /// Takes each change of the open canvas and saves it 0.3 seconds after the last one.
  void update(CanvasDocument next) {
    if (_disposed) return;
    final untouched = _claim == null && identical(_document, _stored) && next.hasSameContentAs(_stored);
    _document = next;
    if (untouched) {
      // Moving around a canvas that was never stored is no reason to store it.
      _stored = next;
    } else {
      _scheduleSave();
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () => unawaited(autosave()));
  }

  /// Saves without anyone waiting for the result, and reports a failure in [saveError].
  Future<void> autosave() async {
    try {
      await save();
    } on Object catch (error) {
      _saveError = error;
      _notify();
    }
  }

  /// Returns when nothing is unsaved, including edits made meanwhile. After a failure, tries again in 5 seconds.
  Future<void> save() => _saving ??= Future.microtask(_saveAll);

  Future<void> _saveAll() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      while (!identical(_document, _stored)) {
        final (claim, document) = (_claim, _document);
        if (claim == null) {
          await _write(LibraryChange.new);
        } else if (await _store.saveDocument(claim, document)) {
          if (claim == _claim) _stored = document;
          _contentSaved.add(null);
        } else if (claim == _claim) {
          throw StateError('Could not save canvas');
        }
      }
    } on Object {
      // A newer edit may already have its own, earlier save waiting.
      if (!_disposed) _saveTimer ??= Timer(const Duration(seconds: 5), () => unawaited(autosave()));
      rethrow;
    } finally {
      _saving = null;
    }
    _saveTimer?.cancel();
    _saveTimer = null;
    _saveError = null;
    _notify();
  }

  // ---------- File actions ----------

  /// Opens a new canvas, unless [open] is false.
  Future<void> create(LibraryEntry entry, {bool open = true}) => _change((library) {
    _checkName(library, entry.name, entry.parentId, isFolder: entry.isFolder);
    return LibraryChange(
      library.add(entry.copyWith(name: entry.name.trim())),
      documents: {if (!entry.isFolder) entry.id: CanvasDocument.empty},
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

  /// Deletes a canvas or a folder with everything in it. If the open canvas goes too, opens the first one left, or a
  /// new one.
  Future<void> delete(String id) => _change((library) {
    final files = library.files.where((entry) => !library.path(entry.id).any((part) => part.id == id)).toList();
    var remaining = library.copyWith(files: files);
    final blank = remaining.canvases.isEmpty
        ? LibraryEntry(id: const Uuid().v4(), name: remaining.freeName('Untitled'), isFolder: false)
        : null;
    if (blank != null) remaining = remaining.add(blank);
    final open = remaining.hasCanvas(_openId) ? _openId : remaining.canvases.first.id;
    return LibraryChange(
      remaining.hasCanvas(remaining.currentId) ? remaining : remaining.copyWith(currentId: open),
      documents: {?blank?.id: CanvasDocument.empty},
      open: open == _openId ? null : open,
    );
  });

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

  /// Runs one file action on the latest list, after saving the open canvas. If either fails, nothing changes.
  Future<void> _change(LibraryChange Function(CanvasLibrary library) apply) async {
    await save();
    await _write(apply);
  }

  /// Also stores the open canvas if that has never happened, under a name that is still free.
  Future<void> _write(LibraryChange Function(CanvasLibrary library) apply) async {
    final (claim, id, document) = (_claim, _openId, _document);
    late LibraryChange change;
    final (:library, :opened) = await _store.change((latest) {
      if (claim != null) return change = apply(latest ?? (throw StateError('The library no longer exists')));
      change = apply(
        latest == null
            ? _library
            : latest.add(LibraryEntry(id: id, name: latest.freeName(_library.file(id).name), isFolder: false)),
      );
      if (!change.library.hasCanvas(id)) return change;
      return LibraryChange(
        change.library,
        documents: {id: document, ...change.documents},
        committed: change.committed,
        open: change.open ?? id,
      );
    }, leaving: claim);

    if (opened != null) {
      // Edits made while the open canvas was stored for the first time are still unsaved.
      _show(library, opened, identical(opened.document, document) ? _document : opened.document);
      if (!identical(_document, _stored)) _scheduleSave();
    } else {
      _updateLibrary(library);
      _committed = change.committed[_openId] ?? _committed;
    }
    // At once: until the editor is replaced, it would report its edits for the canvas that just opened.
    _notify();
    _contentSaved.add(null);
  }

  // ---------- Transfers ----------

  Future<TransferSource?> readTransferSource() async {
    final selected = await _files.open();
    return selected == null ? null : transferSourceFromFile(name: selected.name, bytes: selected.bytes);
  }

  Future<TransferMerge> previewTransferImport(TransferImport candidate) async {
    await save();
    return TransferMerge(candidate: candidate, overwritePaths: _merge(_library, candidate).overwritePaths);
  }

  /// Adds the canvases and folders of [merge] to the library, and replaces the canvases that the user confirmed.
  Future<TransferImportResult> importTransfer(
    TransferMerge merge, {
    required Set<String> confirmedOverwritePaths,
    GitHubDestination? githubDestination,
  }) async {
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
        await _change((library) {
          final (:change, :overwritePaths) = _merge(
            library,
            candidate,
            documents: documents,
            githubDestination: githubDestination,
          );
          if (!confirmedOverwritePaths.containsAll(overwritePaths)) throw const _UnconfirmedOverwrite();
          return change;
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
            reason: error is _UnconfirmedOverwrite ? 'Library changed during import' : 'Library save failed',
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
  ({LibraryChange change, Set<String> overwritePaths}) _merge(
    CanvasLibrary current,
    TransferImport candidate, {
    GitHubDestination? githubDestination,
    Map<String, CanvasDocument>? documents,
  }) {
    final folderIds = current.folderPaths;
    final canvasIds = current.canvasPaths;
    final overwritePaths = canvasIds.keys.toSet().intersection(candidate.canvases.keys.toSet());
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
        open: imported.containsKey(_openId) ? _openId : null,
      ),
      overwritePaths: overwritePaths,
    );
  }

  /// Exports the open canvas, including unsaved work.
  Future<bool> exportCanvas() => _export(singleTransferCanvas(_openPath, _document), 'canvas.elseplane.zip');

  /// Exports every canvas as stored. Call [save] first.
  Future<bool> exportLibrary() async {
    final stored = await readStored();
    final library = stored?.library ?? _library;
    return await _export((
      documents: library.canvasPaths.map((path, id) => MapEntry(path, stored?.document(id) ?? _document)),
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
    unawaited(save().catchError((Object error) => debugPrint('Could not save canvas on disposal: $error')));
    super.dispose();
  }
}

/// Another window added a canvas where the import would put one.
final class _UnconfirmedOverwrite implements Exception {
  const _UnconfirmedOverwrite();
}

final class _AttachmentNotStored implements Exception {
  const _AttachmentNotStored(this.path);

  final String path;
}
