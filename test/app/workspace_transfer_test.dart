// Verifies additive local imports and portable exports at the workspace boundary.

import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';
import '../support/pump_until.dart';

void main() {
  testWidgets('exports the current canvas as its full transfer tree', (tester) async {
    final store = _store(_imageDocument('Current'));
    final files = _FakeProjectFiles();
    await pumpElseplaneApp(
      tester,
      libraryStore: store,
      attachmentStore: TestAttachmentStore({_path0: onePixelPngBytes}),
      projectFiles: files,
    );
    await _openCanvasSettings(tester);

    canvasController(tester)
      ..scrollBy(const Offset(60, 20))
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero);
    expect(store.persisted, isNull);
    await tester.tap(find.byKey(const ValueKey('canvas-export-button')));
    await pumpUntil(tester, () => files.saved != null);
    final transfer = await decodeTransfer(ZipTransferSource(files.saved!));

    expect(files.savedName, 'canvas.elseplane.zip');
    expect(files.savedMime, 'application/zip');
    expect(transfer.canvases.keys, ['Current.canvas.json']);
    expect(transfer.canvases.values.single.viewport, (offset: const Offset(60, 20), scale: 1.5));
    expect(transfer.attachmentPaths, {_path0});
    expect(
      find.descendant(of: find.byType(SettingsDialog), matching: find.text('Canvas exported')),
      findsOneWidget,
    );
  });

  testWidgets('exports the whole library including completed edits and empty folders', (tester) async {
    final current = _document('Before');
    const otherView = (offset: Offset(12, -48), scale: 2.0);
    final store = _store(
      current,
      extras: [
        testFolder('folder', 'Projects'),
        testCanvas(
          'other',
          'Other',
          parentId: 'folder',
          document: _document('Other').copyWith(viewport: otherView),
        ),
        testFolder('empty', 'Empty', parentId: 'folder'),
      ],
    );
    final files = _FakeProjectFiles();
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: TestAttachmentStore(), projectFiles: files);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' changed');
    await tester.pump();
    await pumpPastSave(tester);
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('library-export-button')));
    await pumpUntil(tester, () => files.saved != null);
    final transfer = await decodeTransfer(ZipTransferSource(files.saved!));

    expect(files.savedName, 'library.elseplane.zip');
    expect(files.savedMime, 'application/zip');
    expect(transfer.canvases.keys, containsAll(['Current.canvas.json', 'Projects/Other.canvas.json']));
    expect(transfer.canvases['Projects/Other.canvas.json']!.viewport, otherView);
    expect(transfer.directories, {'Projects/Empty'});
    expect(
      transfer.canvases['Current.canvas.json']!.elements.whereType<TextElementData>().single.markdown,
      'Before changed',
    );
  });

  testWidgets('failed export reports inline and releases the workspace transfer lock', (tester) async {
    final store = _store(_document('Current'));
    final files = _FakeProjectFiles()..failSave = true;
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: TestAttachmentStore(), projectFiles: files);
    await _openCanvasSettings(tester);
    final export = find.byKey(const ValueKey('canvas-export-button'));
    final failure = find.descendant(of: find.byType(SettingsDialog), matching: find.text('Could not export canvas'));
    final success = find.descendant(of: find.byType(SettingsDialog), matching: find.text('Canvas exported'));

    await tester.tap(export);
    await pumpUntil(tester, () => failure.evaluate().isNotEmpty);
    expect(success, findsNothing);

    files.failSave = false;
    await tester.tap(export);
    await pumpUntil(tester, () => success.evaluate().isNotEmpty);
    expect(failure, findsNothing);
    expect(files.savedName, 'canvas.elseplane.zip');
  });

  testWidgets('imports without collisions add content and preserve current selection and local extras', (tester) async {
    final store = _store(
      _document('Current'),
      extras: [testCanvas('extra', 'Extra', document: _document('Extra'))],
    );
    final files = _FakeProjectFiles()..opened = _transferZip({'Projects/New.canvas.json': _document('New')});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: TestAttachmentStore(), projectFiles: files);
    final currentId = store.library.currentId;
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForReport(tester);

    expect(store.library.currentId, currentId);
    expect(store.library.files.map((file) => file.name), containsAll(['Current', 'Extra', 'Projects', 'New']));
    expect(
      store.library.canvasPath(store.library.files.singleWhere((file) => file.name == 'New').id),
      'Projects/New.canvas.json',
    );
    expect(find.text('Imported 1 canvas.'), findsOneWidget);
    await _closeReport(tester);
  });

  testWidgets('reports skipped document paths with fixed reasons', (tester) async {
    final store = _store(_document('Current'));
    final attachments = TestAttachmentStore();
    final files = _FakeProjectFiles()
      ..opened = _rawTransferZip({'Projects/Broken.canvas.json': Uint8List.fromList(utf8.encode('{'))});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForReport(tester);

    expect(find.textContaining('Projects/Broken.canvas.json: Invalid JSON'), findsOneWidget);
    expect(find.textContaining('FormatException'), findsNothing);
    expect(attachments.writes, isEmpty);
    expect(store.library.files.map((file) => file.name), ['Current']);
    await _closeReport(tester);
  });

  testWidgets('an older file keeps the local canvas while a good one beside it is imported', (tester) async {
    final store = _store(_document('Current'));
    final attachments = TestAttachmentStore({_path0: onePixelPngBytes});
    final files = _FakeProjectFiles()
      ..opened = _rawTransferZip({
        'Current.canvas.json': utf8.encode(
          jsonEncode(_imageDocument('Old').toJson()..['version'] = CanvasDocument.version - 1),
        ),
        'New.canvas.json': utf8.encode(jsonEncode(_document('New').toJson())),
        _path0: _newBytes,
      });
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForReport(tester);

    expect(find.textContaining('Current.canvas.json: Unsupported canvas schema'), findsOneWidget);
    expect(store.document(), _document('Current'));
    expect(store.document(store.library.canvasPaths['New.canvas.json']), _document('New'));
    expect(attachments.writes, isEmpty);
    await _closeReport(tester);
  });

  testWidgets('sanitizes preparation failures before showing the import result', (tester) async {
    final store = _store(_document('Current'));
    final attachments = TestAttachmentStore();
    final files = _FakeProjectFiles()..opened = Uint8List.fromList([1, 2, 3]);
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForReport(tester);

    expect(find.text('Invalid ZIP archive'), findsOneWidget);
    expect(find.textContaining('FormatException'), findsNothing);
    expect(attachments.writes, isEmpty);
    expect(store.library.files.map((file) => file.name), ['Current']);
    await _closeReport(tester);
  });

  testWidgets('canceling a batch overwrite performs no image or metadata writes', (tester) async {
    final store = _store(
      _imageDocument('Current'),
      extras: [testCanvas('other', 'Other', document: _document('Other'))],
    );
    final attachments = TestAttachmentStore({_path0: onePixelPngBytes});
    final files = _FakeProjectFiles()
      ..opened = _transferZip(
        {'Current.canvas.json': _imageDocument('Replacement'), 'Other.canvas.json': _document('Other replacement')},
        attachments: {_path0: _newBytes},
      );
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForOverwrite(tester);
    expect(find.text('Current.canvas.json'), findsOneWidget);
    expect(find.text('Other.canvas.json'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(_dialog, findsNothing);
    expect(find.byType(SettingsDialog), findsOneWidget);
    expect(attachments.writes, isEmpty);
    expect(attachments.files[_path0], orderedEquals(onePixelPngBytes));
    expect(store.persisted, isNull);
    expect(store.document().elements.whereType<TextElementData>().single.markdown, contains('Current'));
  });

  testWidgets('durably overwriting the active canvas retains its ID and restores the imported view', (tester) async {
    final store = _store(_imageDocument('Current'));
    final attachments = TestAttachmentStore({_path0: onePixelPngBytes});
    const importedView = (offset: Offset(-24, 36), scale: 1.5);
    final files = _FakeProjectFiles()
      ..opened = _transferZip(
        {'Current.canvas.json': _imageDocument('Replacement').copyWith(viewport: importedView)},
        attachments: {_path0: _newBytes},
      );
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    final oldSession = canvasSession(tester);
    final currentId = store.library.currentId;
    canvasController(tester)
      ..scrollBy(const Offset(90, 60))
      ..updateScalebyDelta(0.25);
    await tester.pump();
    await _importAndOverwrite(tester);

    expect(store.library.currentId, currentId);
    expect(
      store.document().elements.whereType<TextElementData>().single.markdown,
      contains('Replacement'),
    );
    expect(identical(canvasSession(tester), oldSession), isFalse);
    expect(oldSession.isLive, isFalse);
    expect(canvasController(tester).offset, importedView.offset);
    expect(canvasController(tester).scale, importedView.scale);
    expect(attachments.files[_path0], orderedEquals(onePixelPngBytes));
    expect(find.text('Imported 1 canvas.'), findsOneWidget);
    await _closeReport(tester);
  });

  testWidgets('overwriting another canvas keeps the picture and history of the active one', (tester) async {
    final current = _imageDocument('Current');
    final store = _store(
      current,
      extras: [testCanvas('other', 'Other', document: _imageDocument('Other'))],
    );
    final attachments = TestAttachmentStore({_path0: onePixelPngBytes});
    final files = _FakeProjectFiles()
      ..opened = _transferZip(
        {'Other.canvas.json': _imageDocument('Other imported')},
        attachments: {_path0: _newBytes},
      );
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    final session = canvasSession(tester);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' changed');
    await tester.pump();
    await _importAndOverwrite(tester);

    expect(identical(canvasSession(tester), session), isTrue);
    expect(attachments.files[_path0], orderedEquals(onePixelPngBytes));
    final imported = canvasAttachmentPaths(store.document('other').elements).single;
    expect(imported, isNot(_path0));
    expect(attachments.files[imported], orderedEquals(_newBytes));
    session.undo();
    expect(
      session.document.elements.whereType<TextElementData>().single.markdown,
      current.elements.whereType<TextElementData>().single.markdown,
    );
    await _closeReport(tester);
  });

  testWidgets('metadata failure keeps the stored picture and retains the current editor', (tester) async {
    final store = _store(_document('Current'));
    final attachments = TestAttachmentStore({_path0: onePixelPngBytes});
    final files = _FakeProjectFiles()
      ..opened = _transferZip({'Current.canvas.json': _imageDocument('Replacement')}, attachments: {_path0: _newBytes});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    final session = canvasSession(tester);
    store.failSaves = true;
    await _importAndOverwrite(tester);

    expect(find.textContaining('Imported canvases were not saved.'), findsOneWidget);
    expect(find.textContaining('Library save failed'), findsOneWidget);
    expect(attachments.files[_path0], orderedEquals(onePixelPngBytes));
    expect(store.document().elements.whereType<TextElementData>().single.markdown, contains('Current'));
    expect(identical(canvasSession(tester), session), isTrue);
    await _closeReport(tester);
  });

  testWidgets('failed image write reports its attempted key and preserves the current canvas', (tester) async {
    final store = _store(_document('Current'));
    final attachments = TestAttachmentStore({_path0: onePixelPngBytes})..failWrite = (_) => true;
    final files = _FakeProjectFiles()
      ..opened = _transferZip({'Current.canvas.json': _imageDocument('Replacement')}, attachments: {_path0: _newBytes});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    final session = canvasSession(tester);
    await _importAndOverwrite(tester);

    expect(find.textContaining('Imported canvases were not saved.'), findsOneWidget);
    expect(find.textContaining('Image write failed: $_path0'), findsOneWidget);
    expect(attachments.files[_path0], orderedEquals(onePixelPngBytes));
    expect(store.document().elements.whereType<TextElementData>().single.markdown, 'Current');
    expect(identical(canvasSession(tester), session), isTrue);
    expect(store.persisted, isNull);
    await _closeReport(tester);
  });

  for (final secondFails in [false, true]) {
    final outcome = secondFails ? 'load after a failed import' : 'do not stop the import';
    testWidgets('missing pictures of the open canvas that arrive slowly $outcome', (tester) async {
      final document = CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          for (final (index, path) in [_path0, _path1].indexed)
            MediaElementData(id: path, position: Offset(20, 20 + index * 200), width: 120, url: path),
        ],
      );
      final store = _store(document);
      final attachments = TestAttachmentStore()..failWrite = (path) => secondFails && path == _path1;
      final first = (await tester.runAsync(() async => attachments.pauseNextWrite()))!;
      final files = _FakeProjectFiles()
        ..opened = _transferZip(
          {'Current.canvas.json': document},
          attachments: {_path0: onePixelPngBytes, _path1: onePixelPngBytes},
        );
      await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
      final session = canvasSession(tester);
      double? shape() => canvasSession(tester).document.elements.whereType<MediaElementData>().first.aspectRatio;
      await _openCanvasSettings(tester);
      await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
      await _waitForOverwrite(tester);
      await tester.tap(find.text('Import canvases'));
      await pumpUntilBusySafe(tester, () => first.started.isCompleted, 'a paused write');
      final second = (await tester.runAsync(() async => attachments.pauseNextWrite()))!;
      first.release.complete();
      await pumpUntilBusySafe(tester, () => second.started.isCompleted, 'a paused write');
      // Long enough to read, decode and measure the first picture.
      await tester.runAsync(() async {
        for (var round = 0; round < 20; round++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      second.release.complete();
      await _waitForReport(tester);

      expect(find.text('Imported 1 canvas.'), secondFails ? findsNothing : findsOneWidget);
      expect(find.textContaining('Image write failed: $_path1'), secondFails ? findsOneWidget : findsNothing);
      expect(identical(canvasSession(tester), session), secondFails);
      await _closeReport(tester);
      await pumpUntil(tester, () => shape() == 1);
      await pumpPastSave(tester);
    });
  }

  testWidgets('exporting a canvas keeps its folder', (tester) async {
    final store = _store(
      _imageDocument('Nested'),
      extras: [testFolder('folder', 'Work')],
      currentParentId: 'folder',
    );
    final files = _FakeProjectFiles();
    await pumpElseplaneApp(
      tester,
      libraryStore: store,
      attachmentStore: TestAttachmentStore({_path0: onePixelPngBytes}),
      projectFiles: files,
    );
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-export-button')));
    await pumpUntil(tester, () => files.saved != null);
    final transfer = await decodeTransfer(ZipTransferSource(files.saved!));

    expect(transfer.canvases.keys, ['Work/Map.canvas.json']);
    expect(transfer.attachmentPaths, {'Work/$_path0'});
  });

  testWidgets('moving the open canvas keeps its editor and loaded pictures', (tester) async {
    final store = _store(
      _imageDocument('Nested'),
      extras: [testFolder('folder', 'Work')],
      currentParentId: 'folder',
    );
    final attachments = TestAttachmentStore({_path0: onePixelPngBytes});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments);
    final session = canvasSession(tester);
    expect(attachments.reads, [_path0]);
    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    final picker = tester.widget<CanvasFilePicker>(find.byType(CanvasFilePicker));

    await picker.controller.move('current', parentId: null);
    await tester.pumpAndSettle();

    expect(store.library.file('current').parentId, isNull);
    expect(attachments.reads, [_path0]);
    expect(identical(canvasSession(tester), session), isTrue);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('a picture pasted while its canvas moves is shown, saved and exported', (tester) async {
    final store = _store(
      _document('Text'),
      extras: [testFolder('folder', 'Work')],
    );
    final attachments = TestAttachmentStore();
    final write = (await tester.runAsync(() async => attachments.pauseNextWrite()))!;
    final files = _FakeProjectFiles();
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    final field = textBlock(tester).field;
    late Future<void> paste;
    await tester.runAsync(() async {
      paste = field.insertPastedImage(onePixelPngBytes, 'png');
      await write.started.future;
    });
    final library = canvasProvided<LibraryController>(tester);
    await library.move('current', parentId: 'folder');
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      write.release.complete();
      await paste;
    });
    await tester.pumpAndSettle();

    final pasted = canvasAttachmentPaths(canvasSession(tester).document.elements).single;
    expect(field.images.resolve(Uri.parse(pasted)).provider, isA<MemoryImage>());
    final session = canvasSession(tester)
      ..finishOperation()
      ..undo();
    await tester.pumpAndSettle();
    expect(canvasAttachmentPaths(session.document.elements), isEmpty);
    session.redo();
    await tester.pumpAndSettle();
    expect(field.images.resolve(Uri.parse(pasted)).provider, isA<MemoryImage>());
    await library.save();
    expect(canvasAttachmentPaths(store.document().elements), {pasted});
    await library.exportCanvas();
    final exported = await decodeTransfer(ZipTransferSource(files.saved!));
    expect(await exported.readAttachment('Work/$pasted'), onePixelPngBytes);
  });

  testWidgets('undo brings back a picture that was deleted before its canvas moved', (tester) async {
    final document = _document('Text').withElements(
      (elements) => elements.add(
        MediaElementData(id: 'media', position: const Offset(100, 200), width: 200, url: _path0),
      ),
    );
    final store = _store(
      document,
      extras: [testFolder('folder', 'Work')],
    );
    await pumpElseplaneApp(
      tester,
      libraryStore: store,
      attachmentStore: TestAttachmentStore({_path0: onePixelPngBytes}),
    );
    final session = canvasSession(tester)
      ..delete(['media'])
      ..finishOperation();
    await pumpPastSave(tester);
    await canvasProvided<LibraryController>(tester).move('current', parentId: 'folder');
    await tester.pumpAndSettle();

    session.undo();
    await tester.pumpAndSettle();
    expect(mediaBlock(tester).image, isA<MemoryImage>());
    expect(mediaBlock(tester).imageFailed, isFalse);
    await pumpPastSave(tester);
  });

  testWidgets('the workspace blocks editor actions while import writes are pending', (tester) async {
    final store = _store(_document('Current'));
    final attachments = TestAttachmentStore();
    final write = attachments.pauseNextWrite();
    final files = _FakeProjectFiles()
      ..opened = _transferZip({'New.canvas.json': _imageDocument('New')}, attachments: {_path0: _newBytes});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    final session = canvasSession(tester)..setSelection({'text'});
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await pumpUntilBusySafe(tester, () => write.started.isCompleted, 'a paused write');
    tester.widget<Select<CanvasBackgroundKind>>(find.byKey(const ValueKey('canvas-background-select'))).onChanged!(
      CanvasBackgroundKind.dotGrid,
    );
    expect(session.document.background, CanvasBackgroundKind.plain);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Saving canvases…'), findsOneWidget);
    expect(session.selectedIds, {'text'});
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(session.document.elements.whereType<TextElementData>().single.markdown, 'Current');

    write.release.complete();
    await _waitForReport(tester);
    expect(store.library.files.any((file) => file.name == 'New'), isTrue);
    await _closeReport(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(session.document.elements, isEmpty, reason: 'Editing resumes once the import is saved.');
  });

  testWidgets('a failed save of the open canvas stops the import, and the next one works', (tester) async {
    final store = _store(_document('Original'));
    final attachments = TestAttachmentStore();
    final files = _FakeProjectFiles()..opened = _transferZip({'New.canvas.json': _document('New')});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: attachments, projectFiles: files);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' dirty');
    await tester.pump();
    store.failSaves = true;
    await _openCanvasSettings(tester);

    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForReport(tester);

    expect(attachments.writes, isEmpty);
    expect(store.library.files.where((file) => file.name == 'New'), isEmpty);
    expect(find.text('Could not save the open canvas'), findsOneWidget);
    await _closeReport(tester);
    expect(find.byType(SettingsDialog), findsOneWidget);
    final text = tester.widget<TextElementView>(find.byType(TextElementView)).resources;
    expect(text.data.markdown, 'Original dirty');
    store.failSaves = false;
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForReport(tester);
    expect(find.text('Imported 1 canvas.'), findsOneWidget);
    await _closeReport(tester);
    expect(find.byType(SettingsDialog), findsNothing);
    text.field.insertPastedText(' retry');
    String saved() => store.document('current').elements.whereType<TextElementData>().single.markdown;
    await pumpPastSave(tester);
    await pumpUntil(tester, () => saved() == 'Original dirty retry');
  });

  testWidgets('asks again if a canvas changed in another window since the question', (tester) async {
    final store = _store(
      _document('Current'),
      extras: [testCanvas('other', 'Other', document: _document('Other'))],
    );
    final files = _FakeProjectFiles()
      ..opened = _transferZip({'Other.canvas.json': _document('Imported'), 'New.canvas.json': _document('New')});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: TestAttachmentStore(), projectFiles: files);
    final window = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    addTearDown(window.dispose);
    await _openCanvasSettings(tester);
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForOverwrite(tester);
    expect(find.text('Will replace 1 local canvas:'), findsOneWidget);

    await tester.runAsync(() async {
      await window.openCanvas('other');
      window.update(_document('Newer'));
      await window.save();
      await window.create(testCanvas('new', 'New').entry, open: false);
    });
    await tester.tap(find.text('Import canvases'));
    await pumpUntil(tester, () => find.textContaining('changed in the meantime').evaluate().isNotEmpty);

    expect(find.text('Will replace 2 local canvases:'), findsOneWidget);
    expect(store.document('other'), _document('Newer'));
    await tester.tap(find.text('Import canvases'));
    await _waitForReport(tester);
    expect(find.text('Imported 2 canvases.'), findsOneWidget);
    expect(store.document('other'), _document('Imported'));
    expect(store.document('new'), _document('New'));
    await _closeReport(tester);
  });

  testWidgets('a file import that is closed while it prepares saves nothing', (tester) async {
    final store = _store(_document('Current'));
    final files = _FakeProjectFiles()..opened = _transferZip({'New.canvas.json': _document('New')});
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: TestAttachmentStore(), projectFiles: files);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' dirty');
    await _openCanvasSettings(tester);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' again');
    final save = store.pauseNextSave();
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await pumpUntilBusySafe(tester, () => save.started.isCompleted, 'the open canvas to be saved');
    expect(find.text('input.zip'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    // The dialog is still on screen, closing.
    save.release.complete();
    await tester.pump();
    expect(_dialog, findsOneWidget);
    await tester.pumpAndSettle();

    expect(_dialog, findsNothing);
    expect(store.library.canvasPaths.keys, ['Current.canvas.json']);
  });

  testWidgets('lists the first ten skipped files and counts the rest', (tester) async {
    final store = _store(_document('Current'));
    final odd = [for (var index = 10; index < 22; index++) 'Plan: $index.canvas.json'];
    // An empty folder with the name of a canvas is skipped too.
    final archive = Archive()..add(ArchiveFile.directory('Good/'));
    for (final path in ['Good.canvas.json', ...odd]) {
      archive.add(ArchiveFile.bytes(path, utf8.encode(jsonEncode(_document('Good').toJson()))));
    }
    final files = _FakeProjectFiles()..opened = ZipEncoder().encodeBytes(archive);
    await pumpElseplaneApp(tester, libraryStore: store, attachmentStore: TestAttachmentStore(), projectFiles: files);
    await _openCanvasSettings(tester);
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await _waitForReport(tester);

    expect(
      find.text(
        [
          'Imported 1 canvas.',
          'Skipped:',
          for (final path in odd.take(10)) '$path: Elseplane cannot use this name',
          'and 3 more',
        ].join('\n'),
      ),
      findsOneWidget,
    );
    expect(store.library.canvasPaths.keys, ['Current.canvas.json', 'Good.canvas.json']);
    await _closeReport(tester);
  });

  testWidgets('a file that cannot be picked ends in a result', (tester) async {
    final files = _FakeProjectFiles()..openCompleter = Completer<({String name, Uint8List bytes})?>();
    await pumpElseplaneApp(tester, libraryStore: _store(_document('Current')), projectFiles: files);
    await _openCanvasSettings(tester);
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    files.openCompleter!.completeError(StateError('browser error'));
    await _waitForReport(tester);
    expect(find.text('Could not prepare the import. Try again.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_dialog, findsNothing);
    expect(_button(tester, 'canvas-import-button').onPressed, isNotNull);
  });

  testWidgets('canceled file selection is silent and overlapping Settings imports are blocked', (tester) async {
    final files = _FakeProjectFiles()..cancelOpen = true;
    await pumpElseplaneApp(
      tester,
      libraryStore: _store(_document('Original')),
      projectFiles: files,
    );
    await _openCanvasSettings(tester);
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await tester.pumpAndSettle();
    expect(files.openCalls, 1);
    expect(_dialog, findsNothing);

    files
      ..cancelOpen = false
      ..openCompleter = Completer<({String name, Uint8List bytes})?>();
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await tester.pump();
    expect(_button(tester, 'canvas-import-button').onPressed, isNull);
    files.openCompleter!.complete(null);
    await tester.pumpAndSettle();
  });
}

final Finder _dialog = find.byKey(const ValueKey('import-dialog'));

Future<void> _openCanvasSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('settings-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Canvas').last);
  await tester.pumpAndSettle();
}

