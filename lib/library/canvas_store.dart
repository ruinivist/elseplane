// Saves the library and its canvases, and decides which window may save a canvas.

import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

// ---------- Values ----------

/// A window's right to save one canvas. Every opening gets a new token, so an old claim never becomes valid again.
typedef Claim = ({String canvasId, String token});

enum ClaimState {
  mine,

  /// Another window opened the canvas later.
  taken,

  /// The other window left the canvas, or an import replaced it.
  free,
  deleted,
}

/// A canvas as stored, and as GitHub has it if it has a GitHub baseline.
typedef OpenedCanvas = ({Claim claim, CanvasDocument document, CanvasDocument? committed});

/// What [CanvasStore.change] writes. Canvases missing from the new list are deleted.
final class LibraryChange {
  const LibraryChange(
    this.library, {
    this.documents = const {},
    this.expected = const {},
    this.committed = const {},
    this.open,
  });

  final CanvasLibrary library;

  /// The contents of every new and replaced canvas, by canvas ID.
  final Map<String, CanvasDocument> documents;

  /// The stored text that someone agreed to replace or delete, by canvas ID. If a canvas has other content by now, the
  /// change fails with a [CanvasChanged].
  final Map<String, String> expected;

  /// The document of every new GitHub baseline, by canvas ID.
  final Map<String, CanvasDocument> committed;

  /// The canvas to open in this window, if any. A window that replaces its own canvas opens it again.
  final String? open;
}

/// The library with every canvas as stored. Decodes only what is asked for, so one unreadable canvas leaves the rest
/// usable.
final class StoredCanvases {
  const StoredCanvases(this.library, this._documents);

  final CanvasLibrary library;
  final Map<String, String> _documents;

  /// Whether the canvas is there and its record can be read.
  bool has(String id) => _documents.containsKey(id);

  /// Equal texts hold equal documents.
  String text(String id) => _documents[id] ?? (throw _missing(id));
  CanvasDocument document(String id) => decodeStoredCanvas(text(id));
}

/// A canvas is not the one that someone agreed to replace or delete.
final class CanvasChanged implements Exception {
  const CanvasChanged();
}

/// Nobody can read the canvas to open, while [library] lists it. Nothing was written.
final class UnreadableCanvas extends FormatException {
  const UnreadableCanvas(this.library, this.id) : super('Unreadable canvas');

  final CanvasLibrary library;
  final String id;
}

CanvasDocument decodeStoredCanvas(String text) => CanvasDocument.fromJson(jsonDecode(text));
String encodeStoredCanvas(CanvasDocument document) => jsonEncode(document.toJson());

// ---------- Store ----------

/// Every function is one transaction: it happens completely or changes nothing.
///
/// The web and native versions supply the transactions. The rules live here.
abstract class CanvasStore {
  /// Fires when another window may have taken, left, deleted or replaced a canvas. Call [look] to find out.
  Stream<void> get changedElsewhere;

  /// The list, and how [claim] stands. Null if nothing is saved yet.
  Future<({CanvasLibrary library, ClaimState? state})?> look([Claim? claim]) => transaction((records) async {
    final library = await _readList(records);
    if (library == null) return null;
    if (claim == null) return (library: library, state: null);
    if (!library.hasCanvas(claim.canvasId)) return (library: library, state: ClaimState.deleted);
    final token = await records.read(RecordKind.claims, claim.canvasId);
    final state = token == null
        ? ClaimState.free
        : token == claim.token
        ? ClaimState.mine
        : ClaimState.taken;
    return (library: library, state: state);
  }, write: false);

  /// The canvas as GitHub has it. Null without a GitHub baseline, or if nobody can read it. Then it counts as changed.
  ///
  /// Needs its own transaction, because a browser fails every transaction that met a lost record.
  Future<CanvasDocument?> readCommitted(String id) async {
    try {
      final text = await transaction((records) => records.read(RecordKind.committed, id), write: false);
      return text == null ? null : decodeStoredCanvas(text);
    } on Object {
      return null;
    }
  }

