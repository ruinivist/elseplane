@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;

import 'package:elseplane/app/app.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/attachments/attachment_store_native.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/library/canvas_store_native.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/sync/github/github_sync_settings.dart';
import 'package:elseplane/sync/sync.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';
import '../support/pump_until.dart';

void main() {
  test('native library reopens moved images and exports the portable tree', () async {
    final directory = Directory.systemTemp.createTempSync('elseplane-export-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/library.sqlite3';
    final store = SqliteCanvasStore.open(path);
    final images = FileAttachmentStore(Directory('${directory.path}/media'));
    final files = _ExportFiles();
    final controller = LibraryController(store: store, attachments: Attachments(images), files: files);
    const image = 'attachments/00000000-0000-4000-8000-000000000001.png';
    final bytes = Uint8List.fromList([1, 2, 3]);
    await controller.load();
    await controller.create(testFolder('folder', 'Projects').entry);
    await controller.create(testFolder('empty', 'Empty').entry);
    await images.write(image, bytes);
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [MediaElementData(id: 'img', position: Offset.zero, width: 120, url: image)],
    );
    await createCanvas(controller, 'map', 'Draft', document: document);
    await controller.rename('map', 'Map');
    await controller.move('map', parentId: 'folder');
    controller.dispose();
    await store.close();

    final reopened = SqliteCanvasStore.open(path);
    addTearDown(reopened.close);
    final restored = LibraryController(store: reopened, attachments: Attachments(images), files: files);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.library.currentId, 'map');
    expect(restored.document, document);
    expect(await images.readIfExists(image), bytes);
    expect(await restored.exportLibrary(), isTrue);
    final archive = ZipTransferSource(files.bytes);
    expect(
      (await archive.entries()).map((entry) => entry.path),
      containsAll([
        'Untitled.canvas.json',
        'Projects/Map.canvas.json',
        'Projects/$image',
        'Empty',
      ]),
    );
    expect(await archive.read('Projects/$image'), bytes);
  });

  testWidgets('immediate close commits edits and the latest viewport before SQLite closes', (tester) async {
    final directory = Directory.systemTemp.createTempSync('elseplane-close-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/library.sqlite3';
    final store = SqliteCanvasStore.open(path);
    await tester.pumpWidget(testElseplaneApp(store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('toolbar-text')));
    await tester.pump();
    await tester.tapAt(const Offset(40, 160), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'Linux draft');
    final page = tester.widget<CanvasPage>(find.byType(CanvasPage));
    final session = canvasSession(tester)..undo();
    expect(
      session.document.elements.whereType<TextElementData>().map((e) => e.markdown),
      isNot(contains('Linux draft')),
    );
    session.redo();
    const view = (offset: Offset(18, -9), scale: 1.25);
    page.onViewportChanged!(view);
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(session.isLive, isFalse);
    final reopened = SqliteCanvasStore.open(path);
    final document = (await reopened.open(null))!.canvas.document;
    await reopened.close();
    expect((document.elements.single as TextElementData).markdown, 'Linux draft');
    expect(document.viewport, view);
  });

  testWidgets('failed close keeps the live editor and retries its unsaved change', (tester) async {
    final store = TestCanvasStore();
    await tester.pumpWidget(testElseplaneApp(store));
    await tester.pumpAndSettle();
    store.failSaves = true;
    final session = canvasSession(tester)..setBackground(CanvasBackgroundKind.plain);
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.cancel);
    await tester.pump();
    expect(session.isLive, isTrue);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    expect(store.persisted, isNull);
    store.failSaves = false;
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    expect(store.persisted!.background, CanvasBackgroundKind.plain);
    expect(session.isLive, isFalse);
  });

  testWidgets('closing while a save runs also saves the edits made since', (tester) async {
    final store = TestCanvasStore();
    await tester.pumpWidget(testElseplaneApp(store));
    await tester.pumpAndSettle();
    final paused = store.pauseNextSave();
    final session = canvasSession(tester)..setBackground(CanvasBackgroundKind.plain);
    await pumpPastSave(tester);
    expect(paused.started.isCompleted, isTrue);
    session.insert([
      TextElementData(
        id: 'late',
        position: Offset.zero,
        size: const Size(200, 120),
        markdown: 'Typed while saving',
        style: const TextNodeStyle(fontFamily: 'Inter'),
      ),
    ]);
    final closing = tester.binding.handleRequestAppExit();
    await tester.pump();
    expect(session.isLive, isTrue);
    paused.release.complete();
    expect(await closing, AppExitResponse.exit);
    expect(session.isLive, isFalse);
    expect(store.document(), session.document);
    expect(store.document().elements, hasLength(1));
  });

  testWidgets('closing right after typing a link saves it, and closing again waits for the same save', (tester) async {
    final store = TestCanvasStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [MediaElementData(id: 'media', position: const Offset(150, 200), width: 280, url: '')],
      ),
    );
    await pumpElseplaneApp(tester, libraryStore: store);
    await tester.pumpAndSettle();
    canvasSession(tester).editField((id: 'media', field: EditorField.mediaUrl));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), 'example.com');

    final save = store.pauseNextSave();
    final closing = [for (var press = 0; press < 2; press++) tester.binding.handleRequestAppExit()];
    await tester.pump();
    expect(save.started.isCompleted, isTrue);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isTrue);
    save.release.complete();
    expect(await Future.wait(closing), [AppExitResponse.exit, AppExitResponse.exit]);
    expect((store.document().elements.single as MediaElementData).url, 'example.com');
    expect(find.textContaining('import'), findsNothing);
  });

  testWidgets('closing waits for an import that is being saved, and says so', (tester) async {
    final store = TestCanvasStore();
    final files = _ImportFiles(
      encodeTransferZip(
        await encodeTransfer((
          documents: {'New.canvas.json': CanvasDocument.empty()},
          directories: const {},
        ), Attachments(TestAttachmentStore())),
      ),
    );
    await pumpElseplaneApp(tester, libraryStore: store, projectFiles: files);
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    final save = store.pauseNextSave();
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await pumpUntilBusySafe(tester, () => save.started.isCompleted, 'the import to be saved');
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.cancel);
    await tester.pump();
    expect(find.text('An import is still being saved. Try again when it is done.'), findsOneWidget);

    save.release.complete();
    await pumpUntil(tester, () => find.text('Imported 1 canvas.').evaluate().isNotEmpty);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    expect(await tester.runAsync(tester.binding.handleRequestAppExit), AppExitResponse.exit);
    expect(store.library.canvasPaths, contains('New.canvas.json'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing stops for work that starts while it saves', (tester) async {
    final store = TestCanvasStore();
    late SyncHost host;
    Sync createSync(SyncHost lent) {
      host = lent;
      return Sync(changes: ChangeNotifier(), start: () => false, settings: const SizedBox(), dispose: () {});
    }

    await tester.pumpWidget(
      ElseplaneApp(
        services: testServices(library: store, createSync: createSync),
      ),
    );
    await tester.pumpAndSettle();
    final save = store.pauseNextSave();
    canvasSession(tester).setBackground(CanvasBackgroundKind.plain);
    final closing = tester.binding.handleRequestAppExit();
    await tester.pump();
    expect(save.started.isCompleted, isTrue);
    final commit = Completer<void>();
    unawaited(host.finishFirst('Still committing.', () => commit.future));
    save.release.complete();
    await tester.pumpAndSettle();
    expect(await closing, AppExitResponse.cancel);
    expect(find.text('Still committing. Try again when it is done.'), findsOneWidget);

    commit.complete();
    await tester.pump();
    final again = tester.binding.handleRequestAppExit();
    await tester.pumpAndSettle();
    expect(await again, AppExitResponse.exit);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing waits for an export, which may be replacing an older file', (tester) async {
    final files = TestProjectFiles()..saving = Completer();
    await pumpElseplaneApp(tester, libraryStore: TestCanvasStore(), projectFiles: files);
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-export-button')));
    await pumpUntilBusySafe(tester, () => files.saved != null, 'the export');
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.cancel);
    await tester.pump();
    expect(find.text('An export is still being saved. Try again when it is done.'), findsOneWidget);

    files.saving!.complete();
    await tester.pumpAndSettle();
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing works while the file picker is open', (tester) async {
    await pumpElseplaneApp(tester, libraryStore: TestCanvasStore());
    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFilePicker), findsOneWidget);
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
  });

  testWidgets('Linux shows the Sync notice without a sync, and offers no actions', (tester) async {
    final store = TestCanvasStore();
    await tester.pumpWidget(
      testElseplaneApp(store),
    );
    await tester.pumpAndSettle();
    final page = tester.widget<CanvasPage>(find.byType(CanvasPage));
    expect(page.onTitleAction, isNull);
    expect(page.showTitleActionWithoutHover, isFalse);
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub Sync is not supported on Linux yet.'), findsOneWidget);
    expect(find.byType(GitHubSyncSettings), findsNothing);
    for (final action in ['Connect GitHub', 'Import from GitHub', 'Commit']) {
      expect(find.text(action), findsNothing);
    }
    await tester.tap(find.byKey(const ValueKey('settings-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('file-tree-node-${store.library.currentId}')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(find.widgetWithText(MenuItemButton, 'Copy link')).onPressed, isNull);
  });
}

class _ImportFiles extends TestProjectFiles {
  _ImportFiles(this.bytes);

  final Uint8List bytes;

  @override
  Future<({String name, Uint8List bytes})?> open() async => (name: 'library.elseplane.zip', bytes: bytes);
}

class _ExportFiles extends TestProjectFiles {
  late Uint8List bytes;

  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    expect(suggestedName, 'library.elseplane.zip');
    this.bytes = bytes;
    return true;
  }
}
