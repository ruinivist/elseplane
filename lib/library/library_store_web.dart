// Persists library metadata and individual canvas documents in IndexedDB.

import 'dart:async';
import 'dart:js_interop';

import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/library_store_codec.dart';
import 'package:web/web.dart';

class IndexedDbLibraryStore implements LibraryStore {
  // The public parameter name intentionally differs from the private field.
  // ignore: prefer_initializing_formals
  IndexedDbLibraryStore({String databaseName = defaultDatabaseName}) : _databaseName = databaseName;

  static const defaultDatabaseName = 'elseplane.canvas.library';
  static const _schemaVersion = 2;
  static const _metadataStore = 'metadata';
  static const _documentStore = 'documents';
  static const _committedStore = 'committedDocuments';
  static const _metadataKey = 'library';

  final String _databaseName;

  @override
  Future<CanvasLibrary?> load() async {
    final database = await _openDatabase();
    try {
      final transaction = database.transaction(
        <JSAny?>[_metadataStore.toJS, _documentStore.toJS, _committedStore.toJS].toJS,
        'readonly',
      );
      final completed = _transactionCompletion(transaction);
      final metadataStore = transaction.objectStore(_metadataStore);
      final metadataRequest = metadataStore.get(_metadataKey.toJS);
      final metadataCountRequest = metadataStore.count();
      final keysRequest = transaction.objectStore(_documentStore).getAllKeys();
      final documentsRequest = transaction.objectStore(_documentStore).getAll();
      final committedKeysRequest = transaction.objectStore(_committedStore).getAllKeys();
      final committedRequest = transaction.objectStore(_committedStore).getAll();
      try {
        final values = await Future.wait<Object?>([
          _requestResult(metadataRequest, transaction),
          _requestResult(metadataCountRequest, transaction),
          _requestResult(keysRequest, transaction),
          _requestResult(documentsRequest, transaction),
          _requestResult(committedKeysRequest, transaction),
          _requestResult(committedRequest, transaction),
        ], eagerError: true);
        await completed;
        final metadata = values[0];
        final metadataCount = values[1];
        if (metadataCount != 0 && metadataCount != 1) throw const FormatException('Invalid library metadata record');
        final documents = _records(values[2], values[3]);
        final committed = _records(values[4], values[5]);
        if (metadataCount == 0) {
          if (documents.isNotEmpty || committed.isNotEmpty) {
            throw const FormatException('Canvas documents exist without library metadata');
          }
          return null;
        }
        if (metadata is! String) throw const FormatException('Invalid library metadata record');
        return LibraryStoreCodec.decodeRecords(metadata, documents, committed);
      } on Object catch (error, stackTrace) {
        await _ignoreTransactionFailure(completed);
        Error.throwWithStackTrace(error, stackTrace);
      }
    } finally {
      database.close();
    }
  }

  @override
  Future<void> save(CanvasLibrary next, {required CanvasLibrary? previous}) async {
    final writes = LibraryStoreCodec.calculateWrites(previous, next);
    if (writes.isEmpty) return;
    final previousMetadata = previous != null && writes.metadata != null
        ? LibraryStoreCodec.encodeMetadata(previous)
        : null;

    final records = [
      (store: _documentStore, writes: writes.documents),
      (store: _committedStore, writes: writes.committedDocuments),
    ].where((entry) => previous == null || !entry.writes.isEmpty).toList();
    final database = await _openDatabase();
    try {
      final storeNames = <JSAny?>[
        if (writes.metadata != null) _metadataStore.toJS,
        for (final entry in records) entry.store.toJS,
      ];
      final transaction = database.transaction(storeNames.toJS, 'readwrite');
      final completed = _transactionCompletion(transaction);
      try {
        final metadata = writes.metadata == null ? null : transaction.objectStore(_metadataStore);

        // IndexedDB runs requests in order; a failed check aborts the queued writes.
        if (previous == null) {
          _requireResult(transaction, metadata!.count(), 0, 'Library already exists');
          for (final entry in records) {
            _requireResult(
              transaction,
              transaction.objectStore(entry.store).count(),
              0,
              'Orphaned canvas documents exist',
            );
          }
        } else {
          if (metadata != null) {
            _requireResult(
              transaction,
              metadata.get(_metadataKey.toJS),
              previousMetadata,
              'Library metadata changed in another tab',
            );
          }
          for (final (:store, :writes) in records) {
            final target = transaction.objectStore(store);
            for (final id in writes.puts.keys) {
              _requireResult(
                transaction,
                target.count(id.toJS),
                writes.existing.contains(id) ? 1 : 0,
                'Stale canvas record: $id',
              );
            }
            for (final id in writes.deletes) {
              _requireResult(transaction, target.count(id.toJS), 1, 'Stale canvas record: $id');
            }
          }
        }

        if (writes.metadata case final value?) {
          metadata!.put(value.toJS, _metadataKey.toJS);
        }
        for (final (:store, :writes) in records) {
          final target = transaction.objectStore(store);
          for (final MapEntry(:key, :value) in writes.puts.entries) {
            target.put(value.toJS, key.toJS);
          }
          for (final id in writes.deletes) {
            target.delete(id.toJS);
          }
        }
      } on Object catch (error) {
        _abort(transaction, error);
      }
      await completed;
    } finally {
      database.close();
    }
  }

