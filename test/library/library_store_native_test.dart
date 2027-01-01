@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_store_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../canvas/frame_fixture.dart';
import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

void main() {
  late String path;

  setUp(() {
    final directory = Directory.systemTemp.createTempSync('elseplane-library-');
    addTearDown(() => directory.deleteSync(recursive: true));
    path = '${directory.path}/library.sqlite3';
  });

  SqliteLibraryStore open() {
    final store = SqliteLibraryStore.open(path);
    addTearDown(store.close);
    return store;
  }

  Database inspect() {
    final db = sqlite3.open(path);
    addTearDown(db.close);
    return db;
  }

  test('empty database reopens and structural changes survive restart', () async {
    final empty = SqliteLibraryStore.open(path);
    try {
      expect(await empty.load(), isNull);
    } finally {
      empty.close();
    }
    final initial = _library();
    final next = CanvasLibrary(
      currentId: 'c',
      files: [
        initial.file('folder'),
        initial.file('a'),
        CanvasFile(id: 'c', name: "C's", parentId: 'folder', document: framedDocument),
      ],
    );
    final store = SqliteLibraryStore.open(path);
    try {
      expect(await store.load(), isNull);
      await store.save(initial, previous: null);
      await store.save(next, previous: initial);
    } finally {
      store.close();
    }
    final restored = (await open().load())!;
    expect(restored.currentId, 'c');
    expect(restored.files.map((file) => file.id), ['folder', 'a', 'c']);
    expect(restored.file('c').parentId, 'folder');
    expect(restored.file('c').name, "C's");
    expect(restored.file('c').document, next.file('c').document);
  });

  test('edits touch only the changed document; renames touch only metadata', () async {
    final store = open();
    final initial = _library();
    await store.save(initial, previous: null);
    final db = inspect()
      ..execute('''
      CREATE TABLE changes (id TEXT);
      CREATE TRIGGER changed AFTER UPDATE ON documents BEGIN INSERT INTO changes VALUES (new.id); END;
      CREATE TRIGGER added AFTER INSERT ON documents BEGIN INSERT INTO changes VALUES (new.id); END;
      CREATE TRIGGER removed AFTER DELETE ON documents BEGIN INSERT INTO changes VALUES (old.id); END;
      CREATE TRIGGER renamed AFTER UPDATE ON metadata BEGIN INSERT INTO changes VALUES ('metadata'); END;
    ''');
    final edited = initial.replace(CanvasFile(id: 'a', name: 'A', document: initial.file('b').document));
    await store.save(edited, previous: initial);
    expect(db.select('SELECT id FROM changes').map((row) => row['id']), ['a']);
    final renamed = edited.replace(CanvasFile(id: 'a', name: 'New', document: edited.file('a').document));
    await store.save(renamed, previous: edited);
    await store.save(renamed, previous: renamed);
    expect(db.select('SELECT id FROM changes').map((row) => row['id']), ['a', 'metadata']);
    expect((await store.load())!.file('a').document, edited.file('a').document);
  });

  test('a late SQL failure rolls back metadata and earlier puts and allows retry', () async {
    final store = open();
    final initial = _library();
    await store.save(initial, previous: null);
    final db = inspect()
      ..execute('''
      CREATE TRIGGER fail BEFORE DELETE ON documents BEGIN SELECT RAISE(ABORT, 'failed delete'); END;
    ''');
    final next = CanvasLibrary(
      currentId: 'a',
      files: [
        CanvasFile(id: 'a', name: 'New', document: initial.file('b').document),
      ],
    );
    await expectLater(
      store.save(next, previous: initial),
      throwsA(isA<SqliteException>().having((error) => error.message, 'message', 'failed delete')),
    );
    final restored = (await store.load())!;
    expect(restored.file('a').name, 'A');
    expect(restored.file('a').document, initial.file('a').document);
    expect(restored.file('b').document, initial.file('b').document);
    db.execute('DROP TRIGGER fail');
    await store.save(next, previous: initial);
    expect((await store.load())!.files.single.name, 'New');
  });

  test('rejects stale metadata and missing or unexpected document records', () async {
    final store = open();
    final initial = _library();
    await store.save(initial, previous: null);
    await expectLater(store.save(initial, previous: null), throwsStateErrorWith('Library database is not empty'));
    final moved = initial.move('a', parentId: 'folder');
    await store.save(moved, previous: initial);
    await expectLater(store.save(moved, previous: initial), throwsStateErrorWith('Library metadata changed'));
    final db = inspect();
    final reduced = CanvasLibrary(currentId: 'a', files: [moved.file('folder'), moved.file('a')]);
    db.execute("DELETE FROM documents WHERE id = 'b'");
    await expectLater(store.load(), throwsFormatExceptionWith('Library canvas records do not match metadata'));
    await expectLater(store.save(reduced, previous: moved), throwsStateErrorWith('Stale canvas record: b'));
    final edited = moved.replace(CanvasFile(id: 'b', name: 'B', document: moved.file('a').document));
    await expectLater(store.save(edited, previous: moved), throwsStateErrorWith('Stale canvas record: b'));
    db.execute("INSERT INTO documents SELECT 'b', json FROM documents WHERE id = 'a'");
    await store.save(reduced, previous: moved);
    db.execute("INSERT INTO documents SELECT 'b', json FROM documents WHERE id = 'a'");
    await expectLater(store.save(moved, previous: reduced), throwsStateErrorWith('Stale canvas record: b'));
    await expectLater(store.load(), throwsFormatExceptionWith('Library canvas records do not match metadata'));
  });

  test('orphan documents and malformed metadata never load as empty', () async {
    final store = open();
    final db = inspect()..execute("INSERT INTO documents VALUES ('a', '{}')");
    await expectLater(store.load(), throwsFormatExceptionWith('Invalid library metadata record'));
    await expectLater(store.save(_library(), previous: null), throwsStateErrorWith('Library database is not empty'));
    db.execute("INSERT INTO metadata VALUES (1, 'not json')");
    await expectLater(store.load(), throwsFormatException);
    expect(db.select('SELECT json FROM metadata').single['json'], 'not json');
  });

  test('an older canvas or committed copy fails the load without changing any record', () async {
    final store = open();
    final initial = _library();
    final file = initial.file('a');
    final baseline = GitHubBaseline(testGitHubDestination, 'A.canvas.json', file.document!);
    await store.save(initial.replace(file.copyWith(githubBaseline: baseline)), previous: null);
    final db = inspect();
    final current = jsonEncode(file.document!.toJson());
    final old = jsonEncode(file.document!.toJson()..['version'] = CanvasDocument.version - 1);
    List<List<List<Object?>>> records() => [
      for (final table in ['metadata', 'documents', 'committed_documents'])
        db.select('SELECT * FROM $table ORDER BY id').rows,
    ];

    for (final table in ['documents', 'committed_documents']) {
      db.execute("UPDATE $table SET json = ? WHERE id = 'a'", [old]);
      final before = records();
      await expectLater(store.load(), throwsFormatException);
      expect(records(), before);
      db.execute("UPDATE $table SET json = ? WHERE id = 'a'", [current]);
    }
    expect((await store.load())!.file('a').document, file.document);
  });

  test('a library saved with older baselines loads and can still be renamed', () async {
    final store = open();
    final file = _library().file('a');
    final saved = _library().replace(
      file.copyWith(githubBaseline: GitHubBaseline(testGitHubDestination, 'A.canvas.json', file.document!)),
    );
    await store.save(saved, previous: null);
    final db = inspect();
    final metadata = db.select('SELECT json FROM metadata').single['json'] as String;
    db.execute('UPDATE metadata SET json = ?', [olderLibraryMetadata(metadata)]);

    final loaded = (await store.load())!;
    await store.save(loaded.replace(loaded.file('b').copyWith(name: 'New')), previous: loaded);
    final restored = (await store.load())!;
    expect(restored.file('b').name, 'New');
    expect(restored.file('a').githubBaseline!.document, file.document);
  });

  test('a version 1 library gains committed documents without losing canvases', () async {
    final library = _library();
    final old = SqliteLibraryStore.open(path);
    await old.save(library, previous: null);
    old.close();
    inspect()
      ..execute('DROP TABLE committed_documents')
      ..userVersion = 1;

    final store = open();
    final restored = (await store.load())!;
    expect(restored.files.map((file) => file.document), library.files.map((file) => file.document));
    final baseline = GitHubBaseline(testGitHubDestination, 'A.canvas.json', restored.file('a').document!);
    final committed = restored.replace(restored.file('a').copyWith(githubBaseline: baseline));
    await store.save(committed, previous: restored);
    expect((await store.load())!.file('a').githubBaseline!.document, baseline.document);
    final deleted = CanvasLibrary(currentId: 'b', files: [committed.file('b')]);
    await store.save(deleted, previous: committed);
    expect((await store.load())!.files.single.id, 'b');
  });

  for (final version in [0, 3]) {
    test('does not initialize over existing version $version', () {
      SqliteLibraryStore.open(path).close();
      final db = inspect()..userVersion = version;
      expect(() => SqliteLibraryStore.open(path), throwsFormatException);
      expect(db.userVersion, version);
    });
  }

  test('refuses malformed schema without rebuilding it', () {
    final db = inspect()..execute('CREATE TABLE metadata (id INTEGER, json TEXT); PRAGMA user_version = 1');
    expect(() => SqliteLibraryStore.open(path), throwsFormatException);
    expect(db.select("SELECT name FROM sqlite_schema WHERE type = 'table'").single['name'], 'metadata');
  });

  for (final change in [
    'ALTER TABLE documents ADD COLUMN extra TEXT',
    'CREATE TABLE extra (id TEXT)',
  ]) {
    test('refuses a valid library after: $change', () async {
      final store = SqliteLibraryStore.open(path);
      await store.save(_library(), previous: null);
      store.close();
      final db = inspect()..execute(change);
      expect(() => SqliteLibraryStore.open(path), throwsFormatExceptionWith('Invalid library database'));
      expect(db.select('SELECT id FROM documents').map((row) => row['id']), ['a', 'b']);
    });
  }

  test('does not replace a corrupt file', () {
    final file = File(path)..writeAsStringSync('not a database');
    expect(() => SqliteLibraryStore.open(path), throwsA(isA<SqliteException>()));
    expect(file.readAsStringSync(), 'not a database');
  });
}

CanvasLibrary _library() => CanvasLibrary(
  currentId: 'a',
  files: [
    CanvasFile(
      id: 'a',
      name: 'A',
      document: CanvasDocument(background: CanvasBackgroundKind.dotGrid, elements: []),
    ),
    CanvasFile(
      id: 'b',
      name: 'B',
      document: CanvasDocument(background: CanvasBackgroundKind.plain, elements: []),
    ),
    const CanvasFile(id: 'folder', name: 'Folder'),
  ],
);
