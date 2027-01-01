// Verifies claims between windows and IndexedDB failures. Each store opens its own connections, as a window does.

@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/canvas_store_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:web/web.dart' hide document;

import '../support/dom_matchers.dart';
import '../support/error_matchers.dart';
import 'canvas_store_cases.dart';

void main() {
  late String name;
  IndexedDbCanvasStore openWindow() => IndexedDbCanvasStore(databaseName: name);

  setUp(() => name = 'elseplane-test-${const Uuid().v4()}');
  tearDown(() async {
    window.sessionStorage.clear();
    await _result(window.indexedDB.deleteDatabase(name));
  });

  canvasStoreCases(openWindow);

  test('a late save is either loaded by the new window or refused', () async {
    final (older, newer) = (openWindow(), openWindow());
    await saveCanvases(older);
    final results = <bool>{};
    for (var round = 0; round < 40; round++) {
      final before = (await older.open('a'))!;
      final edited = document('edit $round');
      // Both start at once. Each goes first in half of the rounds.
      final earlyOpen = round.isOdd ? newer.open('a') : null;
      final save = older.saveDocument(before.canvas.claim, edited);
      final opened = (await (earlyOpen ?? newer.open('a')))!;
      final saved = await save;
      expect(opened.canvas.document, saved ? edited : before.canvas.document);
      expect(await newer.saveDocument(opened.canvas.claim, document('newer $round')), isTrue);
      expect(await older.saveDocument(before.canvas.claim, edited), isFalse);
      expect(await stored(older, 'a'), document('newer $round'));
      results.add(saved);
    }
    expect(results, {true, false});
  });

  test('a canvas is stored and can be saved when the window has no room to remember it', () async {
    window.sessionStorage.setItem('x', 'x' * (5 * 1024 * 1024 - 1));
    final store = openWindow();
    final changed = await store.change(
      (_) => LibraryChange(
        list(const [LibraryEntry(id: 'a', name: 'A', isFolder: false)]),
        documents: {'a': document('A1')},
        open: 'a',
      ),
    );
    expect(store.lastOpened, isNull);
    expect(await store.saveDocument(changed.opened!.claim, document('A2')), isTrue);
  });

  test('changes made at once in two windows build on each other', () async {
    final (first, second) = (openWindow(), openWindow());
    LibraryChange Function(CanvasLibrary?) adding(String id) =>
        (latest) => LibraryChange(
          list([...?latest?.files, LibraryEntry(id: id, name: id, isFolder: false)], currentId: id),
          documents: {id: document(id)},
          open: id,
        );
    final (a, b) = await (first.change(adding('a')), second.change(adding('b'))).wait;
    expect(await first.saveDocument(a.opened!.claim, document('A2')), isTrue);
    expect(await second.saveDocument(b.opened!.claim, document('B2')), isTrue);

    await (first.change(renaming('a', 'New A')), second.change(renaming('b', 'New B'))).wait;
    expect((await first.look())!.library.files.map((file) => file.name).toSet(), {'New A', 'New B'});

    final renames = [first.change(renaming('a', 'Same')), second.change(renaming('b', 'Same'))];
    await expectLater(renames.first, completes);
    await expectLater(renames.last, throwsFormatExceptionWith('This name is already in use'));
    expect((await second.look())!.library.files.map((file) => file.name).toSet(), {'Same', 'New B'});
  });

  test('one of two waiting windows gets a canvas that became free', () async {
    final (owner, first, second) = (openWindow(), openWindow(), openWindow());
    await saveCanvases(owner);
    for (var round = 0; round < 10; round++) {
      final claim = (await owner.open('a'))!.canvas.claim;
      await owner.open('b', leaving: claim);
      final (one, two) = await (first.open('a', onlyIfFree: true), second.open('a', onlyIfFree: true)).wait;
      expect([?one, ?two], hasLength(1));
    }
  });

  test('other windows hear when a claim changes, and only then', () async {
    final (own, other) = (openWindow(), openWindow());
    await saveCanvases(own);
    final claim = (await own.open('a'))!.canvas.claim;
    final heard = <String>[];
    final subscriptions = [
      own.changedElsewhere.listen((_) => heard.add('own')),
      other.changedElsewhere.listen((_) => heard.add('other')),
    ];
    addTearDown(() => subscriptions.map((subscription) => subscription.cancel()).wait);
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

    await own.saveDocument(claim, document('A2'));
    await own.change(renaming('a', 'New'), leaving: claim);
    await settle();
    expect(heard, isEmpty);

    await other.open('a');
    await settle();
    expect(heard, ['own']);

    await own.change((_) => LibraryChange(list(const [folder, canvasB], currentId: 'b')));
    await settle();
    expect(heard, ['own', 'other']);
  });

  test('a refreshed window opens its own canvas again, unless it was deleted', () async {
    await saveCanvases(openWindow());
    await openWindow().open('b');
    LibraryChange selectA(CanvasLibrary? latest) => LibraryChange(latest!.copyWith(currentId: 'a'));
    await openWindow().change(selectA);
    expect((await openWindow().open(null))!.canvas.claim.canvasId, 'b');

    await openWindow().change((_) => LibraryChange(list(const [canvasA])));
    expect((await openWindow().open(null))!.canvas.claim.canvasId, 'a');
  });

  test('a write that fails midway changes nothing and reports its cause', () async {
    // Two canvases with one content break this index, after the first document was written.
    await _createDatabase(name, 3, (database) {
      database
        ..createObjectStore('metadata')
        ..createObjectStore('committedDocuments')
        ..createObjectStore('claims')
        ..createObjectStore('documents').createIndex('unique', ''.toJS, IDBIndexParameters(unique: true));
    });
    final store = openWindow();
    await saveCanvases(store);
    final claim = (await store.open('b'))!.canvas.claim;
    await expectLater(
      store.change(
        (latest) => LibraryChange(
          CanvasLibrary(files: latest!.files.reversed.toList(), currentId: 'a'),
          documents: {'a': document('same'), 'b': document('same')},
        ),
      ),
      throwsDomException('ConstraintError'),
    );
    final (:library, :state) = (await store.look(claim))!;
    expect((library.files.first.id, state), ('a', ClaimState.mine));
    expect(await stored(store, 'a'), document('A1'));
    expect(await store.saveDocument(claim, document('B2')), isTrue);
  });

  test('opens a library saved before claims', () async {
    final library = jsonEncode(list(const [canvasA]).toJson());
    await _createDatabase(name, 2, (database) {
      database.createObjectStore('metadata').put(library.toJS, 'library'.toJS);
      database.createObjectStore('documents').put(jsonEncode(document('A1').toJson()).toJS, 'a'.toJS);
      database.createObjectStore('committedDocuments');
    });
    final store = openWindow();
    final opened = (await store.open(null))!;
    expect(opened.canvas.document, document('A1'));
    expect(await store.saveDocument(opened.canvas.claim, document('A2')), isTrue);
  });
}

Future<void> _createDatabase(String name, int version, void Function(IDBDatabase) create) async {
  final request = window.indexedDB.open(name, version);
  request.onupgradeneeded = ((Event _) => create(request.result! as IDBDatabase)).toJS;
  await _result(request);
  (request.result! as IDBDatabase).close();
}

Future<void> _result(IDBRequest request) {
  final result = Completer<void>();
  request.onsuccess = ((Event _) => result.complete()).toJS;
  request.onerror = ((Event _) => result.completeError(request.error!)).toJS;
  return result.future;
}
