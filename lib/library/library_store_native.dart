import 'dart:io';

import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/library_store_codec.dart';
import 'package:sqlite3/sqlite3.dart';

final class SqliteLibraryStore implements LibraryStore {
  SqliteLibraryStore._(this._db);

  /// The caller holds the library lock for the lifetime of the workspace.
  factory SqliteLibraryStore.open(String path) {
    final exists = File(path).existsSync();
    final db = sqlite3.open(path, mode: exists ? OpenMode.readWrite : OpenMode.readWriteCreate);
    try {
      final store = SqliteLibraryStore._(db);
      if (!exists) {
        store._transaction(() {
          db
            ..execute(_metadata)
            ..execute(_documents)
            ..execute(_committed)
            ..userVersion = _version;
        }, write: true);
      } else {
        final version = db.userVersion;
        if (version != 1 && version != _version) throw const FormatException('Unsupported library database version');
        final expected = [_metadata, _documents, if (version == _version) _committed];
        final schema = db.select('SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL');
        String normalize(String sql) => sql
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceAllMapped(
              RegExp(' *([(),=]) *'),
              (match) => match[1]!,
            );
        final definitions = schema.map((row) => normalize(row['sql'] as String)).toSet();
        if (schema.length != expected.length ||
            !definitions.containsAll(expected.map(normalize)) ||
            db.select('PRAGMA quick_check(1)').single.values.first != 'ok') {
          throw const FormatException('Invalid library database');
        }
        if (version == 1) {
          store._transaction(() {
            db
              ..execute(_committed)
              ..userVersion = _version;
          }, write: true);
        }
      }
      return store;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  static const _version = 2;
  static const _metadata = 'CREATE TABLE metadata (id INTEGER PRIMARY KEY CHECK (id = 1), json TEXT NOT NULL)';
  static const _documents = 'CREATE TABLE documents (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)';

  static const _committed = 'CREATE TABLE committed_documents (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)';

  final Database _db;

  void close() => _db.close();

  T _transaction<T>(T Function() action, {required bool write}) {
    _db.execute(write ? 'BEGIN IMMEDIATE' : 'BEGIN');
    try {
      final result = action();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      if (!_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  Future<CanvasLibrary?> load() async => _transaction<CanvasLibrary?>(() {
    final metadata = _db.select('SELECT id, json FROM metadata');
    final documents = _records('documents');
    final committed = _records('committed_documents');
    if (metadata.isEmpty && documents.isEmpty && committed.isEmpty) return null;
    if (metadata.length != 1 || metadata.single['id'] != 1 || metadata.single['json'] is! String) {
      throw const FormatException('Invalid library metadata record');
    }
    return LibraryStoreCodec.decodeRecords(metadata.single['json'] as String, documents, committed);
  }, write: false);

  Map<String, String> _records(String table) {
    final records = <String, String>{};
    for (final row in _db.select('SELECT id, json FROM $table')) {
      final id = row['id'];
      final json = row['json'];
      if (id is! String || json is! String) throw const FormatException('Invalid canvas document record');
      records[id] = json;
    }
    return records;
  }

  @override
  Future<void> save(CanvasLibrary next, {required CanvasLibrary? previous}) async {
    final writes = LibraryStoreCodec.calculateWrites(previous, next);
    if (writes.isEmpty) return;
    _transaction(() {
      if (previous == null) {
        const occupied =
            'SELECT 1 FROM metadata UNION ALL SELECT 1 FROM documents '
            'UNION ALL SELECT 1 FROM committed_documents LIMIT 1';
        if (_db.select(occupied).isNotEmpty) {
          throw StateError('Library database is not empty');
        }
        _db.execute('INSERT INTO metadata (id, json) VALUES (1, ?)', [writes.metadata]);
      } else if (writes.metadata != null) {
        final stored = _db.select('SELECT json FROM metadata WHERE id = 1').firstOrNull?['json'];
        if (!LibraryStoreCodec.isMetadataOf(previous, stored)) throw StateError('Library metadata changed');
        _db.execute('UPDATE metadata SET json = ? WHERE id = 1', [writes.metadata]);
      }
      _writeRecords('documents', writes.documents);
      _writeRecords('committed_documents', writes.committedDocuments);
    }, write: true);
  }

  void _writeRecords(String table, LibraryRecordWrites writes) {
    for (final MapEntry(:key, :value) in writes.puts.entries) {
      if (writes.existing.contains(key)) {
        _db.execute('UPDATE $table SET json = ? WHERE id = ?', [value, key]);
      } else {
        _db.execute('INSERT INTO $table (id, json) VALUES (?, ?) ON CONFLICT(id) DO NOTHING', [key, value]);
      }
      if (_db.updatedRows != 1) throw StateError('Stale canvas record: $key');
    }
    for (final id in writes.deletes) {
      _db.execute('DELETE FROM $table WHERE id = ?', [id]);
      if (_db.updatedRows != 1) throw StateError('Stale canvas record: $id');
    }
  }
}
