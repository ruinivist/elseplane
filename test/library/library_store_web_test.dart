// Verifies IndexedDB library records and transaction failure boundaries.

@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_store_codec.dart';
import 'package:elseplane/library/library_store_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:web/web.dart';

import '../canvas/frame_fixture.dart';
import '../support/dom_matchers.dart';
import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

void main() {
  final databaseNames = <String>[];

  setUp(databaseNames.clear);
  tearDown(() async {
    for (final name in databaseNames) {
      await _deleteDatabase(name);
    }
  });

  test('loads absent storage and reopens a saved library', () async {
    final name = _newDatabaseName(databaseNames);
    final store = IndexedDbLibraryStore(databaseName: name);
    expect(await store.load(), isNull);

    final library = CanvasLibrary(
      currentId: 'a',
      files: [
        CanvasFile(id: 'a', name: 'A', document: _document(CanvasBackgroundKind.dotGrid)),
        const CanvasFile(id: 'folder', name: 'Folder'),
        CanvasFile(
          id: 'b',
          name: 'B',
          parentId: 'folder',
          document: framedDocument,
        ),
      ],
    );
    await store.save(library, previous: null);

    final restored = (await IndexedDbLibraryStore(databaseName: name).load())!;
    expect(restored.currentId, 'a');
    expect(restored.path('b').map((file) => file.id), ['folder', 'b']);
    expect(restored.file('a').document!.toJson(), library.file('a').document!.toJson());
    expect(restored.file('b').document!.toJson(), library.file('b').document!.toJson());
  });

  test('a library saved with older baselines loads and can still be renamed', () async {
    final name = _newDatabaseName(databaseNames);
    final store = IndexedDbLibraryStore(databaseName: name);
    final file = _library().file('a');
    final saved = _library().replace(
      file.copyWith(githubBaseline: GitHubBaseline(testGitHubDestination, 'A.canvas.json', file.document!)),
    );
    await store.save(saved, previous: null);
    final metadata = await _readRecord(name, 'metadata', 'library');
    await _writeRecords(name, metadata: olderLibraryMetadata(metadata! as String));

    final loaded = (await store.load())!;
    await store.save(loaded.replace(loaded.file('b').copyWith(name: 'New')), previous: loaded);
    final restored = (await store.load())!;
    expect(restored.file('b').name, 'New');
    expect(restored.file('a').githubBaseline!.document, file.document);
  });

  test('a version 1 library gains committed documents without losing canvases', () async {
    final name = _newDatabaseName(databaseNames);
    final library = _library();
    await _writeRecords(
      name,
      metadata: LibraryStoreCodec.encodeMetadata(library),
      documents: LibraryStoreCodec.calculateWrites(null, library).documents.puts,
    );
    final store = IndexedDbLibraryStore(databaseName: name);
    final restored = (await store.load())!;
    expect(restored.file('a').document, library.file('a').document);
    expect(restored.file('b').document, library.file('b').document);

    final document = restored.file('a').document!;
    final baseline = GitHubBaseline(testGitHubDestination, 'A.canvas.json', document);
    final committed = restored.replace(restored.file('a').copyWith(githubBaseline: baseline));
    await store.save(committed, previous: restored);
    expect(await _readRecord(name, 'committedDocuments', 'a'), _encodeDocument(document));
    expect(await _readRecord(name, 'committedDocuments', 'b'), isNull);

    final edited = committed.replace(
      committed.file('a').copyWith(document: _document(CanvasBackgroundKind.plain)),
    );
    await store.save(edited, previous: committed);
    final reloaded = (await store.load())!.file('a');
    expect(reloaded.document, edited.file('a').document);
    expect(reloaded.githubBaseline!.document, document);

    await store.save(
      CanvasLibrary(currentId: 'b', files: [edited.file('b')]),
      previous: edited,
    );
    expect(await _readRecord(name, 'committedDocuments', 'a'), isNull);
  });

  test('a document-only save preserves a newer sibling record', () async {
    final name = _newDatabaseName(databaseNames);
    final store = IndexedDbLibraryStore(databaseName: name);
    await store.save(_library(), previous: null);
    final loaded = (await store.load())!;
    final newerSibling = _document(CanvasBackgroundKind.plain);
    await _writeRecords(name, documents: {'b': _encodeDocument(newerSibling)});
    final edited = loaded.replace(CanvasFile(id: 'a', name: 'A', document: _document(CanvasBackgroundKind.plain)));

    await store.save(edited, previous: loaded);

    final restored = (await store.load())!;
    expect(restored.file('a').document!.toJson(), edited.file('a').document!.toJson());
    expect(restored.file('b').document!.toJson(), newerSibling.toJson());
  });

  test('an outline-only edit is written and reopens with its hierarchy', () async {
    final name = _newDatabaseName(databaseNames);
    final store = IndexedDbLibraryStore(databaseName: name);
    final library = _library();
    final file = library.file('a');
    final document = file.document!.copyWith(
      elements: [
        for (final id in ['parent', 'child'])
          TextElementData(
            id: id,
            position: Offset.zero,
            size: const Size(200, 120),
            markdown: id,
            style: const TextNodeStyle(fontFamily: 'Inter'),
          ),
      ],
    );
    final previous = library.replace(file.copyWith(document: document));
    await store.save(previous, previous: null);
    final outlined = document.copyWith(
      outline: [
        CanvasOutlineNode(
          elementId: 'parent',
          children: [CanvasOutlineNode(elementId: 'child')],
        ),
      ],
    );
    await store.save(previous.replace(file.copyWith(document: outlined)), previous: previous);
    final restored = (await store.load())!;
    expect(restored.file('a').document, outlined);
    expect(restored.file('b').document, previous.file('b').document);
  });

  test('one older canvas or committed copy fails the library load without changing any record', () async {
    for (final storeName in ['documents', 'committedDocuments']) {
      final name = _newDatabaseName(databaseNames);
      final store = IndexedDbLibraryStore(databaseName: name);
      final library = _library();
      final file = library.file('b');
      final baseline = GitHubBaseline(testGitHubDestination, 'B.canvas.json', file.document!);
      await store.save(library.replace(file.copyWith(githubBaseline: baseline)), previous: null);
      final old = jsonEncode(file.document!.toJson()..['version'] = CanvasDocument.version - 1);
      await _writeRecords(name, storeName: storeName, documents: {'b': old});
      Future<List<Object?>> records() async => [
        await _readRecord(name, 'metadata', 'library'),
        for (final id in ['a', 'b']) await _readRecord(name, 'documents', id),
        await _readRecord(name, 'committedDocuments', 'b'),
      ];
      final before = await records();
      expect(before, contains(old));
      await expectLater(store.load(), throwsFormatException);
      expect(await records(), before);
    }
  });

  test('stale structural and document writes cannot create or revive records', () async {
    final name = _newDatabaseName(databaseNames);
    final store = IndexedDbLibraryStore(databaseName: name);
    final previous = _library();
    await store.save(previous, previous: null);
    final loaded = (await store.load())!;

    await _writeRecords(name, metadata: LibraryStoreCodec.encodeMetadata(loaded.select('b')));
    final editedDocument = _document(CanvasBackgroundKind.plain);
    final withNewCanvas = CanvasLibrary(
      currentId: loaded.currentId,
      files: [
        loaded.file('a').copyWith(document: editedDocument),
        loaded.file('b'),
        CanvasFile(id: 'c', name: 'C', document: _document(CanvasBackgroundKind.plain)),
      ],
    );
    await expectLater(
      store.save(withNewCanvas, previous: loaded),
      throwsStateErrorWith('Library metadata changed in another tab'),
    );
    final afterStructuralFailure = (await store.load())!;
    expect(afterStructuralFailure.currentId, 'b');
    expect(afterStructuralFailure.files.map((file) => file.id), ['a', 'b']);
    expect(afterStructuralFailure.file('a').document!.toJson(), loaded.file('a').document!.toJson());
    expect(await _readRecord(name, 'documents', 'c'), isNull);

    await _writeRecords(name, deleteDocuments: ['a']);
    final edited = loaded.replace(CanvasFile(id: 'a', name: 'A', document: _document(CanvasBackgroundKind.plain)));
    await expectLater(store.save(edited, previous: loaded), throwsStateErrorWith('Stale canvas record: a'));
    expect(await _readRecord(name, 'documents', 'a'), isNull);
  });

  test('rejects malformed documents and missing records on load', () async {
    final name = _newDatabaseName(databaseNames);
    final store = IndexedDbLibraryStore(databaseName: name);
    await store.save(_library(), previous: null);
    await _writeRecords(name, documents: {'a': 'not JSON'});
    await expectLater(store.load(), throwsFormatException);

    await _writeRecords(name, metadata: 'not JSON', documents: {'a': _encodeDocument(_library().file('a').document!)});
    await expectLater(store.load(), throwsFormatException);

    await _writeRecords(
      name,
      metadata: LibraryStoreCodec.encodeMetadata(_library()),
      documents: {'a': _encodeDocument(_library().file('a').document!)},
      deleteDocuments: ['b'],
    );
    await expectLater(store.load(), throwsFormatException);

    await _writeRecords(name, deleteMetadata: true);
    await expectLater(store.load(), throwsFormatException);
  });

  test('rejects unexpected metadata records on load', () async {
    final unexpectedOnly = _newDatabaseName(databaseNames);
    final store = IndexedDbLibraryStore(databaseName: unexpectedOnly);
    await _writeRecords(unexpectedOnly, metadataRecords: {'unexpected': 'not library metadata'});
    await expectLater(store.load(), throwsFormatException);

    final alongsideExpected = _newDatabaseName(databaseNames);
    await _writeRecords(
      alongsideExpected,
      metadata: LibraryStoreCodec.encodeMetadata(_library()),
      metadataRecords: {'unexpected': 'not library metadata'},
      documents: LibraryStoreCodec.calculateWrites(null, _library()).documents.puts,
    );
    await expectLater(IndexedDbLibraryStore(databaseName: alongsideExpected).load(), throwsFormatException);
  });

  test('first save refuses occupied stores without mutating them', () async {
    final unexpectedMetadata = _newDatabaseName(databaseNames);
    await _writeRecords(unexpectedMetadata, metadataRecords: {'unexpected': 'preserve me'});
    final metadataStore = IndexedDbLibraryStore(databaseName: unexpectedMetadata);
    await expectLater(metadataStore.save(_library(), previous: null), throwsStateErrorWith('Library already exists'));
    expect(await _readRecord(unexpectedMetadata, 'metadata', 'unexpected'), 'preserve me');
    expect(await _readRecord(unexpectedMetadata, 'metadata', 'library'), isNull);
    expect(await _readRecord(unexpectedMetadata, 'documents', 'a'), isNull);
    expect(await _readRecord(unexpectedMetadata, 'documents', 'b'), isNull);

    final orphanDocument = _newDatabaseName(databaseNames);
    await _writeRecords(orphanDocument, documents: {'orphan': 'preserve me'});
    final documentStore = IndexedDbLibraryStore(databaseName: orphanDocument);
    await expectLater(
      documentStore.save(_library(), previous: null),
      throwsStateErrorWith('Orphaned canvas documents exist'),
    );
    expect(await _readRecord(orphanDocument, 'metadata', 'library'), isNull);
    expect(await _readRecord(orphanDocument, 'documents', 'orphan'), 'preserve me');
    expect(await _readRecord(orphanDocument, 'documents', 'a'), isNull);
    expect(await _readRecord(orphanDocument, 'documents', 'b'), isNull);
  });

  test('aborted initialization rolls back its earlier metadata put', () async {
    final name = _newDatabaseName(databaseNames);
    await _createDatabase(name, inlineDocumentKey: true);
    final store = IndexedDbLibraryStore(databaseName: name);

    await expectLater(
      store.save(_library(), previous: null),
      // The inline key in _createDatabase makes the document put fail.
      throwsDomException('DataError'),
    );

    expect(await _readRecord(name, 'metadata', 'library'), isNull);
  });
}

