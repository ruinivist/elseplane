// Checks what happens to the open canvas and its unsaved work when several windows share a library.
// Each window is a controller on one store. Nothing announces a change, so every test also covers a lost message.

import 'dart:typed_data';
import 'dart:ui';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_import.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

// ---------- Tests ----------

void main() {
  late TestCanvasStore store;
  late _Window first;
  late _Window second;

  Future<void> openWindows() async {
    store = TestCanvasStore.holding([
      testFolder('folder', 'Folder'),
      testCanvas('plan', 'Plan', parentId: 'folder', document: _text('stored')),
      testCanvas('other', 'Other', document: _text('other')),
    ]);
    first = await _Window.open(store);
    second = await _Window.open(store);
  }

  setUp(openWindows);

  /// What the other window can do to the canvas of the first one, after the first one lost it once already.
  final losses = <String, Future<void> Function()>{
    'opened': () async {},
    'deleted': () => second.delete('plan'),
    'replaced': () async {
      await second.openCanvas('other');
      await second.import({'Folder/Plan.canvas.json': _text('imported')});
    },
  };

  // ---------- Without unsaved work ----------

  test('a window without its canvas keeps what it shows, ignores edits and writes nothing', () async {
    final shown = first.document;
    first.field.content = shown.copyWith(viewport: (offset: const Offset(5, 5), scale: 2));
    await first.look();
    expect(first.state, OpenCanvasState.taken);
    final moved = first.document;
    expect(moved.viewport.scale, 2);
    final saved = store.saved;

    first.update(_text('too late'));
    await first.save();
    expect(first.document, same(moved));
    expect(first.openId, 'plan');
    expect(store.saved, saved);
    expect(first.reports, isEmpty);
  });

  test('looking again without a change notifies nobody and reads no canvas', () async {
    await second.look();
    store.reads.clear();
    second.notified = 0;
    await second.look();
    expect(second.notified, 0);
    expect(store.reads, {'list', 'claims/plan'});
  });

  test('the canvas comes back once the other window moves on', () async {
    final shown = first.document;
    await first.look();
    await second.openCanvas('other');
    await first.look();
    expect(first.state, OpenCanvasState.open);
    expect(first.document, same(shown));
    expect(store.library.currentId, 'other', reason: 'a new window opens what was chosen last');

    first.update(_text('typed here'));
    await first.save();
    expect(store.document('plan'), _text('typed here'));

    await second.openCanvas('plan');
    await first.look();
    second.update(_text('typed there'));
    await second.openCanvas('other');
    await first.look();
    expect((first.state, first.document), (OpenCanvasState.open, _text('typed there')));
    expect(first.reports, isEmpty);
  });

  test('only one of two waiting windows gets the canvas back', () async {
    final third = await _Window.open(store);
    await first.look();
    await second.look();
    await third.openCanvas('other');
    await Future.wait([first.look(), second.look()]);
    expect({first.state, second.state}, {OpenCanvasState.open, OpenCanvasState.taken});
  });

  test('taking the canvas back keeps the document object only if nothing changed', () async {
    final shown = first.document;
    await first.look();
    await first.openCanvas('plan');
    expect(first.state, OpenCanvasState.open);
    expect(first.document, same(shown));
    await second.look();
    expect(second.state, OpenCanvasState.taken);

    first.update(_text('typed here'));
    await first.save();
    await second.openCanvas('plan');
    expect(second.document, _text('typed here'));
  });

  test('a canvas that cannot be taken back stays covered', () async {
    await first.look();
    store.failSaves = true;
    await expectLater(first.openCanvas('plan'), throwsStateError);
    expect(first.state, OpenCanvasState.taken);

    store.failSaves = false;
    await second.delete('plan');
    await expectLater(first.openCanvas('plan'), throwsFormatExceptionWith('This no longer exists.'));
    expect(first.state, OpenCanvasState.deleted);
  });

  test('a message that arrives after the canvas was won back changes nothing', () async {
    await first.look();
    await first.openCanvas('plan');
    final typed = _text('typed');
    first.update(typed);
    store.announce();
    await pumpEventQueue();
    await first.save();
    expect(first.state, OpenCanvasState.open);
    expect(first.document, same(typed));
    expect(store.document('plan'), typed);
  });

  test('a deleted canvas stays covered until another one is chosen', () async {
    await second.delete('plan');
    await first.look();
    expect((first.state, first.openPath), (OpenCanvasState.deleted, 'Folder/Plan.canvas.json'));
    await first.delete('folder');
    expect(first.state, OpenCanvasState.deleted);
    await first.openCanvas('other');
    expect((first.state, first.document), (OpenCanvasState.open, _text('other')));
  });

  test('a replaced canvas is loaded again, and named only if its content changed', () async {
    await first.take();
    await second.import({'Folder/Plan.canvas.json': _text('stored')});
    final shown = first.document;
    await first.look();
    expect(first.document, same(shown));
    expect(first.reports, isEmpty);

    await second.openCanvas('other');
    await second.import({'Folder/Plan.canvas.json': _text('imported')});
    await first.look();
    expect((first.state, first.document), (OpenCanvasState.open, _text('imported')));
    expect(first.reports, ['This canvas was replaced in another window.']);
  });

  // ---------- Unsaved work ----------

  for (final (reason, noticed, notice) in <(String, String, Future<void> Function())>[
    ('opened', 'looking', () => first.look()),
    ('opened', 'a refused save', () => first.save()),
    ('deleted', 'looking', () => first.look()),
    ('replaced', 'looking', () => first.look()),
  ]) {
    test('unsaved work of a canvas that was $reason becomes a copy when $noticed shows it', () async {
      final typed = _text('typed');
      first.update(typed);
      await losses[reason]!();
      final original = store.saved['documents/plan'];
      await notice();

      expect((first.state, first.openPath), (OpenCanvasState.open, 'Folder/Plan copy.canvas.json'));
      expect(first.document, allOf(typed, isNot(same(typed))));
      expect(store.document(first.openId), typed);
      expect(store.saved['documents/plan'], original);
      expect(first.reports, [
        'This canvas was $reason in another window. Your unsaved changes are in “Plan copy”.',
      ]);

      first.update(_text('more'));
      await first.save();
      expect(store.document(first.openId), _text('more'));
    });
  }

  test('a copy gets a free name, and goes outside all folders if its own is gone', () async {
    await second.create(testCanvas('taken', 'Plan copy').entry, open: false);
    first.update(_text('typed'));
    await second.delete('folder');
    await first.look();
    expect(first.openPath, 'Plan copy 2.canvas.json');
    expect(first.reports.single, contains('“Plan copy 2”'));
    expect(store.library.canvasPaths.keys, contains('Plan copy 2.canvas.json'));
  });

  test('a copy follows the name and folder that the canvas has now', () async {
    first.update(_text('typed'));
    await second.rename('plan', 'Idea');
    await second.rename('folder', 'Work');
    await first.look();
    expect(first.openPath, 'Work/Idea copy.canvas.json');
  });

  test('what an open field still held back is kept too', () async {
    first.field.content = _text('typed link');
    await first.look();
    expect(first.openPath, 'Folder/Plan copy.canvas.json');
    expect(store.document(first.openId), _text('typed link'));
  });

  for (final (name, take) in <(String, Future<CanvasDocument> Function())>[
    (
      'saving',
      () async {
        await first.save();
        return store.document('plan');
      },
    ),
    (
      'exporting the canvas',
      () async {
        await first.exportCanvas();
        return await first.exported('Folder/Plan.canvas.json');
      },
    ),
    (
      'exporting the library',
      () async {
        await first.exportLibrary();
        return await first.exported('Folder/Plan.canvas.json');
      },
    ),
    ('committing', () async => first.captureDocument()),
    (
      'importing',
      () async {
        await first.import({'New.canvas.json': _text('new')});
        return store.document('plan');
      },
    ),
  ]) {
    test('$name includes what an open field still held back', () async {
      await first.take();
      first.field.content = _text('typed link');
      expect(await take(), _text('typed link'));
    });
  }

  test('an autosave leaves an open field alone', () async {
    await first.take();
    first
      ..update(_text('edit'))
      ..field.content = _text('typed link');
    await first.autosave();
    expect(store.document('plan'), _text('edit'));
    expect(first.field.content, isNotNull);
  });

  test('exports hold unsaved work while saving fails', () async {
    await first.take();
    store.failSaves = true;
    first.update(_text('unsaved'));
    await expectLater(first.save(), throwsStateError);
    for (final export in [first.exportCanvas, first.exportLibrary]) {
      await export();
      expect(await first.exported('Folder/Plan.canvas.json'), _text('unsaved'));
    }
    expect(await first.exported('Other.canvas.json'), _text('other'));
    store.failSaves = false;
  });

  test('a library export holds a copy that is not stored yet', () async {
    first.update(_text('unsaved'));
    store.failSaves = true;
    await first.look();
    await first.exportLibrary();
    expect(await first.exported('Folder/Plan copy.canvas.json'), _text('unsaved'));
    expect(await first.exported('Folder/Plan.canvas.json'), _text('stored'));
    store.failSaves = false;
  });

  test('an edit made while the canvas is being reopened is kept', () async {
    await second.openCanvas('other');
    final reopening = store.pauseNextSave();
    final looking = first.look();
    await reopening.started.future;
    first.update(_text('typed'));
    reopening.release.complete();
    await looking;
    expect(store.document(first.openId), _text('typed'));
    expect(store.document('plan'), _text('stored'));
    // The copy lets go of the original.
    await second.openCanvas('plan');
    expect(second.state, OpenCanvasState.open);
  });

  testWidgets('a copy that cannot be stored stays open and is tried again', (tester) async {
    // Again, because the test clock does not run what was started outside of it.
    await openWindows();
    first.update(_text('typed'));
    store.failSaves = true;
    await first.look();
    expect(first.saveError, isNotNull);
    expect(first.openPath, 'Folder/Plan copy.canvas.json');
    expect(first.library.hasCanvas(first.openId), isTrue);
    first.update(_text('typed more'));
    await tester.pump(const Duration(milliseconds: 300));
    final id = first.openId;

    store.failSaves = false;
    await tester.pump(const Duration(seconds: 5));
    expect((first.openId, first.saveError), (id, null));
    expect(store.document(id), _text('typed more'));
    expect(store.library.canvases, hasLength(3));
    expect(first.reports, hasLength(1));
  });

  test('unsaved work is kept even if the original cannot be read any more', () async {
    await second.openCanvas('other');
    store.damage('plan');
    first.update(_text('unsaved'));
    await first.save();
    expect(store.document(first.openId), _text('unsaved'));
    expect(store.library.canvasPath(first.openId), 'Folder/Plan copy.canvas.json');
  });

  test('closing a window that lost its canvas still keeps the unsaved work', () async {
    first
      ..update(_text('typed'))
      ..dispose();
    await pumpEventQueue();
    expect(store.document(store.library.canvasPaths['Folder/Plan copy.canvas.json']), _text('typed'));
  });

  // ---------- During other operations ----------

  test('a canvas lost during its own save continues as a copy', () async {
    await first.take();
    await second.look();
    final paused = store.pauseNextSave();
    first.update(_text('one'));
    final saving = first.save();
    await paused.started.future;
    final taking = second.openCanvas('plan');
    await pumpEventQueue();
    first.update(_text('two'));
    paused.release.complete();
    await Future.wait([saving, taking]);
    expect(store.document('plan'), _text('one'));
    expect(second.document, _text('one'));
    expect(first.openPath, 'Folder/Plan copy.canvas.json');
    expect(store.document(first.openId), _text('two'));
  });

  test('opening another canvas first keeps the unsaved work of the lost one', () async {
    first.update(_text('typed'));
    await first.openCanvas('other');
    expect((first.openId, first.document), ('other', _text('other')));
    expect(store.document(store.library.canvasPaths['Folder/Plan copy.canvas.json']), _text('typed'));
  });

  test('a file action first keeps the unsaved work of the lost canvas', () async {
    first.update(_text('typed'));
    await first.rename('plan', 'Idea');
    expect(store.library.canvasPaths.keys, containsAll(['Folder/Idea.canvas.json', 'Folder/Plan copy.canvas.json']));
    expect(first.openPath, 'Folder/Plan copy.canvas.json');
  });

  test('an import finishes in a window that lost its canvas without taking it back', () async {
    await first.take();
    await second.look();
    final withPicture = _text('![new]($_picture)');
    final writing = first.files.pauseNextWrite();
    final importing = first.import(
      {'Folder/Plan.canvas.json': _text('imported'), 'New.canvas.json': withPicture},
      attachments: {_picture: Uint8List(1)},
    );
    await writing.started.future;
    await second.openCanvas('plan');
    writing.release.complete();
    await importing;
    expect(first.state, OpenCanvasState.taken);
    expect(store.document(store.library.canvasPaths['New.canvas.json']), withPicture);
    await second.look();
    expect((second.state, second.document), (OpenCanvasState.open, _text('imported')));
  });

  test('an import does not replace work that another window saved after the confirmation', () async {
    await first.openCanvas('other');
    final importing = importCanvases(
      first,
      testTransferImport(canvases: {'Folder/Plan.canvas.json': _text('imported')}),
      meanwhile: () async {
        await second.openCanvas('plan');
        second.update(_text('newer'));
        await second.save();
      },
    );

    await expectLater(importing, throwsA(isA<CanvasChanged>()));
    expect(store.document('plan'), _text('newer'));
    expect((second.state, second.document), (OpenCanvasState.open, _text('newer')));
  });

  test('a commit that finishes in a window without the canvas is known in the other one', () async {
    const baseline = (destination: testGitHubDestination, path: 'Folder/Plan.canvas.json');
    await first.look();
    await first.saveGitHubBaseline('plan', baseline, _text('committed'));
    expect(first.state, OpenCanvasState.taken);
    expect(second.committed, isNull);
    await second.look();
    expect(second.committed, _text('committed'));

    await first.saveGitHubBaseline('plan', (
      destination: testGitHubDestination,
      path: 'Plan.canvas.json',
    ), _text('moved'));
    await second.rename('other', 'Renamed');
    expect(second.committed, _text('moved'), reason: 'an own file action also brings the latest list');
  });

  test('two saves at once write the canvas once', () async {
    store.writes.clear();
    second.update(_text('typed'));
    await Future.wait([second.save(), second.save()]);
    expect(store.writes, hasLength(1));
  });

  // ---------- File actions ----------

  test('a file action on something deleted elsewhere is refused and updates the list', () async {
    await first.openCanvas('other');
    await second.openCanvas('plan');
    for (final (id, action) in <(String, Future<void> Function(String))>[
      ('renamed', (id) => first.rename(id, 'New')),
      ('moved', (id) => first.move(id, parentId: null)),
      ('deleted', first.delete),
      ('opened', first.openCanvas),
      ('parent', (id) => first.create(testCanvas('child', 'Child', parentId: id).entry)),
    ]) {
      await second.create(testFolder(id, id, parentId: 'folder').entry);
      await first.look();
      await second.delete(id);
      await expectLater(action(id), throwsFormatExceptionWith('This no longer exists.'));
      expect(first.library.find(id), isNull);
    }
  });

  test('a folder that gained something unseen is not deleted', () async {
    await first.openCanvas('other');
    await second.create(testCanvas('new', 'New', parentId: 'folder').entry);
    final saved = store.saved;
    await expectLater(
      first.delete('folder'),
      throwsFormatExceptionWith('This folder changed in another window. Check it and delete it again.'),
    );
    expect(store.saved, saved);
    expect(first.library.hasCanvas('new'), isTrue);
    await first.delete('folder');
    expect(store.library.files.map((file) => file.id), ['other']);
  });

  for (final (name, id, error) in [
    ('canvas', 'plan', 'This canvas changed in another window. Check it and delete it again.'),
    ('folder', 'folder', 'This folder changed in another window. Check it and delete it again.'),
  ]) {
    test('a $name with newer work from another window is not deleted', () async {
      await first.openCanvas('other');
      await second.openCanvas('plan');
      final seen = await first.see();
      second.update(_text('newer'));
      await second.save();
      await expectLater(first.delete(id, seen: seen), throwsFormatExceptionWith(error));
      expect(store.document('plan'), _text('newer'));
      await first.delete(id);
      expect(store.library.hasCanvas('plan'), isFalse);
    });
  }

  test('a view that another window moved does not keep a canvas from being deleted', () async {
    await first.openCanvas('other');
    await second.openCanvas('plan');
    final seen = await first.see();
    second.update(second.document.copyWith(viewport: (offset: const Offset(5, 5), scale: 2)));
    await second.save();
    await first.delete('plan', seen: seen);
    expect(store.library.hasCanvas('plan'), isFalse);
  });

  test('a canvas that this window changed since the question is deleted, unless it was away meanwhile', () async {
    await first.openCanvas('plan');
    var seen = await first.see();
    first.update(_text('a picture that arrived'));
    await first.delete('plan', seen: seen);
    expect(store.library.hasCanvas('plan'), isFalse);

    await openWindows();
    await first.openCanvas('plan');
    seen = await first.see();
    await second.openCanvas('plan');
    second.update(_text('newer'));
    await second.openCanvas('other');
    await first.look();
    expect(first.document, _text('newer'));
    await expectLater(first.delete('plan', seen: seen), throwsFormatException);
    expect(store.document('plan'), _text('newer'));
  });

  test('an import asks about a canvas that another window just added', () async {
    await second.create(testCanvas('new', 'New').entry);
    final seen = await seeBeforeImport(first);
    final plan = planImport(seen.library, (documents: {'New.canvas.json': _text('new')}, directories: const {}));
    expect(plan.replaced, {'New.canvas.json'});
  });
}

