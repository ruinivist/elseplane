// The cases that the web and the native canvas store both pass, and the values they share.

import 'dart:convert';
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

const canvasA = LibraryEntry(id: 'a', name: 'A', isFolder: false);
const canvasB = LibraryEntry(id: 'b', name: 'B', isFolder: false, parentId: 'folder');
const folder = LibraryEntry(id: 'folder', name: 'Folder', isFolder: true);

CanvasDocument document(String text) => CanvasDocument(
  background: CanvasBackgroundKind.dotGrid,
  elements: [
    TextElementData(
      id: 'text',
      position: Offset.zero,
      size: const Size(200, 120),
      markdown: text,
      style: const TextNodeStyle(fontFamily: 'Inter'),
    ),
  ],
);

CanvasLibrary list(List<LibraryEntry> files, {String currentId = 'a'}) =>
    CanvasLibrary(files: files, currentId: currentId);

/// Saves canvas `a` and, in a folder, canvas `b`. Neither is claimed.
Future<void> saveCanvases(CanvasStore store) => store.change(
  (_) => LibraryChange(list(const [canvasA, folder, canvasB]), documents: {'a': document('A1'), 'b': document('B1')}),
);

LibraryChange Function(CanvasLibrary?) renaming(String id, String name) => (latest) {
  if (latest!.files.any((file) => file.name == name)) throw const FormatException('This name is already in use');
  return LibraryChange(
    CanvasLibrary(
      files: [
        for (final file in latest.files)
          if (file.id == id)
            LibraryEntry(id: id, name: name, isFolder: file.isFolder, parentId: file.parentId)
          else
            file,
      ],
      currentId: latest.currentId,
    ),
  );
};

/// Changes stored records behind the store's back. A null text removes one.
Future<void> damage(CanvasStore store, {String? library, Map<(RecordKind, String), String?> records = const {}}) =>
    // Both stores keep their records behind this function.
    // ignore: invalid_use_of_protected_member
    store.transaction((stored) async {
      if (library != null) stored.writeList(library);
      for (final MapEntry(key: (kind, id), value: text) in records.entries) {
        text == null ? stored.delete(kind, id) : stored.put(kind, id, text);
      }
    }, write: true);

Future<String> storedText(CanvasStore store, String id) async => (await store.readAll())!.text(id);
Future<CanvasDocument> stored(CanvasStore store, String id) async => (await store.readAll())!.document(id);