String _newDatabaseName(List<String> names) {
  final name = 'elseplane-test-${const Uuid().v4()}';
  names.add(name);
  return name;
}

CanvasLibrary _library() => CanvasLibrary(
  currentId: 'a',
  files: [
    CanvasFile(id: 'a', name: 'A', document: _document(CanvasBackgroundKind.dotGrid)),
    CanvasFile(id: 'b', name: 'B', document: _document(CanvasBackgroundKind.dotGrid)),
  ],
);

CanvasDocument _document(CanvasBackgroundKind background) => CanvasDocument(background: background, elements: []);

String _encodeDocument(CanvasDocument document) => jsonEncode(document.toJson());

Future<IDBDatabase> _openDatabase(String name, {bool inlineDocumentKey = false}) {
  // A new database gets version 1, the layout before committed documents. An existing one keeps its version.
  final request = window.indexedDB.open(name);
  final result = Completer<IDBDatabase>();
  request.onupgradeneeded = ((Event _) {
    final database = request.result! as IDBDatabase..createObjectStore('metadata');
    if (inlineDocumentKey) {
      // This forces a document put to fail after the metadata put is queued.
      database.createObjectStore('documents', IDBObjectStoreParameters(keyPath: 'id'.toJS));
    } else {
      database.createObjectStore('documents');
    }
  }).toJS;
  request.onsuccess = ((Event _) {
    if (!result.isCompleted) result.complete(request.result! as IDBDatabase);
  }).toJS;
  request.onerror = ((Event _) {
    if (!result.isCompleted) result.completeError(request.error ?? StateError('Could not open test database'));
  }).toJS;
  return result.future;
}

