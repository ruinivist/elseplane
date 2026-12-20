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
            ..userVersion = 1;
        }, write: true);
      } else {
        if (db.userVersion != 1) throw const FormatException('Unsupported library database version');
        final schema = db.select('SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL');
        String normalize(String sql) => sql
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceAllMapped(
              RegExp(' *([(),=]) *'),
              (match) => match[1]!,
            );
        final definitions = schema.map((row) => normalize(row['sql'] as String)).toSet();
        if (schema.length != 2 ||
            !definitions.containsAll([normalize(_metadata), normalize(_documents)]) ||
            db.select('PRAGMA quick_check(1)').single.values.first != 'ok') {
          throw const FormatException('Invalid library database');
        }
      }
      return store;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  static const _metadata = 'CREATE TABLE metadata (id INTEGER PRIMARY KEY CHECK (id = 1), json TEXT NOT NULL)';
  static const _documents = 'CREATE TABLE documents (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)';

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
    final documents = _db.select('SELECT id, json FROM documents');
    if (metadata.isEmpty && documents.isEmpty) return null;
    if (metadata.length != 1 || metadata.single['id'] != 1 || metadata.single['json'] is! String) {
      throw const FormatException('Invalid library metadata record');
    }
    final records = <String, String>{};
    for (final row in documents) {
      final id = row['id'];
      final json = row['json'];
      if (id is! String || json is! String) throw const FormatException('Invalid canvas document record');
      records[id] = json;
    }
    return LibraryStoreCodec.decodeRecords(metadata.single['json'] as String, records);
  }, write: false);

  @override
  Future<void> save(CanvasLibrary next, {required CanvasLibrary? previous}) async {
    final writes = LibraryStoreCodec.calculateWrites(previous, next);
    if (writes.isEmpty) return;
    _transaction(() {
      if (previous == null) {
        if (_db.select('SELECT 1 FROM metadata UNION ALL SELECT 1 FROM documents LIMIT 1').isNotEmpty) {
          throw StateError('Library database is not empty');
        }
        _db.execute('INSERT INTO metadata (id, json) VALUES (1, ?)', [writes.metadata]);
      } else if (writes.metadata != null) {
        _db.execute('UPDATE metadata SET json = ? WHERE id = 1 AND json = ?', [
          writes.metadata,
          LibraryStoreCodec.encodeMetadata(previous),
        ]);
        if (_db.updatedRows != 1) throw StateError('Library metadata changed');
      }
      final existing = {
        if (previous != null && writes.documentPuts.isNotEmpty)
          for (final file in previous.files)
            if (!file.isFolder) file.id,
      };
      for (final MapEntry(:key, :value) in writes.documentPuts.entries) {
        if (existing.contains(key)) {
          _db.execute('UPDATE documents SET json = ? WHERE id = ?', [value, key]);
        } else {
          _db.execute('INSERT INTO documents (id, json) VALUES (?, ?) ON CONFLICT(id) DO NOTHING', [key, value]);
        }
        if (_db.updatedRows != 1) throw StateError('Stale canvas record: $key');
      }
      for (final id in writes.documentDeletes) {
        _db.execute('DELETE FROM documents WHERE id = ?', [id]);
        if (_db.updatedRows != 1) throw StateError('Stale canvas record: $id');
      }
    }, write: true);
  }
}