/// [openWindow] returns a store on the one library of the running test.
void canvasStoreCases(CanvasStore Function() openWindow) {
  test('the first canvas is stored, claimed and opened again with its GitHub copy', () async {
    final store = openWindow();
    expect(await store.look(), isNull);
    expect(await store.open(null), isNull);
    expect(await store.readAll(), isNull);

    const baseline = (destination: testGitHubDestination, path: 'Folder/B.canvas.json');
    final files = [
      folder,
      const LibraryEntry(id: 'b', name: 'B', isFolder: false, parentId: 'folder', githubBaseline: baseline),
    ];
    final created = await store.change((latest) {
      expect(latest, isNull);
      return LibraryChange(
        CanvasLibrary(files: files, currentId: 'b', githubDestination: testGitHubDestination),
        documents: {'b': document('draft')},
        committed: {'b': document('committed')},
        open: 'b',
      );
    });
    expect(await store.saveDocument(created.opened!.claim, document('edited')), isTrue);

    final opened = (await openWindow().open(null))!;
    expect(opened.canvas.document, document('edited'));
    expect(opened.canvas.committed, document('committed'));
    expect(opened.library.githubDestination!.toJson(), testGitHubDestination.toJson());
    expect(opened.library.files.map((file) => (file.id, file.name, file.parentId, file.isFolder)), [
      ('folder', 'Folder', null, true),
      ('b', 'B', 'folder', false),
    ]);
    final restored = opened.library.files.last.githubBaseline!;
    expect(restored.path, baseline.path);
    expect(restored.destination.toJson(), testGitHubDestination.toJson());
  });

  test('only the newest claim saves, also after the canvas went away and came back', () async {
    final (older, newer) = (openWindow(), openWindow());
    await saveCanvases(older);
    final first = (await older.open('a'))!.canvas.claim;
    expect((await older.look(first))!.state, ClaimState.mine);

    final taken = (await newer.open('a'))!.canvas.claim;
    expect((await older.look(first))!.state, ClaimState.taken);
    expect(await older.saveDocument(first, document('late')), isFalse);
    expect(await newer.saveDocument(taken, document('A2')), isTrue);
    expect(await older.open('a', onlyIfFree: true), isNull);

    final moved = (await newer.open('b', leaving: taken))!;
    expect(moved.library.currentId, 'b');
    expect((await older.look(first))!.state, ClaimState.free);
    expect(await older.saveDocument(first, document('late')), isFalse);

    final again = (await older.open('a', onlyIfFree: true))!;
    expect(again.canvas.document, document('A2'));
    expect((await older.look(again.canvas.claim))!.state, ClaimState.mine);
    expect(await older.saveDocument(first, document('late')), isFalse);
    expect(await newer.saveDocument(taken, document('late')), isFalse);
    expect(await stored(newer, 'a'), document('A2'));
  });

  test('leaving with an old claim does not free a canvas that another window took', () async {
    final (older, newer) = (openWindow(), openWindow());
    await saveCanvases(older);
    final lost = (await older.open('a'))!.canvas.claim;
    final current = (await newer.open('a'))!.canvas.claim;
    await older.open('b', leaving: lost);
    expect(await newer.saveDocument(current, document('A2')), isTrue);
  });

  test('deleting or replacing a canvas ends every claim on it, and the change can open it again', () async {
    final (own, other) = (openWindow(), openWindow());
    await saveCanvases(own);
    final a = (await own.open('a'))!.canvas.claim;
    final b = (await other.open('b'))!.canvas.claim;

    await own.change(renaming('b', 'New'), leaving: a);
    expect((await other.look(b))!.state, ClaimState.mine);
    expect(await stored(own, 'b'), document('B1'));

    await own.change(
      (latest) => LibraryChange(latest!, documents: {'a': document('import A'), 'b': document('import B')}),
      leaving: a,
    );
    expect((await own.look(a))!.state, ClaimState.free);
    expect(await own.saveDocument(a, document('late')), isFalse);
    expect((await other.look(b))!.state, ClaimState.free);
    expect(await other.saveDocument(b, document('late')), isFalse);
    expect(await stored(own, 'b'), document('import B'));

    final replaced = await own.change(
      (latest) => LibraryChange(latest!, documents: {'a': document('import again')}, open: 'a'),
      leaving: a,
    );
    expect(await own.saveDocument(a, document('late')), isFalse);
    expect(replaced.opened!.document, document('import again'));
    expect(await own.saveDocument(replaced.opened!.claim, document('import A')), isTrue);

    final reopened = (await other.open('b'))!.canvas.claim;
    await own.change((_) => LibraryChange(list(const [canvasA])), leaving: a);
    expect((await other.look(reopened))!.state, ClaimState.deleted);
    expect(await other.saveDocument(reopened, document('late')), isFalse);
    expect(await other.open('b'), isNull);
    expect(() async => (await other.readAll())!.text('b'), throwsFormatException);
    expect(await stored(own, 'a'), document('import A'));
  });

  test('a change that opens a new canvas leaves the previous one', () async {
    final store = openWindow();
    await saveCanvases(store);
    final a = (await store.open('a'))!.canvas.claim;
    final created = await store.change(
      (latest) => LibraryChange(
        list([...latest!.files, const LibraryEntry(id: 'c', name: 'C', isFolder: false)], currentId: 'c'),
        documents: {'c': document('C1')},
        open: 'c',
      ),
      leaving: a,
    );
    expect((await store.look(a))!.state, ClaimState.free);
    expect(await store.saveDocument(created.opened!.claim, document('C2')), isTrue);
    expect((await store.open(null))!.canvas.document, document('C2'));
  });

  test('a GitHub baseline is stored without touching the document or its claim', () async {
    final store = openWindow();
    await saveCanvases(store);
    final claim = (await store.open('a'))!.canvas.claim;
    await store.change(
      (latest) => LibraryChange(
        list([
          const LibraryEntry(
            id: 'a',
            name: 'A',
            isFolder: false,
            githubBaseline: (destination: testGitHubDestination, path: 'A.canvas.json'),
          ),
          ...latest!.files.skip(1),
        ]),
        committed: {'a': document('committed')},
      ),
    );
    expect(await store.saveDocument(claim, document('A2')), isTrue);
    final opened = (await store.open('a'))!;
    expect((opened.canvas.document, opened.canvas.committed), (document('A2'), document('committed')));
  });

  test('a refused or inconsistent change writes nothing', () async {
    final store = openWindow();
    await saveCanvases(store);
    final claim = (await store.open('a'))!.canvas.claim;
    final refused = <(LibraryChange Function(CanvasLibrary?), Matcher)>[
      (renaming('a', 'B'), throwsFormatExceptionWith('This name is already in use')),
      ((_) => LibraryChange(list(const [canvasB], currentId: 'b')), throwsFormatExceptionWith('Invalid parent folder')),
      (
        (latest) => LibraryChange(list([...latest!.files, const LibraryEntry(id: 'c', name: 'C', isFolder: false)])),
        throwsArgumentError,
      ),
    ];
    for (final (change, error) in refused) {
      await expectLater(store.change(change, leaving: claim), error);
    }
    expect((await store.look(claim))!.library.files.map((file) => file.name), ['A', 'Folder', 'B']);
    expect(await store.saveDocument(claim, document('A2')), isTrue);
  });

  test('one unreadable canvas stops only itself and stays as it is', () async {
    final store = openWindow();
    await saveCanvases(store);
    final claim = (await store.open('a'))!.canvas.claim;
    final older = jsonEncode(document('B1').toJson()..['version'] = CanvasDocument.version - 1);
    for (final text in ['not JSON', older, null]) {
      await damage(store, records: {(RecordKind.documents, 'b'): text});
      await expectLater(store.open('b', leaving: claim), throwsFormatException);
      final (:library, :state) = (await store.look(claim))!;
      expect((library.currentId, state), ('a', ClaimState.mine));
      final all = (await store.readAll())!;
      expect(all.document('a'), document('A1'));
      expect(() => all.document('b'), throwsFormatException);
      if (text != null) expect(all.text('b'), text);
    }
    await damage(
      store,
      records: {
        (RecordKind.committed, 'b'): older,
        (RecordKind.documents, 'b'): jsonEncode(document('B1').toJson()),
      },
    );
    await expectLater(store.open('b'), throwsFormatException);
    expect((await store.open('a'))!.canvas.document, document('A1'));
  });

  test('a library with baselines from an earlier version opens and can be changed', () async {
    final store = openWindow();
    await saveCanvases(store);
    // These also named the attachments, and kept a hash where no committed document was stored.
    Map<String, Object?> baseline(String path) => {
      'destination': testGitHubDestination.toJson(),
      'path': path,
      'attachments': {'attachments/00000000-0000-4000-8000-000000000000.png': '0' * 64},
    };
    final json = list(const [canvasA, folder, canvasB]).toJson();
    final [a as Map<String, Object?>, _, b as Map<String, Object?>] = json['entries']! as List<Object?>;
    a['githubBaseline'] = baseline('A.canvas.json');
    b['githubBaseline'] = {...baseline('Folder/B.canvas.json'), 'document': '0' * 64};
    await damage(
      store,
      library: jsonEncode(json),
      records: {(RecordKind.committed, 'a'): jsonEncode(document('committed').toJson())},
    );

    await store.change(renaming('folder', 'New'));
    final opened = (await store.open('a'))!;
    expect((opened.canvas.document, opened.canvas.committed), (document('A1'), document('committed')));
    expect(opened.library.files[1].name, 'New');
    final uncommitted = (await store.open('b'))!.canvas;
    expect((uncommitted.document, uncommitted.committed), (document('B1'), null));
  });

  test('an unreadable list is an error and never replaced', () async {
    final store = openWindow();
    await damage(store, records: {(RecordKind.documents, 'a'): 'unreadable'});
    LibraryChange replace(CanvasLibrary? _) => LibraryChange(list(const [canvasA]), documents: {'a': document('new')});

    for (final library in [null, 'not JSON']) {
      if (library != null) await damage(store, library: library);
      await expectLater(store.look(), throwsFormatException);
      await expectLater(store.open(null), throwsFormatException);
      await expectLater(store.change(replace), throwsFormatException);
    }
    await damage(store, library: jsonEncode(list(const [canvasA]).toJson()));
    expect(await storedText(store, 'a'), 'unreadable');
  });
}