Future<void> _writeRecords(
  String name, {
  String? metadata,
  bool deleteMetadata = false,
  Map<String, String> metadataRecords = const {},
  String storeName = 'documents',
  Map<String, String> documents = const {},
  List<String> deleteDocuments = const [],
}) async {
  final database = await _openDatabase(name);
  try {
    final transaction = database.transaction(
      <JSAny?>['metadata'.toJS, storeName.toJS].toJS,
      'readwrite',
    );
    final completed = _completed(transaction);
    final metadataStore = transaction.objectStore('metadata');
    if (metadata != null) metadataStore.put(metadata.toJS, 'library'.toJS);
    if (deleteMetadata) metadataStore.delete('library'.toJS);
    for (final entry in metadataRecords.entries) {
      metadataStore.put(entry.value.toJS, entry.key.toJS);
    }
    final documentStore = transaction.objectStore(storeName);
    for (final entry in documents.entries) {
      documentStore.put(entry.value.toJS, entry.key.toJS);
    }
    for (final id in deleteDocuments) {
      documentStore.delete(id.toJS);
    }
    await completed;
  } finally {
    database.close();
  }
}

Future<Object?> _readRecord(String name, String storeName, String key) async {
  final database = await _openDatabase(name);
  try {
    final transaction = database.transaction(storeName.toJS, 'readonly');
    final completed = _completed(transaction);
    final request = transaction.objectStore(storeName).get(key.toJS);
    final value = Completer<Object?>();
    request.onsuccess = ((Event _) => value.complete(request.result.dartify())).toJS;
    request.onerror = ((Event _) => value.completeError(
      request.error ?? StateError('Could not read test record'),
    )).toJS;
    final result = await value.future;
    await completed;
    return result;
  } finally {
    database.close();
  }
}

Future<void> _createDatabase(String name, {bool inlineDocumentKey = false}) async {
  final database = await _openDatabase(name, inlineDocumentKey: inlineDocumentKey);
  database.close();
}

Future<void> _deleteDatabase(String name) {
  final request = window.indexedDB.deleteDatabase(name);
  final result = Completer<void>();
  request.onsuccess = ((Event _) => result.complete()).toJS;
  request.onerror = ((Event _) => result.completeError(
    request.error ?? StateError('Could not delete test database'),
  )).toJS;
  return result.future;
}

Future<void> _completed(IDBTransaction transaction) {
  final result = Completer<void>();
  transaction.oncomplete = ((Event _) => result.complete()).toJS;
  transaction.onabort = ((Event _) => result.completeError(
    transaction.error ?? StateError('Test transaction aborted'),
  )).toJS;
  return result.future;
}