  /// Takes the canvas for this window, lets go of [leaving] and makes it the canvas that a new window opens. With
  /// [onlyIfFree], nobody chose the canvas, so a new window still opens the one that was chosen last.
  ///
  /// Without an [id], opens the canvas this window had last, or else the library's current one. Returns null if there is
  /// nothing to open: nothing is saved, the canvas is gone, or a window has it and [onlyIfFree] is set. Throws an
  /// [UnreadableCanvas] if only the canvas is damaged, not the list.
  Future<({CanvasLibrary library, OpenedCanvas canvas})?> open(
    String? id, {
    Claim? leaving,
    bool onlyIfFree = false,
  }) async {
    final opened = await transaction((records) async {
      final library = await _readList(records);
      if (library == null) return null;
      final last = lastOpened;
      final canvasId = id ?? (last != null && library.hasCanvas(last) ? last : library.currentId);
      if (!library.hasCanvas(canvasId)) return null;
      if (onlyIfFree && await records.read(RecordKind.claims, canvasId) != null) return null;

      final next = onlyIfFree ? library : library.copyWith(currentId: canvasId);
      if (next.currentId != library.currentId) records.writeList(jsonEncode(next.toJson()));
      try {
        return (library: next, canvas: await _open(records, canvasId, leaving: leaving));
      } on FormatException {
        throw UnreadableCanvas(library, canvasId);
      }
    }, write: true);
    if (opened == null) return null;
    return (library: opened.library, canvas: await _withCommitted(opened.library, opened.canvas));
  }

  /// Reads the copy on its own, because one that nobody can read must not keep the canvas closed.
  Future<OpenedCanvas> _withCommitted(
    CanvasLibrary library,
    ({Claim claim, CanvasDocument document}) taken,
  ) async {
    final (:claim, :document) = taken;
    rememberOpened(claim.canvasId);
    final committed = library.file(claim.canvasId).githubBaseline == null ? null : await readCommitted(claim.canvasId);
    return (claim: claim, document: document, committed: committed);
  }

  /// Returns false if [claim] is gone. Then nothing was written.
  Future<bool> saveDocument(Claim claim, CanvasDocument document) {
    final text = encodeStoredCanvas(document);
    return transaction((records) async {
      if (await records.read(RecordKind.claims, claim.canvasId) != claim.token) return false;
      records.put(RecordKind.documents, claim.canvasId, text);
      return true;
    }, write: true);
  }

  /// Runs [apply] on the latest list, which is null if nothing is saved yet, and writes the result. If [apply] throws,
  /// nothing changes.
  ///
  /// Every window loses its claim on a deleted or replaced canvas. If the change opens a canvas, this window takes it
  /// and lets go of [leaving].
  Future<({CanvasLibrary library, OpenedCanvas? opened})> change(
    LibraryChange Function(CanvasLibrary? latest) apply, {
    Claim? leaving,
  }) async {
    final changed = await transaction((records) async {
      final latest = await _readList(records);
      final change = apply(latest);
      final LibraryChange(:documents, :committed, :open) = change;
      final library = change.library.copyWith(currentId: open)..validate();
      final before = _canvasIds(latest);
      final after = _canvasIds(library);
      if (!setEquals(after, {...before.intersection(after), ...documents.keys})) {
        throw ArgumentError('Every new canvas needs a document, and every document a canvas');
      }
      final newBaselines = _baselineIds(library).difference(_baselineIds(latest));
      if (!committed.keys.toSet().containsAll(newBaselines)) {
        throw ArgumentError('Every new GitHub baseline needs its document');
      }

      for (final MapEntry(key: id, value: text) in change.expected.entries) {
        final now = await records.read(RecordKind.documents, id);
        if (now == null || !_hasSameContent(now, text)) throw const CanvasChanged();
      }

      final deleted = before.difference(after);
      for (final id in deleted) {
        records
          ..delete(RecordKind.documents, id)
          ..delete(RecordKind.committed, id);
      }
      for (final MapEntry(key: id, value: document) in documents.entries) {
        records.put(RecordKind.documents, id, encodeStoredCanvas(document));
      }
      for (final MapEntry(key: id, value: document) in committed.entries) {
        records.put(RecordKind.committed, id, encodeStoredCanvas(document));
      }
      for (final id in {...deleted, ...documents.keys}) {
        if (await records.read(RecordKind.claims, id) != null) records.delete(RecordKind.claims, id);
      }
      records.writeList(jsonEncode(library.toJson()));
      return (
        library: library,
        opened: open == null ? null : await _open(records, open, leaving: leaving, change: change),
      );
    }, write: true);
    final (:library, :opened) = changed;
    return (library: library, opened: opened == null ? null : await _withCommitted(library, opened));
  }