Future<void> _importAndOverwrite(WidgetTester tester) async {
  await _openCanvasSettings(tester);
  await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
  await _waitForOverwrite(tester);
  await tester.tap(find.text('Import canvases'));
  await _waitForReport(tester);
}

Future<void> _waitForOverwrite(WidgetTester tester) =>
    pumpUntil(tester, () => find.text('Import canvases').evaluate().isNotEmpty);

Future<void> _waitForReport(WidgetTester tester) => pumpUntil(tester, () => find.text('Done').evaluate().isNotEmpty);

Future<void> _closeReport(WidgetTester tester) async {
  await tester.tap(find.text('Done'));
  await tester.pumpAndSettle();
}

ButtonStyleButton _button(WidgetTester tester, String key) => tester.widget(find.byKey(ValueKey(key)));

TestCanvasStore _store(CanvasDocument current, {List<TestFile> extras = const [], String? currentParentId}) =>
    TestCanvasStore.holding([
      ...extras,
      testCanvas(
        'current',
        currentParentId == null ? 'Current' : 'Map',
        parentId: currentParentId,
        document: current,
      ),
    ], currentId: 'current');

CanvasDocument _document(String markdown) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    TextElementData(
      id: 'text',
      position: const Offset(10, 20),
      size: const Size(280, 120),
      markdown: markdown,
      style: const TextNodeStyle(fontFamily: 'ABeeZee', color: ExactColor(0xff201C1A)),
    ),
  ],
);

