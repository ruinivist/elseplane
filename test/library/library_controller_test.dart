// Checks revision-aware saves, queued file operations, and transfer replacement.
// Exercises the library controller independently of editor widgets and browser storage.

import 'dart:async';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

// ---------- Tests ----------

void main() {
  late TestLibraryStore store;
  late LibraryController controller;

  setUp(() async {
    store = TestLibraryStore.empty();
    controller = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    await controller.load();
  });
  tearDown(() => controller.dispose());

  test('an older successful write cannot acknowledge a newer pending revision', () async {
    final id = controller.library.currentId;
    final first = _document(CanvasBackgroundKind.plain);
    final second = _document(CanvasBackgroundKind.dotGrid);
    final save = store.pauseNextSave();
    controller.updateDocument(id, first);
    final saving = controller.flush();
    await save.started.future;
    controller.updateDocument(id, second);
    expect(store.writes.single.next.current.document, same(first));
    expect(store.writes.single.previous, isNull);
    expect(controller.isDirty, isTrue);
    expect(controller.snapshot.current.document, same(second));
    save.release.complete();
    await saving;
    expect(store.writes.map((write) => write.next.current.document), [first, second]);
    expect(store.writes.last.previous, same(store.writes.first.next));
    expect(controller.library.current.document, same(second));
    expect(controller.isDirty, isFalse);
  });

  test('failed autosave remains dirty and an explicit retry clears its error', () async {
    store.failSaves = true;
    final document = _document(CanvasBackgroundKind.plain);
    final failed = Completer<void>();
    controller.addListener(() {
      if (controller.saveError != null && !failed.isCompleted) failed.complete();
    });
    controller.updateDocument(controller.library.currentId, document);
    await failed.future;
    expect(controller.isDirty, isTrue);
    expect(controller.saveError, isNotNull);
    expect(controller.snapshot.current.document, same(document));
    store.failSaves = false;
    await controller.flush();
    expect(store.writes.map((write) => write.previous), [null, null]);
    expect(controller.library.current.document, same(document));
    expect(controller.isDirty, isFalse);
    expect(controller.saveError, isNull);
  });

  for (final (source, start) in <(String, Future<void> Function(LibraryController))>[
    ('an autosave', (controller) => controller.autosave()),
    ('a flush', (controller) => controller.flush()),
    ('a file operation', (controller) => controller.rename(controller.library.currentId, 'Renamed')),
  ]) {
    testWidgets('an edit left unsaved by $source is tried again every 5 seconds until it saves', (tester) async {
      final (store, controller) = await _loadedController();
      store.failSaves = true;
      final document = _document(CanvasBackgroundKind.plain);
      controller.updateDocument(controller.library.currentId, document);
      unawaited(start(controller).catchError((Object _) {}));
      await tester.pump();
      expect(store.writes, hasLength(1));

      await tester.pump(const Duration(milliseconds: 4999));
      expect(store.writes, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(store.writes, hasLength(2));
      expect(controller.saveError, isNotNull);

      store.failSaves = false;
      await tester.pump(const Duration(seconds: 5));
      expect(store.library.current.document, same(document));
      expect(controller.isDirty, isFalse);
      expect(controller.saveError, isNull);
      // The test binding also fails this test if a timer is still running here.
    });
  }

  testWidgets('a new edit after a failed save does not wait for the retry', (tester) async {
    final (store, controller) = await _loadedController();
    store.failSaves = true;
    final id = controller.library.currentId;
    controller.updateDocument(id, _document(CanvasBackgroundKind.plain));
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.writes, hasLength(1));

    store.failSaves = false;
    final newer = _document(CanvasBackgroundKind.dotGrid);
    controller.updateDocument(id, newer);
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.library.current.document, same(newer));
  });

  testWidgets('no retry is left when a queued operation saves the edit', (tester) async {
    final (store, controller) = await _loadedController();
    store
      ..failSaves = true
      ..saveError = () {
        store.failSaves = false;
        return StateError('storage unavailable once');
      };
    final id = controller.library.currentId;
    controller.updateDocument(id, _document(CanvasBackgroundKind.plain));
    unawaited(controller.autosave());
    unawaited(controller.rename(id, 'Renamed'));
    await tester.pump();

    expect(controller.library.current.name, 'Renamed');
    expect(controller.isDirty, isFalse);
    // The test binding fails this test if the retry timer is still running here.
  });

  testWidgets('nothing is tried again after disposal', (tester) async {
    final (store, controller) = await _loadedController(dispose: false);
    store.failSaves = true;
    controller.updateDocument(controller.library.currentId, _document(CanvasBackgroundKind.plain));
    await tester.pump(const Duration(milliseconds: 300));
    controller.dispose();
    await tester.pump();
    final attempts = store.writes.length;
    await tester.pump(const Duration(seconds: 10));
    expect(store.writes, hasLength(attempts));
  });

  test('queued file operations merge current metadata and retain captured file targets', () async {
    final originalId = controller.library.currentId;
    final other = CanvasFile(id: 'other', name: 'Other', document: CanvasLibrary.emptyDocument);
    await controller.create(other, openId: originalId);
    final save = store.pauseNextSave();
    final first = _document(CanvasBackgroundKind.plain);
    controller.updateDocument(originalId, first);
    final saving = controller.flush();
    await save.started.future;
    final renaming = controller.rename(originalId, 'Renamed');
    final selecting = controller.select(other.id);
    save.release.complete();
    await Future.wait([saving, renaming, selecting]);
    final lateDocument = _document(CanvasBackgroundKind.dotGrid);
    controller.updateDocument(originalId, lateDocument);
    await controller.flush();
    expect(controller.library.currentId, other.id);
    expect(controller.library.file(originalId).name, 'Renamed');
    expect(controller.library.file(originalId).document, same(lateDocument));
    expect(controller.library.current.document, same(other.document));
  });

  test('ordinary file operations and edits preserve the GitHub destination', () async {
    final id = controller.library.currentId;
    await controller.setGitHubDestination(testGitHubDestination);
    await controller.create(
      const CanvasFile(id: 'folder', name: 'Folder'),
      openId: id,
    );
    await controller.create(
      CanvasFile(id: 'other', name: 'Other', parentId: 'folder', document: CanvasLibrary.emptyDocument),
    );
    await controller.rename(id, 'Renamed');
    await controller.move(id, parentId: 'folder');
    controller.updateDocument(id, _document(CanvasBackgroundKind.plain));
    await controller.flush();
    await controller.select('other');

    expect(controller.library.githubDestination?.toJson(), testGitHubDestination.toJson());
    expect(controller.library.file(id).document, isNotNull);
  });

  test('the first metadata save sends a full library with no previous snapshot', () async {
    final initial = controller.library;

    await controller.setGitHubDestination(testGitHubDestination);

    expect(store.writes, hasLength(1));
    expect(store.writes.single.previous, isNull);
    expect(store.writes.single.next.current.document, same(initial.current.document));
    expect(store.writes.single.next.githubDestination?.toJson(), testGitHubDestination.toJson());
  });

  test('the first write after load uses the loaded library as previous', () async {
    controller.dispose();
    final saved = CanvasLibrary.initial();
    store = TestLibraryStore.withLibrary(saved);
    controller = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    await controller.load();

    await controller.rename(saved.currentId, 'Loaded');

    expect(store.writes.single.previous, same(saved));
    expect(store.writes.single.next.current.name, 'Loaded');
  });

  test('GitHub baseline saves compare against the published library', () async {
    final id = controller.library.currentId;
    await controller.setGitHubDestination(testGitHubDestination);
    final previous = controller.library;
    final baseline = GitHubBaseline.capture(
      testGitHubDestination,
      '${previous.current.name}.canvas.json',
      previous.current.document!,
      const {},
    );

    await controller.saveGitHubBaseline(id, baseline);

    expect(store.writes.last.previous, same(previous));
    expect(store.writes.last.next.file(id).githubBaseline, same(baseline));
    expect(store.writes.last.next.file(id).document, same(previous.file(id).document));
  });

  test('loading recovers a committed document only while its old hash still matches', () async {
    final committed = _document(CanvasBackgroundKind.plain);
    final edited = _document(CanvasBackgroundKind.dotGrid);
    final saved = CanvasLibrary(
      currentId: 'same',
      files: [
        CanvasFile(
          id: 'same',
          name: 'Same',
          document: committed,
          githubBaseline: legacyGitHubBaseline('Same.canvas.json', committed),
        ),
        CanvasFile(
          id: 'edited',
          name: 'Edited',
          document: edited,
          githubBaseline: legacyGitHubBaseline('Edited.canvas.json', committed),
        ),
      ],
    );
    store = TestLibraryStore.withLibrary(saved);
    controller = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    await controller.load();

    expect(store.writes.single.previous, same(saved));
    expect(controller.library.file('same').githubBaseline!.document, same(committed));
    expect(controller.library.file('edited').githubBaseline, same(saved.file('edited').githubBaseline));
  });

  test('a failed baseline upgrade still loads the library', () async {
    final document = _document(CanvasBackgroundKind.plain);
    final initial = CanvasLibrary.initial(document);
    final saved = initial.replace(
      initial.current.copyWith(githubBaseline: legacyGitHubBaseline('Untitled.canvas.json', document)),
    );
    store = TestLibraryStore.withLibrary(saved)..failSaves = true;
    controller = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    await controller.load();
    expect(controller.library, same(saved));
    expect(controller.saveError, isNull);
  });

  test('create, rename and move reject names the library does not allow', () async {
    await controller.create(const CanvasFile(id: 'projects', name: 'Projects'));
    await controller.create(const CanvasFile(id: 'lower-projects', name: 'projects'));
    await controller.create(CanvasFile(id: 'map', name: 'Map', document: CanvasLibrary.emptyDocument));
    await controller.create(
      CanvasFile(id: 'nested-map', name: 'Map', parentId: 'projects', document: CanvasLibrary.emptyDocument),
    );
    // Only folders reserve this name.
    await controller.create(
      CanvasFile(id: 'canvas', name: 'attachments', parentId: 'projects', document: CanvasLibrary.emptyDocument),
    );
    final before = controller.library;

    for (final (change, message) in [
      (() => controller.create(const CanvasFile(id: 'new', name: 'Projects')), 'This name is already in use'),
      (() => controller.create(const CanvasFile(id: 'new', name: '.git')), 'Reserved folder name: .git'),
      (() => controller.rename('lower-projects', 'Projects'), 'This name is already in use'),
      (() => controller.rename('lower-projects', 'attachments'), 'Reserved folder name: attachments'),
      (() => controller.move('nested-map', parentId: null), 'This name is already in use'),
    ]) {
      await expectLater(
        change(),
        throwsFormatExceptionWith(message),
      );
    }
    expect(controller.library, same(before));
  });

  test('last-canvas replacement checks Untitled with exact spelling', () async {
    await controller.create(const CanvasFile(id: 'lower-folder', name: 'untitled'));

    await controller.delete(controller.library.currentId);

    expect(controller.library.files.where((file) => file.name == 'Untitled' && !file.isFolder), hasLength(1));
    expect(controller.library.files.where((file) => file.name == 'untitled' && file.isFolder), hasLength(1));
  });

  test('changing GitHub destination preserves local documents', () async {
    final id = controller.library.currentId;
    final document = controller.library.current.document;
    await controller.setGitHubDestination(testGitHubDestination);
    await controller.setGitHubDestination(
      const GitHubDestination(accountId: 1, repositoryId: 2, owner: 'renamed', repository: 'repo', branch: 'main'),
    );
    await controller.setGitHubDestination(
      const GitHubDestination(accountId: 1, repositoryId: 2, owner: 'renamed', repository: 'repo', branch: 'next'),
    );

    expect(controller.library.files.map((file) => file.id), [id]);
    expect(controller.library.file(id).document, same(document));
  });

  test('the editor lifetime changes only after a successful overwrite or switch', () async {
    final originalToken = controller.documentToken;
    final id = controller.library.currentId;
    controller.updateDocument(id, _document(CanvasBackgroundKind.plain));
    await controller.flush();
    await controller.rename(id, 'Renamed');
    expect(controller.documentToken, same(originalToken));

    final candidate = testTransferImport(
      canvases: {'Renamed.canvas.json': _document(CanvasBackgroundKind.dotGrid)},
    );
    var merge = await controller.previewTransferImport(candidate);
    store.failSaves = true;
    final failed = await controller.importTransfer(merge, confirmedOverwritePaths: merge.overwritePaths);
    expect(failed.failure?.stage, TransferFailureStage.publication);
    expect(controller.documentToken, same(originalToken));
    expect(controller.library.file(id).document?.background, CanvasBackgroundKind.plain);

    store.failSaves = false;
    merge = await controller.previewTransferImport(candidate);
    final result = await controller.importTransfer(merge, confirmedOverwritePaths: merge.overwritePaths);
    expect(result.metadataSaved, isTrue);
    expect(store.writes.last.previous?.file(id).document?.background, CanvasBackgroundKind.plain);
    expect(store.writes.last.next.file(id).document?.background, CanvasBackgroundKind.dotGrid);
    expect(controller.documentToken, isNot(same(originalToken)));
    final replacedToken = controller.documentToken;
    await controller.create(CanvasFile(id: 'other', name: 'Other', document: CanvasLibrary.emptyDocument));
    expect(controller.documentToken, isNot(same(replacedToken)));
  });

  test('a failed flush blocks structural changes and the queue permits retry', () async {
    final id = controller.library.currentId;
    final document = _document(CanvasBackgroundKind.plain);
    controller.updateDocument(id, document);
    store.failSaves = true;
    await expectLater(controller.rename(id, 'Renamed'), throwsStateError);
    expect(controller.library.current.name, 'Untitled');
    expect(controller.isDirty, isTrue);
    store.failSaves = false;
    await controller.rename(id, 'Renamed');
    expect(controller.library.current.name, 'Renamed');
    expect(controller.library.current.document, same(document));
    expect(controller.isDirty, isFalse);
  });

  test('deletion discards writes queued for the removed file during its metadata commit', () async {
    final id = controller.library.currentId;
    final save = store.pauseNextSave();
    final deleting = controller.delete(id);
    await save.started.future;
    controller.updateDocument(id, _document(CanvasBackgroundKind.plain));
    final staleSave = controller.flush();
    save.release.complete();
    await deleting;
    await staleSave;
    expect(controller.library.currentId, isNot(id));
    expect(controller.library.files, hasLength(1));
    expect(controller.isDirty, isFalse);
  });
}

// ---------- Fixtures ----------

/// A controller created inside the test, so its timers follow the test clock.
Future<(TestLibraryStore, LibraryController)> _loadedController({bool dispose = true}) async {
  final store = TestLibraryStore.empty();
  final controller = LibraryController(
    store: store,
    attachments: Attachments(TestAttachmentStore()),
    files: TestProjectFiles(),
  );
  if (dispose) addTearDown(controller.dispose);
  await controller.load();
  return (store, controller);
}

CanvasDocument _document(CanvasBackgroundKind background) => CanvasDocument(background: background, elements: []);
