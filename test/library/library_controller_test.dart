// Checks when the open canvas is saved, and what file actions do to it and to the rest of the library.

import 'dart:async';
import 'dart:ui';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

// ---------- Tests ----------

void main() {
  late TestCanvasStore store;
  late LibraryController controller;

  setUp(() async {
    store = TestCanvasStore.holding([
      testCanvas('a', 'A', document: _text('A1')),
      testFolder('folder', 'Folder'),
      testCanvas('b', 'B', parentId: 'folder', document: _text('B1')),
    ]);
    controller = await _open(store);
  });

  // ---------- Saving ----------

  for (final (name, store) in [
    ('the first save', TestCanvasStore.empty()),
    ('a later save', TestCanvasStore(_text('stored'))),
  ]) {
    test('an edit during $name is saved too', () async {
      final controller = await _open(store);
      final paused = store.pauseNextSave();
      controller.update(_text('first'));
      final saving = controller.save();
      await paused.started.future;
      final second = _text('second');
      controller.update(second);
      paused.release.complete();
      await saving;
      expect(controller.document, same(second));
      expect(store.document(), second);
      expect(store.writes, hasLength(2));
    });
  }

  test('an edit writes only its canvas, and a file action only the list', () async {
    store.writes.clear();
    var announced = 0;
    controller.contentSaved.listen((_) => announced++);
    controller.update(_text('A2'));
    await controller.save();
    await controller.save();
    expect(announced, 1);
    await controller.rename('a', 'New');
    await controller.move('b', parentId: null);
    expect(store.writes, [
      {'documents/a'},
      {'list'},
      {'list'},
    ]);
    expect(store.document('a'), _text('A2'));
    expect(store.document('b'), _text('B1'));
  });

  for (final (source, start) in <(String, Future<void> Function(LibraryController))>[
    ('the background', (controller) => controller.autosave()),
    ('a requested save', (controller) => controller.save()),
    ('a file action', (controller) => controller.rename(controller.openId, 'Renamed')),
  ]) {
    testWidgets('an edit that $source could not save is tried again every 5 seconds', (tester) async {
      final store = TestCanvasStore.empty();
      final controller = await _open(store);
      store.failSaves = true;
      final document = _text('typed');
      controller.update(document);
      unawaited(start(controller).catchError((Object _) {}));
      await tester.pump();
      expect(store.writes, hasLength(1));

      await tester.pump(const Duration(milliseconds: 4999));
      expect(store.writes, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(store.writes, hasLength(2));
      expect(controller.saveError, isNotNull);
      expect(controller.document, same(document));

      store.failSaves = false;
      await tester.pump(const Duration(seconds: 5));
      expect(store.document(), document);
      expect(controller.saveError, isNull);
      // The test binding also fails this test if a timer is still running here.
    });
  }

  testWidgets('a new edit after a failed save does not wait for the retry', (tester) async {
    final store = TestCanvasStore.empty();
    final controller = await _open(store);
    store.failSaves = true;
    controller.update(_text('first'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.writes, hasLength(1));

    store.failSaves = false;
    controller.update(_text('second'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.document(), _text('second'));
  });

  testWidgets('an edit made during a slow save that fails is tried again', (tester) async {
    final store = TestCanvasStore.empty();
    final controller = await _open(store);
    final paused = store.pauseNextSave();
    controller.update(_text('first'));
    await tester.pump(const Duration(milliseconds: 300));
    final second = _text('second');
    controller.update(second);
    await tester.pump(const Duration(milliseconds: 300));
    store.failSaves = true;
    paused.release.complete();
    await tester.pump();
    expect(controller.saveError, isNotNull);

    store.failSaves = false;
    await tester.pump(const Duration(seconds: 5));
    expect(store.document(), second);
    expect(controller.saveError, isNull);
  });

  testWidgets('disposal saves the last edit and ends the retries', (tester) async {
    final store = TestCanvasStore.empty();
    final controller = await _open(store, dispose: false);
    store.failSaves = true;
    controller.update(_text('typed'));
    await tester.pump(const Duration(milliseconds: 300));
    controller.dispose();
    await tester.pump();
    expect(store.writes, hasLength(2));
    await tester.pump(const Duration(seconds: 10));
    expect(store.writes, hasLength(2));
  });

  // ---------- The first canvas ----------

  test('moving around an untouched first canvas stores nothing, but its view is stored with it', () async {
    final store = TestCanvasStore.empty();
    final controller = await _open(store);
    const view = (offset: Offset(18, -9), scale: 1.25);
    controller.update(controller.document.copyWith(viewport: view));
    await controller.save();
    expect(store.writes, isEmpty);

    await controller.setGitHubDestination(testGitHubDestination);
    expect(store.document().viewport, view);
    expect(store.library.githubDestination!.toJson(), testGitHubDestination.toJson());
  });

  test('two untouched new canvases in a row are both stored and open again', () async {
    final store = TestCanvasStore.empty();
    final controller = await _open(store);
    final first = controller.openId;
    await controller.create(const LibraryEntry(id: 'second', name: 'Second', isFolder: false));
    await controller.create(const LibraryEntry(id: 'third', name: 'Third', isFolder: false));
    expect(store.library.canvases.map((file) => file.name), ['Untitled', 'Second', 'Third']);
    for (final id in [first, 'second']) {
      await controller.openCanvas(id);
      controller.update(_text(id));
      await controller.save();
      expect(store.document(id), _text(id));
    }
  });

  test('an edit during the first file action is saved too', () async {
    final store = TestCanvasStore.empty();
    final controller = await _open(store);
    final paused = store.pauseNextSave();
    final renaming = controller.rename(controller.openId, 'Renamed');
    await paused.started.future;
    final typed = _text('typed');
    controller.update(typed);
    final saving = controller.save();
    paused.release.complete();
    await Future.wait([renaming, saving]);
    expect(store.current.name, 'Renamed');
    expect(store.document(), typed);
  });

  test('two windows that start without a library both keep their first canvas', () async {
    final store = TestCanvasStore.empty();
    final (first, second) = (await _open(store), await _open(store));
    for (final (window, text) in [(first, 'one'), (second, 'two')]) {
      window.update(_text(text));
      await window.save();
    }
    expect(store.library.canvases.map((file) => (file.name, store.document(file.id))), [
      ('Untitled', _text('one')),
      ('Untitled 2', _text('two')),
    ]);
  });

  // ---------- Unreadable canvases ----------

  test('a start with an unreadable canvas opens another one and says so', () async {
    store
      ..damage('a')
      ..writes.clear();
    final saved = store.saved;
    final reports = <String>[];
    final controller = await _open(store, report: reports.add);
    expect((controller.openId, controller.document), ('b', _text('B1')));
    expect(reports, ['Could not open “A”. It is still in your files.']);
    expect(controller.library.canvasPaths, {'A.canvas.json': 'a', 'Folder/B.canvas.json': 'b'});
    await expectLater(controller.openCanvas('a'), throwsFormatException);
    expect(controller.openId, 'b');
    expect(store.saved['documents/a'], saved['documents/a']);
    // Only what opens next time changed.
    expect(store.writes, [
      {'list'},
    ]);
  });

  test('a canvas whose record is lost stops only itself and can be deleted', () async {
    store.lose(RecordKind.documents, 'a');
    final reports = <String>[];
    final controller = await _open(store, report: reports.add);
    expect(controller.openId, 'b');
    expect(reports, ['Could not open “A”. It is still in your files.']);
    controller.update(_text('B2'));
    await controller.save();
    await expectLater(controller.exportLibrary(), throwsFormatException);
    await controller.create(testCanvas('c', 'C').entry);
    await controller.delete('b', seen: await controller.see());
    await controller.delete('a', seen: await controller.see());
    expect(store.library.canvasPaths.values, ['c']);
  });

  test('a canvas opens without its lost GitHub copy', () async {
    final store = TestCanvasStore.holding([
      testCanvas(
        'a',
        'A',
        document: _text('A1'),
        githubBaseline: (destination: testGitHubDestination, path: 'A.canvas.json'),
        committed: _text('A1'),
      ),
    ])..lose(RecordKind.committed, 'a');
    final controller = await _open(store);
    expect((controller.document, controller.committed), (_text('A1'), null));
  });

  test('a start without a readable canvas opens an empty one beside them', () async {
    store
      ..damage('a')
      ..damage('b');
    final saved = store.saved;
    final reports = <String>[];
    final controller = await _open(store, report: reports.add);
    expect(controller.document, CanvasDocument.empty());
    expect(controller.openPath, 'Untitled.canvas.json');
    expect(reports, ['Could not open “A”. It is still in your files.']);
    expect(store.saved, saved);

    controller.update(_text('typed'));
    await controller.save();
    expect(store.library.canvasPaths.keys, {'A.canvas.json', 'Folder/B.canvas.json', 'Untitled.canvas.json'});
    expect(store.document(controller.openId), _text('typed'));
    for (final id in ['a', 'b']) {
      expect(store.saved['documents/$id'], saved['documents/$id']);
    }
  });

  // ---------- File actions ----------

  test('opening another canvas saves this one first, and stays if that fails', () async {
    final typed = _text('typed');
    controller.update(typed);
    final saved = store.saved;
    store.failSaves = true;
    await expectLater(controller.openCanvas('b'), throwsStateError);
    expect((controller.openId, controller.document), ('a', typed));
    expect(store.saved, saved);

    store.failSaves = false;
    await controller.openCanvas('b');
    expect((controller.openId, controller.document), ('b', _text('B1')));
    expect(store.document('a'), typed);
    expect(store.library.currentId, 'b');
  });

  test('a new canvas is announced at once, so the last editor cannot write into it', () async {
    final events = <String>[];
    controller.contentSaved.listen((_) => events.add('saved'));
    controller.addListener(() => events.add(controller.openId));
    await controller.create(const LibraryEntry(id: 'new', name: 'New', isFolder: false));
    expect(events, ['a', 'new', 'saved']);
  });

  test('a file action that cannot save changes nothing and can be repeated', () async {
    final typed = _text('typed');
    controller.update(typed);
    final saved = store.saved;
    store.failSaves = true;
    await expectLater(controller.rename('a', 'Renamed'), throwsStateError);
    expect(store.saved, saved);
    expect(controller.openPath, 'A.canvas.json');

    store.failSaves = false;
    await controller.rename('a', 'Renamed');
    expect(controller.openPath, 'Renamed.canvas.json');
    expect(store.library.file('a').name, 'Renamed');
    expect(store.document('a'), typed);
  });

  test('file actions keep the open canvas and its newest edit', () async {
    final typed = _text('typed');
    controller.update(typed);
    await controller.rename('a', 'Renamed');
    await controller.create(const LibraryEntry(id: 'new', name: 'New', isFolder: true));
    await controller.move('a', parentId: 'new');
    final paused = store.pauseNextSave();
    final deleting = controller.delete('folder', seen: await controller.see());
    await paused.started.future;
    final later = _text('typed later');
    controller.update(later);
    paused.release.complete();
    await deleting;
    expect(controller.openPath, 'New/Renamed.canvas.json');
    expect(controller.document, same(later));
    await controller.save();
    expect(store.document('a'), later);
    expect(store.library.files.map((file) => file.id), ['new', 'a']);
  });

  test('file actions in two windows build on each other', () async {
    final other = await _open(store);
    await other.openCanvas('b');
    await other.create(const LibraryEntry(id: 'c', name: 'C', isFolder: false));
    await controller.rename('b', 'Renamed');
    expect(store.library.files.map((file) => file.name), ['A', 'Folder', 'Renamed', 'C']);
    expect(controller.library.hasCanvas('c'), isTrue);
  });

  test('create, rename and move refuse names the library does not allow', () async {
    await controller.create(const LibraryEntry(id: 'lower', name: 'folder', isFolder: true));
    // Only folders reserve this name.
    await controller.create(const LibraryEntry(id: 'canvas', name: 'attachments', isFolder: false, parentId: 'folder'));
    await controller.create(const LibraryEntry(id: 'nested', name: 'A', isFolder: false, parentId: 'folder'));
    final saved = store.saved;

    for (final (change, message) in [
      (
        () => controller.create(const LibraryEntry(id: 'new', name: 'Folder', isFolder: true)),
        'This name is already in use',
      ),
      (
        () => controller.create(const LibraryEntry(id: 'new', name: '.git', isFolder: true)),
        'Reserved folder name: .git',
      ),
      (() => controller.rename('lower', 'Folder'), 'This name is already in use'),
      (() => controller.rename('lower', 'attachments'), 'Reserved folder name: attachments'),
      (() => controller.move('nested', parentId: null), 'This name is already in use'),
    ]) {
      await expectLater(change(), throwsFormatExceptionWith(message));
    }
    expect(store.saved, saved);
  });

  test('deleting the folder of the open canvas opens one that is left', () async {
    await controller.openCanvas('b');
    await controller.delete('folder', seen: await controller.see());
    expect((controller.openId, controller.document), ('a', _text('A1')));
    expect(store.saved.keys, ['list', 'documents/a']);
  });

  test('deleting the last canvas opens an empty one under a free name', () async {
    await controller.create(const LibraryEntry(id: 'untitled', name: 'untitled', isFolder: true));
    await controller.delete('folder', seen: await controller.see());
    final paused = store.pauseNextSave();
    final deleting = controller.delete('a', seen: await controller.see());
    await paused.started.future;
    controller.update(_text('too late'));
    paused.release.complete();
    await deleting;
    await controller.save();
    expect(store.library.files.map((file) => (file.name, file.isFolder)), [('untitled', true), ('Untitled', false)]);
    expect(controller.openId, store.library.currentId);
    expect((controller.document, store.document()), (CanvasDocument.empty(), CanvasDocument.empty()));
  });

  // ---------- GitHub ----------

  test('a GitHub baseline keeps the document that was committed', () async {
    const baseline = (destination: testGitHubDestination, path: 'A.canvas.json');
    await controller.setGitHubDestination(testGitHubDestination);
    final committed = controller.document;
    final typed = _text('typed meanwhile');
    controller.update(typed);
    await controller.saveGitHubBaseline('a', baseline, committed);
    expect((controller.committed, controller.document), (committed, typed));
    expect((store.committed('a'), store.document('a')), (committed, typed));

    final reopened = await _open(store);
    expect(reopened.committed, committed);
    expect(reopened.library.file('a').githubBaseline!.path, baseline.path);

    await controller.delete('b', seen: await controller.see());
    final saved = store.saved;
    await controller.saveGitHubBaseline('b', baseline, committed);
    expect(store.saved, saved);
  });

  test('another GitHub destination leaves every canvas alone', () async {
    final saved = store.saved;
    for (final branch in ['main', 'next']) {
      await controller.setGitHubDestination(
        GitHubDestination(accountId: 1, repositoryId: 2, owner: 'owner', repository: 'repo', branch: branch),
      );
    }
    await controller.rename('b', 'New');
    expect(store.library.githubDestination!.branch, 'next');
    expect({...store.saved}..remove('list'), {...saved}..remove('list'));
  });
}

// ---------- Fixtures ----------

/// A window on [store].
Future<LibraryController> _open(
  TestCanvasStore store, {
  bool dispose = true,
  void Function(String)? report,
}) async {
  final controller = LibraryController(
    store: store,
    attachments: Attachments(TestAttachmentStore()),
    files: TestProjectFiles(),
    report: report,
  );
  if (dispose) addTearDown(controller.dispose);
  await controller.load();
  return controller;
}

CanvasDocument _text(String text) => CanvasDocument(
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
