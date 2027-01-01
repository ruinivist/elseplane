// Saves the library and its canvases, and decides which window may save a canvas.

import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/library_list.dart';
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
typedef OpenedCanvas = ({LibraryList library, Claim claim, CanvasDocument document, CanvasDocument? committed});

/// What [CanvasStore.change] writes. Canvases missing from the new list are deleted.
final class LibraryChange {
  const LibraryChange(this.library, {this.documents = const {}, this.committed = const {}, this.open});

  final LibraryList library;

  /// The contents of every new and replaced canvas, by canvas ID.
  final Map<String, CanvasDocument> documents;

  /// The document of every new GitHub baseline, by canvas ID.
  final Map<String, CanvasDocument> committed;

  /// The canvas this window moves to, if any.
  final String? open;
}

/// The library with every canvas as stored. Decodes only what is asked for, so one unreadable canvas leaves the rest
/// usable.
final class StoredCanvases {
  const StoredCanvases(this.library, this._documents);

  final LibraryList library;
  final Map<String, String> _documents;

  /// Equal texts hold equal documents.
  String text(String id) => _documents[id] ?? (throw _missing(id));
  CanvasDocument document(String id) => _decode(text(id));
}

// ---------- Store ----------

/// Every function is one transaction: it happens completely or changes nothing.
///
/// The web and native versions supply the transactions. The rules live here.
abstract class CanvasStore {
  /// Fires when another window may have taken, left, deleted or replaced a canvas. Call [look] to find out.
  Stream<void> get changedElsewhere;

  /// The list, and how [claim] stands. Null if nothing is saved yet.
  Future<({LibraryList library, ClaimState? state})?> look([Claim? claim]) => transaction((records) async {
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

  /// Takes the canvas for this window, lets go of [leaving] and makes it the canvas that a new window opens.
  ///
  /// Without an [id], opens the canvas this window had last, or else the library's current one. Returns null if there is
  /// nothing to open: nothing is saved, the canvas is gone, or a window has it and [onlyIfFree] is set.
  Future<OpenedCanvas?> open(String? id, {Claim? leaving, bool onlyIfFree = false}) async {
    final opened = await transaction<OpenedCanvas?>((records) async {
      final library = await _readList(records);
      if (library == null) return null;
      final last = lastOpened;
      final canvasId = id ?? (last != null && library.hasCanvas(last) ? last : library.currentId);
      if (!library.hasCanvas(canvasId)) return null;
      if (onlyIfFree && await records.read(RecordKind.claims, canvasId) != null) return null;

      final document = await records.read(RecordKind.documents, canvasId);
      if (document == null) throw _missing(canvasId);
      final hasBaseline = library.canvases.any((file) => file.id == canvasId && file.githubBaseline != null);
      final committed = hasBaseline ? await records.read(RecordKind.committed, canvasId) : null;
      if (hasBaseline && committed == null) {
        throw const FormatException('GitHub baseline does not match its document record');
      }

      final next = library.select(canvasId);
      if (library.currentId != canvasId) records.writeList(jsonEncode(next.toJson()));
      return (
        library: next,
        claim: await _claim(records, canvasId, leaving: leaving),
        document: _decode(document),
        committed: committed == null ? null : _decode(committed),
      );
    }, write: true);
    if (opened != null) rememberOpened(opened.claim.canvasId);
    return opened;
  }

  /// Returns false if [claim] is gone. Then nothing was written.
  Future<bool> saveDocument(Claim claim, CanvasDocument document) {
    final text = _encode(document);
    return transaction((records) async {
      if (await records.read(RecordKind.claims, claim.canvasId) != claim.token) return false;
      records.put(RecordKind.documents, claim.canvasId, text);
      return true;
    }, write: true);
  }

  /// Runs [apply] on the latest list, which is null if nothing is saved yet, and writes the result. If [apply] throws,
  /// nothing changes.
  ///
  /// Other windows lose their claims on deleted and replaced canvases. [own], the claim of this window, survives a
  /// replacement. The result holds a claim if the change opened a canvas.
  Future<({LibraryList library, Claim? claim})> change(
    LibraryChange Function(LibraryList? latest) apply, {
    Claim? own,
  }) async {
    final changed = await transaction((records) async {
      final latest = await _readList(records);
      final LibraryChange(:library, :documents, :committed, :open) = apply(latest);
      library.validate();
      final before = _canvasIds(latest);
      final after = _canvasIds(library);
      if (!setEquals(after, {...before.intersection(after), ...documents.keys})) {
        throw ArgumentError('Every new canvas needs a document, and every document a canvas');
      }
      final newBaselines = _baselineIds(library).difference(_baselineIds(latest));
      if (!committed.keys.toSet().containsAll(newBaselines)) {
        throw ArgumentError('Every new GitHub baseline needs its document');
      }

      final deleted = before.difference(after);
      for (final id in deleted) {
        records
          ..delete(RecordKind.documents, id)
          ..delete(RecordKind.committed, id);
      }
      for (final MapEntry(key: id, value: document) in documents.entries) {
        records.put(RecordKind.documents, id, _encode(document));
      }
      for (final MapEntry(key: id, value: document) in committed.entries) {
        records.put(RecordKind.committed, id, _encode(document));
      }
      for (final id in {...deleted, ...documents.keys}) {
        final token = await records.read(RecordKind.claims, id);
        final keep = token == own?.token && after.contains(id);
        if (token != null && !keep) records.delete(RecordKind.claims, id);
      }
      records.writeList(jsonEncode(library.toJson()));
      return (library: library, claim: open == null ? null : await _claim(records, open, leaving: own));
    }, write: true);
    if (changed.claim case final claim?) rememberOpened(claim.canvasId);
    return changed;
  }

  /// Every canvas as stored, without unsaved work. Null if nothing is saved yet.
  Future<StoredCanvases?> readAll() => transaction((records) async {
    final library = await _readList(records);
    return library == null ? null : StoredCanvases(library, await records.readAll(RecordKind.documents));
  }, write: false);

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

  Future<String?> read(RecordKind kind, String id);
  Future<Map<String, String>> readAll(RecordKind kind);
  void put(RecordKind kind, String id, String text);
  void delete(RecordKind kind, String id);
}

Future<LibraryList?> _readList(StoreRecords records) async {
  final text = await records.readList();
  if (text != null) return LibraryList.fromJson(jsonDecode(text));
  // Starting a new library here would hide these canvases for good.
  if ((await records.readAll(RecordKind.documents)).isNotEmpty) {
    throw const FormatException('Canvas documents exist without library metadata');
  }
  return null;
}

Future<Claim> _claim(StoreRecords records, String canvasId, {required Claim? leaving}) async {
  if (leaving != null && await records.read(RecordKind.claims, leaving.canvasId) == leaving.token) {
    records.delete(RecordKind.claims, leaving.canvasId);
  }
  final claim = (canvasId: canvasId, token: const Uuid().v4());
  records.put(RecordKind.claims, canvasId, claim.token);
  return claim;
}

Set<String> _canvasIds(LibraryList? library) => {...?library?.canvases.map((file) => file.id)};
Set<String> _baselineIds(LibraryList? library) => {
  for (final file in library?.canvases ?? const <LibraryEntry>[])
    if (file.githubBaseline != null) file.id,
};

String _encode(CanvasDocument document) => jsonEncode(document.toJson());
CanvasDocument _decode(String text) => CanvasDocument.fromJson(jsonDecode(text));
FormatException _missing(String id) => FormatException('Canvas has no document: $id');
