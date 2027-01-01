// Keeps the library and its canvases in IndexedDB, shared by every window of the browser.

import 'dart:async';
import 'dart:js_interop';

import 'package:elseplane/library/canvas_store.dart';
import 'package:web/web.dart';

final class IndexedDbCanvasStore extends CanvasStore {
  IndexedDbCanvasStore({this.databaseName = 'elseplane.canvas.library'});

  final String databaseName;

  static const _version = 3;
  static const _list = 'metadata';
  static const _listKey = 'library';
  static final List<String> _objectStores = [_list, for (final kind in RecordKind.values) _objectStore(kind)];

  static String _objectStore(RecordKind kind) => switch (kind) {
    RecordKind.documents => 'documents',
    RecordKind.committed => 'committedDocuments',
    RecordKind.claims => 'claims',
  };

  // ---------- Windows ----------

  /// Carries an empty message. It may arrive late or not at all, so the stored claims alone decide.
  late final _channel = BroadcastChannel(databaseName);

  @override
  Stream<void> get changedElsewhere => EventStreamProviders.messageEvent.forTarget(_channel);

  /// Session storage belongs to one window and outlives a refresh.
  @override
  String? get lastOpened => window.sessionStorage.getItem('$databaseName.open');
  @override
  void rememberOpened(String id) {
    try {
      window.sessionStorage.setItem('$databaseName.open', id);
    } on Object catch (_) {
      // Without room for it, a refresh opens the library's current canvas. The canvas itself is stored already.
    }
  }

  // ---------- Transactions ----------

  @override
  Future<T> transaction<T>(Future<T> Function(StoreRecords records) action, {required bool write}) async {
    final database = await _openDatabase();
    try {
      final transaction = database.transaction(
        [for (final name in _objectStores) name.toJS].toJS,
        write ? 'readwrite' : 'readonly',
      );
      final failure = _failure(transaction);
      final records = _IndexedDbRecords(transaction);
      final T result;
      try {
        result = await action(records);
      } on Object catch (error, stackTrace) {
        try {
          transaction.abort();
        } on Object catch (_) {}
        await failure;
        // If the browser ended the transaction, it knows the cause. [error] only says that it ended.
        Error.throwWithStackTrace(transaction.error ?? error, stackTrace);
      }
      if (await failure case final error?) Error.throwWithStackTrace(error, StackTrace.current);
      if (records.claimsChanged) _channel.postMessage(null);
      return result;
    } finally {
      database.close();
    }
  }

  Future<IDBDatabase> _openDatabase() async {
    final request = window.indexedDB.open(databaseName, _version);
    request.onupgradeneeded = ((Event _) {
      final database = request.result! as IDBDatabase;
      for (final name in _objectStores) {
        if (!database.objectStoreNames.contains(name)) database.createObjectStore(name);
      }
    }).toJS;
    return (await _result(request))! as IDBDatabase;
  }
}

/// Completes when [transaction] ends, with the error if it changed nothing.
Future<Object?> _failure(IDBTransaction transaction) {
  final result = Completer<Object?>();
  transaction.oncomplete = ((Event _) => result.complete()).toJS;
  transaction.onabort = ((Event _) {
    result.complete(transaction.error ?? StateError('IndexedDB transaction aborted'));
  }).toJS;
  return result.future;
}

Future<JSAny?> _result(IDBRequest request) {
  final result = Completer<JSAny?>();
  request.onsuccess = ((Event _) => result.complete(request.result)).toJS;
  request.onerror = ((Event _) {
    result.completeError(request.error ?? StateError('IndexedDB request failed'));
  }).toJS;
  return result.future;
}

final class _IndexedDbRecords implements StoreRecords {
  _IndexedDbRecords(this._transaction);

  final IDBTransaction _transaction;
  bool claimsChanged = false;

  IDBObjectStore _store(RecordKind kind) => _transaction.objectStore(IndexedDbCanvasStore._objectStore(kind));

  @override
  Future<String?> readList() async => _text(
    await _result(_transaction.objectStore(IndexedDbCanvasStore._list).get(IndexedDbCanvasStore._listKey.toJS)),
  );

  @override
  void writeList(String text) =>
      _transaction.objectStore(IndexedDbCanvasStore._list).put(text.toJS, IndexedDbCanvasStore._listKey.toJS);

  @override
  Future<String?> read(RecordKind kind, String id) async {
    final request = _store(kind).get(id.toJS);
    final result = Completer<JSAny?>();
    request.onsuccess = ((Event _) => result.complete(request.result)).toJS;
    request.onerror = ((Event event) {
      // Browsers keep large values in files of their own, which can get lost. This keeps the reason of the failure.
      event.preventDefault();
      result.completeError(FormatException('Unreadable library record: ${request.error?.message}'));
    }).toJS;
    return _text(await result.future);
  }

  @override
  Future<Map<String, String>> readAll(RecordKind kind) async {
    final store = _store(kind);
    final [keys, texts] = await Future.wait([_result(store.getAllKeys()), _result(store.getAll())]);
    return Map.fromIterables(_texts(keys), _texts(texts));
  }

  @override
  void put(RecordKind kind, String id, String text) {
    claimsChanged |= kind == RecordKind.claims;
    _store(kind).put(text.toJS, id.toJS);
  }

  @override
  void delete(RecordKind kind, String id) {
    claimsChanged |= kind == RecordKind.claims;
    _store(kind).delete(id.toJS);
  }
}

String? _text(JSAny? value) {
  final text = value.dartify();
  if (text is! String?) throw const FormatException('Invalid library record');
  return text;
}

Iterable<String> _texts(JSAny? values) => (values! as JSArray<JSString>).toDart.map((value) => value.toDart);