  /// Every canvas as stored, without unsaved work. Null if nothing is saved yet. Lacks a canvas whose record is lost.
  Future<StoredCanvases?> readAll() async {
    try {
      return await transaction((records) async {
        final library = await _readList(records);
        return library == null ? null : StoredCanvases(library, await records.readAll(RecordKind.documents));
      }, write: false);
    } on Object {
      // One lost record fails the whole transaction, so read each canvas on its own.
      final library = (await look())?.library;
      if (library == null) return null;
      final documents = <String, String>{};
      for (final canvas in library.canvases) {
        try {
          final text = await transaction((records) => records.read(RecordKind.documents, canvas.id), write: false);
          if (text != null) documents[canvas.id] = text;
        } on FormatException {
          continue;
        }
      }
      return StoredCanvases(library, documents);
    }
  }

  // ---------- Supplied by each platform ----------

  /// The canvas this window opened last, if the window outlives a restart of the app.
  @protected
  String? get lastOpened;
  @protected
  void rememberOpened(String id);

  /// Runs [action] alone against the records. Writes them all when it returns, and none if it throws.
  ///
  /// [action] may await only [StoreRecords]. The browser ends a transaction that waits for anything else.
  @protected
  Future<T> transaction<T>(Future<T> Function(StoreRecords records) action, {required bool write});
}

// ---------- Records ----------

/// Each kind holds one text per canvas ID: the document, the document as GitHub has it, and the token of its claim.
enum RecordKind { documents, committed, claims }

abstract interface class StoreRecords {
  Future<String?> readList();
  void writeList(String text);

  /// Throws a [FormatException] if only this record is lost. Other transactions still work.
  Future<String?> read(RecordKind kind, String id);
  Future<Map<String, String>> readAll(RecordKind kind);
  void put(RecordKind kind, String id, String text);
  void delete(RecordKind kind, String id);
}

Future<CanvasLibrary?> _readList(StoreRecords records) async {
  final text = await records.readList();
  if (text != null) return CanvasLibrary.fromJson(jsonDecode(text));
  // Starting a new library here would hide these canvases for good.
  if ((await records.readAll(RecordKind.documents)).isNotEmpty) {
    throw const FormatException('Canvas documents exist without library metadata');
  }
  return null;
}

/// Claims the canvas and reads it, unless the [change] being written already holds it.
Future<({Claim claim, CanvasDocument document})> _open(
  StoreRecords records,
  String id, {
  required Claim? leaving,
  LibraryChange? change,
}) async {
  final document =
      change?.documents[id] ?? decodeStoredCanvas(await records.read(RecordKind.documents, id) ?? (throw _missing(id)));
  if (leaving != null && await records.read(RecordKind.claims, leaving.canvasId) == leaving.token) {
    records.delete(RecordKind.claims, leaving.canvasId);
  }
  final claim = (canvasId: id, token: const Uuid().v4());
  records.put(RecordKind.claims, id, claim.token);
  return (claim: claim, document: document);
}

Set<String> _canvasIds(CanvasLibrary? library) => {...?library?.canvases.map((file) => file.id)};
Set<String> _baselineIds(CanvasLibrary? library) => {
  for (final file in library?.canvases ?? const <LibraryEntry>[])
    if (file.githubBaseline != null) file.id,
};

/// A moved view is no other content. A text that nobody can read equals only itself.
bool _hasSameContent(String a, String b) {
  if (a == b) return true;
  try {
    return decodeStoredCanvas(a).hasSameContentAs(decodeStoredCanvas(b));
  } on FormatException {
    return false;
  }
}

FormatException _missing(String id) => FormatException('Canvas has no document: $id');
