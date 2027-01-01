@TestOn('vm')
library;

import 'dart:io';

import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/canvas_store_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'canvas_store_cases.dart';

void main() {
  late String path;
  late SqliteCanvasStore store;

  setUp(() {
    final directory = Directory.systemTemp.createTempSync('elseplane-canvases-');
    addTearDown(() => directory.deleteSync(recursive: true));
    path = '${directory.path}/library.sqlite3';
    store = SqliteCanvasStore.open(path);
    addTearDown(() => store.close());
  });

  Database inspect() {
    final db = sqlite3.open(path);
    addTearDown(db.close);
    return db;
  }

  // Linux has one window, so every "window" shares the one store.
  canvasStoreCases(() => store);

  test('canvases survive a restart and claims do not', () async {
    await saveCanvases(store);
    final claim = (await store.open('b'))!.canvas.claim;
    await store.saveDocument(claim, document('B2'));
    await store.close();

    store = SqliteCanvasStore.open(path);
    expect((await store.look(claim))!.state, ClaimState.free);
    expect((await store.open(null))!.canvas.document, document('B2'));
  });

  test('a change that fails midway changes nothing and can be repeated', () async {
    await saveCanvases(store);
    final claim = (await store.open('b'))!.canvas.claim;
    final db = inspect()
      ..execute("CREATE TRIGGER fail BEFORE INSERT ON metadata BEGIN SELECT RAISE(ABORT, 'failed'); END");
    Future<void> deleteB() => store.change(
      (_) => LibraryChange(list(const [canvasA]), documents: {'a': document('A2')}),
    );
    await expectLater(
      deleteB(),
      throwsA(isA<SqliteException>().having((error) => error.message, 'message', 'failed')),
    );
    expect(await stored(store, 'a'), document('A1'));
    expect((await store.look(claim))!.state, ClaimState.mine);
    expect(await store.saveDocument(claim, document('B2')), isTrue);

    db.execute('DROP TRIGGER fail');
    await deleteB();
    expect(await stored(store, 'a'), document('A2'));
    expect(await store.open('b'), isNull);
  });

  test('functions called together do not disturb each other', () async {
    await saveCanvases(store);
    final claim = (await store.open('a'))!.canvas.claim;
    final (saved, renamed, all) = await (
      store.saveDocument(claim, document('A2')),
      store.change(renaming('b', 'New')),
      store.readAll(),
    ).wait;
    expect(saved, isTrue);
    expect(renamed.library.files.last.name, 'New');
    expect(all!.document('a'), document('A2'));
  });

  for (final change in [
    'PRAGMA user_version = 1',
    'PRAGMA user_version = 3',
    'ALTER TABLE documents ADD COLUMN extra TEXT',
    'CREATE TABLE extra (id TEXT)',
  ]) {
    test('refuses a file it does not know after: $change', () async {
      await saveCanvases(store);
      await store.close();
      final db = inspect()..execute(change);
      expect(() => store = SqliteCanvasStore.open(path), throwsFormatException);
      expect(db.select('SELECT id FROM documents ORDER BY id').map((row) => row['id']), ['a', 'b']);
    });
  }

  test('does not replace a corrupt file', () {
    final corrupt = File('$path.corrupt')..writeAsStringSync('not a database');
    expect(() => SqliteCanvasStore.open(corrupt.path), throwsA(isA<SqliteException>()));
    expect(corrupt.readAsStringSync(), 'not a database');
  });
}
