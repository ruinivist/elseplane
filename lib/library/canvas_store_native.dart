// Keeps the library and its canvases in one SQLite file.

import 'dart:io';

import 'package:elseplane/library/canvas_store.dart';
import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

final class SqliteCanvasStore extends CanvasStore {
  SqliteCanvasStore._(this._db);

  /// The caller holds the library lock for the lifetime of the workspace.
  factory SqliteCanvasStore.open(String path) {
    final exists = File(path).existsSync();
    final db = sqlite3.open(path, mode: exists ? OpenMode.readWrite : OpenMode.readWriteCreate);
    try {
      if (exists) {
        if (db.userVersion != _version) throw const FormatException('Unsupported library database version');
        final schema = db.select('SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL').map((row) => row['sql']);
        if (!setEquals(schema.toSet(), _schema) || db.select('PRAGMA quick_check(1)').single.values.first != 'ok') {
          throw const FormatException('Invalid library database');
        }
      } else {
        db.execute('BEGIN IMMEDIATE; ${_schema.join('; ')}; PRAGMA user_version = $_version; COMMIT');
      }
      db.execute(_claims);
      return SqliteCanvasStore._(db);
    } on Object catch (error, stackTrace) {
      db.close();
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  static const _version = 2;
  static const _schema = {
    'CREATE TABLE metadata (id INTEGER PRIMARY KEY CHECK (id = 1), json TEXT NOT NULL)',
    'CREATE TABLE documents (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)',
    'CREATE TABLE committed_documents (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)',
  };

  /// Linux has one window, so its claims end with the process. SQLite keeps a temporary table out of the file.
  static const _claims = 'CREATE TEMP TABLE claims (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)';

  final Database _db;
  Future<void> _last = Future.value();

  /// Waits for running transactions.
  Future<void> close() => _last.then((_) => _db.close());

  @override
  Stream<void> get changedElsewhere => const Stream.empty();

  /// A restart opens the library's current canvas, which is the last one that the only window opened.
  @override
  String? get lastOpened => null;
  @override
  void rememberOpened(String id) {}

  @override
  Future<T> transaction<T>(Future<T> Function(StoreRecords records) action, {required bool write}) {
    // One connection holds one transaction at a time.
    final result = _last.then((_) async {
      _db.execute(write ? 'BEGIN IMMEDIATE' : 'BEGIN');
      try {
        final value = await action(_SqliteRecords(_db));
        _db.execute('COMMIT');
        return value;
      } on Object catch (error, stackTrace) {
        if (!_db.autocommit) _db.execute('ROLLBACK');
        Error.throwWithStackTrace(error, stackTrace);
      }
    });
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

final class _SqliteRecords implements StoreRecords {
  const _SqliteRecords(this._db);

  final Database _db;

  static String _table(RecordKind kind) => switch (kind) {
    RecordKind.documents => 'documents',
    RecordKind.committed => 'committed_documents',
    RecordKind.claims => 'claims',
  };

  @override
  Future<String?> readList() async => _db.select('SELECT json FROM metadata').firstOrNull?['json'] as String?;

  @override
  void writeList(String text) => _db.execute('REPLACE INTO metadata (id, json) VALUES (1, ?)', [text]);

  @override
  Future<String?> read(RecordKind kind, String id) async =>
      _db.select('SELECT json FROM ${_table(kind)} WHERE id = ?', [id]).firstOrNull?['json'] as String?;

  @override
  Future<Map<String, String>> readAll(RecordKind kind) async => {
    for (final row in _db.select('SELECT id, json FROM ${_table(kind)}')) row['id'] as String: row['json'] as String,
  };

  @override
  void put(RecordKind kind, String id, String text) =>
      _db.execute('REPLACE INTO ${_table(kind)} (id, json) VALUES (?, ?)', [id, text]);

  @override
  void delete(RecordKind kind, String id) => _db.execute('DELETE FROM ${_table(kind)} WHERE id = ?', [id]);
}
