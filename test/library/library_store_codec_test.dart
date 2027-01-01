import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_store_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

void main() {
  test('canvas edits write only the changed document record', () {
    final previous = _library();
    final updated = previous.replace(CanvasFile(id: 'a', name: 'A', document: _document(CanvasBackgroundKind.plain)));

    final writes = LibraryStoreCodec.calculateWrites(previous, updated);

    expect(writes.metadata, isNull);
    expect(writes.documents.puts, {'a': jsonEncode(updated.file('a').document!.toJson())});
    expect(writes.documents.deletes, isEmpty);
  });

  test('metadata changes and moves do not rewrite unchanged documents', () {
    final previous = _library();
    final renamed = previous.replace(CanvasFile(id: 'a', name: 'Renamed', document: previous.file('a').document));
    final destination = previous.move('a', parentId: 'folder');

    for (final next in [renamed, destination]) {
      final writes = LibraryStoreCodec.calculateWrites(previous, next);
      final metadata = jsonDecode(writes.metadata!) as Map<String, dynamic>;
      expect(metadata.keys, ['version', 'currentId', 'githubDestination', 'entries']);
      expect(
        (metadata['entries'] as List<dynamic>).every((entry) => !(entry as Map).containsKey('document')),
        isTrue,
      );
      expect(writes.documents.puts, isEmpty);
      expect(writes.documents.deletes, isEmpty);
    }
    final movedEntries =
        (jsonDecode(LibraryStoreCodec.calculateWrites(previous, destination).metadata!)
                as Map<String, dynamic>)['entries']
            as List<dynamic>;
    final movedEntry = movedEntries.cast<Map<String, dynamic>>().singleWhere((entry) => entry['id'] == 'a');
    expect(movedEntry['parentId'], 'folder');
  });

  test('create and delete include the metadata and exact document records', () {
    final previous = _library();
    final created = CanvasLibrary(
      currentId: previous.currentId,
      files: [
        ...previous.files,
        CanvasFile(id: 'c', name: 'C', document: _document(CanvasBackgroundKind.plain)),
      ],
    );
    final deleted = CanvasLibrary(
      currentId: previous.currentId,
      files: previous.files.where((file) => file.id != 'b').toList(),
    );

    final createWrites = LibraryStoreCodec.calculateWrites(previous, created);
    expect(createWrites.metadata, isNotNull);
    expect(createWrites.documents.puts.keys, ['c']);
    expect(createWrites.documents.deletes, isEmpty);

    final deleteWrites = LibraryStoreCodec.calculateWrites(previous, deleted);
    expect(deleteWrites.metadata, isNotNull);
    expect(deleteWrites.documents.puts, isEmpty);
    expect(deleteWrites.documents.deletes, ['b']);
  });

  test('equivalent metadata and identical documents produce no writes', () {
    final previous = _library().copyWith(githubDestination: testGitHubDestination);
    final next = CanvasLibrary(
      currentId: previous.currentId,
      githubDestination: GitHubDestination.fromJson(testGitHubDestination.toJson()),
      files: [...previous.files],
    );

    expect(LibraryStoreCodec.calculateWrites(previous, next).isEmpty, isTrue);
  });

  test('write calculation rejects an invalid next library', () {
    final invalid = CanvasLibrary(
      currentId: '',
      files: [CanvasFile(id: '', name: 'A', document: _document(CanvasBackgroundKind.plain))],
    );

    expect(
      () => LibraryStoreCodec.calculateWrites(null, invalid),
      throwsFormatExceptionWith('Invalid file name or id'),
    );
  });

  test('a first save writes every record, and decoding restores them', () {
    final document = _document(CanvasBackgroundKind.dotGrid);
    final baseline = GitHubBaseline(testGitHubDestination, 'A.canvas.json', document);
    final library = CanvasLibrary(
      currentId: 'a',
      githubDestination: testGitHubDestination,
      files: [
        CanvasFile(id: 'a', name: 'A', document: document, githubBaseline: baseline),
        const CanvasFile(id: 'folder', name: 'Folder'),
        CanvasFile(id: 'b', name: 'B', parentId: 'folder', document: _document(CanvasBackgroundKind.plain)),
      ],
    );
    final writes = LibraryStoreCodec.calculateWrites(null, library);
    expect(writes.documents.puts.keys, ['a', 'b']);
    expect(writes.documents.deletes, isEmpty);

    final restored = LibraryStoreCodec.decodeRecords(
      writes.metadata!,
      writes.documents.puts,
      writes.committedDocuments.puts,
    );

    expect(restored.currentId, 'a');
    expect(restored.githubDestination?.toJson(), testGitHubDestination.toJson());
    expect(restored.files.map((file) => (file.id, file.name, file.parentId, file.document)), [
      for (final file in library.files) (file.id, file.name, file.parentId, file.document),
    ]);
    expect(restored.current.githubBaseline!.toJson(), baseline.toJson());
    expect(restored.current.githubBaseline!.document, document);
    expect(restored.file('b').githubBaseline, isNull);
  });

  test('a committed document has its own record, written only when the baseline changes', () {
    final previous = _library();
    final file = previous.file('a');
    final baseline = GitHubBaseline(testGitHubDestination, 'A.canvas.json', file.document!);
    final committed = previous.replace(file.copyWith(githubBaseline: baseline));

    final commit = LibraryStoreCodec.calculateWrites(previous, committed);
    expect(commit.committedDocuments.puts, {'a': jsonEncode(file.document!.toJson())});
    expect(commit.documents.isEmpty, isTrue);
    expect(commit.metadata, isNot(contains('"background"')));

    final edited = committed.replace(
      committed.file('a').copyWith(document: _document(CanvasBackgroundKind.plain)),
    );
    final edit = LibraryStoreCodec.calculateWrites(committed, edited);
    expect(edit.documents.puts.keys, ['a']);
    expect(edit.committedDocuments.isEmpty, isTrue);
    expect(edit.metadata, isNull);

    final deleted = committed.copyWith(
      currentId: 'b',
      files: committed.files.where((file) => file.id != 'a').toList(),
    );
    expect(LibraryStoreCodec.calculateWrites(committed, deleted).committedDocuments.deletes, ['a']);
  });

  test('committed records must match the baselines in metadata', () {
    final previous = _library();
    final file = previous.file('a');
    final baseline = GitHubBaseline(testGitHubDestination, 'A.canvas.json', file.document!);
    final writes = LibraryStoreCodec.calculateWrites(
      null,
      previous.replace(file.copyWith(githubBaseline: baseline)),
    );
    for (final (committed, message) in [
      (<String, String>{}, 'GitHub baseline does not match its document record'),
      (
        {...writes.committedDocuments.puts, 'b': writes.documents.puts['b']!},
        'Library committed records do not match metadata',
      ),
    ]) {
      expect(
        () => LibraryStoreCodec.decodeRecords(writes.metadata!, writes.documents.puts, committed),
        throwsFormatExceptionWith(message),
        reason: message,
      );
    }
  });

  test('metadata from older versions loads without its hashes and still counts as the same library', () {
    final file = _library().file('a');
    final library = _library().replace(
      file.copyWith(githubBaseline: GitHubBaseline(testGitHubDestination, 'A.canvas.json', file.document!)),
    );
    final writes = LibraryStoreCodec.calculateWrites(null, library);
    final older = olderLibraryMetadata(writes.metadata!);
    final restored = LibraryStoreCodec.decodeRecords(older, writes.documents.puts, writes.committedDocuments.puts);
    expect(restored.file('a').githubBaseline!.document, file.document);
    expect(restored.file('b').githubBaseline, isNull);
    expect(LibraryStoreCodec.isMetadataOf(restored, older), isTrue);
    expect(LibraryStoreCodec.isMetadataOf(restored.copyWith(currentId: 'b'), older), isFalse);
  });

  test('record codec rejects invalid metadata, missing documents, and extra documents', () {
    final valid = LibraryStoreCodec.calculateWrites(null, _library());
    final documents = valid.documents.puts;
    final entries = (jsonDecode(valid.metadata!) as Map<String, dynamic>)['entries'] as List<dynamic>;
    String metadata(Map<String, Object?> change) =>
        jsonEncode({...jsonDecode(valid.metadata!) as Map<String, dynamic>, ...change});
    expect(LibraryStoreCodec.decodeRecords(metadata({}), documents, const {}).files, hasLength(3));

    for (final (metadata, documents, message) in [
      (valid.metadata!, {...documents}..remove('b'), 'Library canvas records do not match metadata'),
      (valid.metadata!, {...documents, 'extra': documents['a']!}, 'Library canvas records do not match metadata'),
      (metadata({'version': 3}), documents, 'Invalid library metadata version'),
      (metadata({'unknown': false}), documents, 'Invalid library metadata fields'),
      (
        metadata({
          'entries': [
            ...entries.take(2),
            {...entries.last as Map<String, dynamic>, 'parentId': 'folder'},
          ],
        }),
        documents,
        'Folder cycle',
      ),
    ]) {
      expect(
        () => LibraryStoreCodec.decodeRecords(metadata, documents, const {}),
        throwsFormatExceptionWith(message),
        reason: message,
      );
    }
  });
}

CanvasLibrary _library() => CanvasLibrary(
  currentId: 'a',
  files: [
    CanvasFile(id: 'a', name: 'A', document: _document(CanvasBackgroundKind.dotGrid)),
    CanvasFile(id: 'b', name: 'B', document: _document(CanvasBackgroundKind.plain)),
    const CanvasFile(id: 'folder', name: 'Folder'),
  ],
);

CanvasDocument _document(CanvasBackgroundKind background) => CanvasDocument(background: background, elements: []);