CanvasDocument _imageDocument(String markdown) => _document('$markdown\n\n![image]($_path0)');

Uint8List _transferZip(
  Map<String, CanvasDocument> canvases, {
  Map<String, Uint8List> attachments = const {},
  Set<String> directories = const {},
}) => encodeTransferZip(
  TransferTree(
    files: {
      for (final entry in canvases.entries)
        entry.key: Uint8List.fromList(utf8.encode(jsonEncode(entry.value.toJson()))),
      ...attachments,
    },
    directories: directories,
  ),
);

Uint8List _rawTransferZip(Map<String, Uint8List> files) => encodeTransferZip(TransferTree(files: files));

const _path0 = 'attachments/00000000-0000-4000-8000-000000000000.png';
const _path1 = 'attachments/00000000-0000-4000-8000-000000000001.png';
final _newBytes = Uint8List.fromList(
  base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'),
);

class _FakeProjectFiles implements CanvasProjectFiles {
  Uint8List? opened;
  Uint8List? saved;
  String? savedName;
  String? savedMime;
  Completer<({String name, Uint8List bytes})?>? openCompleter;
  bool cancelOpen = false;
  bool failSave = false;
  int openCalls = 0;

  @override
  Future<({String name, Uint8List bytes})?> open() async {
    openCalls++;
    final completer = openCompleter;
    if (completer != null) return await completer.future;
    if (cancelOpen) return null;
    return opened == null ? null : (name: 'input.zip', bytes: opened!);
  }

  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    if (failSave) throw StateError('save failed');
    saved = bytes;
    savedName = suggestedName;
    savedMime = mimeType;
    return true;
  }
}