  Future<IDBDatabase> _openDatabase() {
    final request = window.indexedDB.open(_databaseName, _schemaVersion);
    final result = Completer<IDBDatabase>();
    request.onupgradeneeded = ((Event _) {
      final database = request.result! as IDBDatabase;
      for (final store in const [_metadataStore, _documentStore, _committedStore]) {
        if (!database.objectStoreNames.contains(store)) database.createObjectStore(store);
      }
    }).toJS;
    request.onsuccess = ((Event _) {
      if (!result.isCompleted) result.complete(request.result! as IDBDatabase);
    }).toJS;
    request.onerror = ((Event _) {
      if (!result.isCompleted) result.completeError(_requestError(request));
    }).toJS;
    return result.future;
  }
}

void _requireResult(IDBTransaction transaction, IDBRequest request, Object? expected, String message) {
  request.onsuccess = ((Event _) {
    try {
      if (request.result.dartify() != expected) {
        _abort(transaction, StateError(message));
      }
    } on Object catch (error) {
      _abort(transaction, error);
    }
  }).toJS;
}

Future<Object?> _requestResult(IDBRequest request, IDBTransaction transaction) {
  final result = Completer<Object?>();
  request.onsuccess = ((Event _) {
    if (!result.isCompleted) result.complete(request.result.dartify());
  }).toJS;
  request.onerror = ((Event _) {
    final error = _requestError(request);
    if (!result.isCompleted) result.completeError(error);
    _abort(transaction, error);
  }).toJS;
  return result.future;
}

Future<void> _transactionCompletion(IDBTransaction transaction) {
  final result = Completer<void>();
  transaction.oncomplete = ((Event _) {
    _transactionFailures.remove(transaction);
    if (!result.isCompleted) result.complete();
  }).toJS;
  transaction.onabort = ((Event _) {
    final failure = _transactionFailures.remove(transaction);
    if (!result.isCompleted) {
      result.completeError(failure ?? transaction.error ?? StateError('IndexedDB transaction aborted'));
    }
  }).toJS;
  return result.future;
}

void _abort(IDBTransaction transaction, Object failure) {
  _transactionFailures.putIfAbsent(transaction, () => failure);
  try {
    transaction.abort();
  } on Object catch (_) {}
}

final _transactionFailures = <IDBTransaction, Object>{};

Object _requestError(IDBRequest request) => request.error ?? StateError('IndexedDB request failed');

Map<String, String> _records(Object? rawKeys, Object? rawDocuments) {
  final keys = _stringList(rawKeys, 'canvas document keys');
  final documents = _stringList(rawDocuments, 'canvas documents');
  if (keys.length != documents.length) throw const FormatException('Invalid canvas document records');
  return {for (var index = 0; index < keys.length; index++) keys[index]: documents[index]};
}

List<String> _stringList(Object? value, String field) {
  if (value is! List || value.any((item) => item is! String)) {
    throw FormatException('Invalid $field');
  }
  return value.cast<String>();
}

Future<void> _ignoreTransactionFailure(Future<void> transaction) async {
  try {
    await transaction;
  } on Object catch (_) {}
}