// ---------- Fixtures ----------

const _picture = 'attachments/00000000-0000-4000-8000-000000000001.png';

class _Window extends LibraryController {
  _Window._(TestCanvasStore store, this.files, this.exports, this.field, this.reports)
    : super(
        store: store,
        attachments: Attachments(files),
        files: exports,
        endField: field.end,
        report: reports.add,
      );

  static Future<_Window> open(TestCanvasStore store) async {
    final window = _Window._(store, TestAttachmentStore(), TestProjectFiles(), _Field(), []);
    window.field.update = window.update;
    window.addListener(() => window.notified++);
    addTearDown(() {
      if (!window._disposed) window.dispose();
    });
    await window.load();
    return window;
  }

  final TestAttachmentStore files;
  final TestProjectFiles exports;
  final _Field field;
  final List<String> reports;
  int notified = 0;
  bool _disposed = false;

  /// Takes the canvas back from the other window.
  Future<void> take() async {
    await look();
    await openCanvas('plan');
  }

  @override
  Future<void> delete(String id, {SeenLibrary? seen}) async => await super.delete(id, seen: seen ?? await see());

  /// A canvas of the last export.
  Future<CanvasDocument> exported(String path) async =>
      (await decodeTransfer(ZipTransferSource(exports.saved!.bytes))).canvases[path]!;

  Future<void> import(Map<String, CanvasDocument> canvases, {Map<String, Uint8List> attachments = const {}}) async {
    await importCanvases(this, testTransferImport(canvases: canvases, attachments: attachments));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// An open field that passes its content on only when it ends.
class _Field {
  late void Function(CanvasDocument document) update;
  CanvasDocument? content;

  void end() {
    final held = content;
    content = null;
    if (held != null) update(held);
  }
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
