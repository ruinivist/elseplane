@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;

import 'package:elseplane/app/app.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/attachments/attachment_store_native.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/github/github_sync_settings.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/library_store_native.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

void main() {
  test('native library reopens moved images and exports the portable tree', () async {
    final directory = Directory.systemTemp.createTempSync('elseplane-export-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/library.sqlite3';
    final store = SqliteLibraryStore.open(path);
    final images = FileAttachmentStore(Directory('${directory.path}/media'));
    final files = _ExportFiles();
    final controller = LibraryController(store: store, attachments: Attachments(images), files: files);
    const image = 'attachments/00000000-0000-4000-8000-000000000001.png';
    final bytes = Uint8List.fromList([1, 2, 3]);
    await controller.load();
    await controller.create(const CanvasFile(id: 'folder', name: 'Projects'));
    await controller.create(const CanvasFile(id: 'empty', name: 'Empty'));
    await images.write(image, bytes);
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [MediaElementData(id: 'img', position: Offset.zero, width: 120, url: image)],
    );
    await controller.create(CanvasFile(id: 'map', name: 'Draft', document: document));
    await controller.rename('map', 'Map');
    await controller.move('map', parentId: 'folder');
    controller.dispose();
    store.close();

    final reopened = SqliteLibraryStore.open(path);
    addTearDown(reopened.close);
    final restored = LibraryController(store: reopened, attachments: Attachments(images), files: files);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.library.currentId, 'map');
    expect(restored.library.current.document, document);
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
    final store = SqliteLibraryStore.open(path);
    await tester.pumpWidget(ElseplaneApp(libraryStore: store, attachmentStore: TestAttachmentStore()));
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
    final reopened = SqliteLibraryStore.open(path);
    addTearDown(reopened.close);
    final document = (await reopened.load())!.current.document!;
    expect((document.elements.single as TextElementData).markdown, 'Linux draft');
    expect(document.viewport, view);
  });

  testWidgets('failed close keeps the live editor and retries its unsaved change', (tester) async {
    final store = TestLibraryStore()..failSaves = true;
    await tester.pumpWidget(ElseplaneApp(libraryStore: store, attachmentStore: TestAttachmentStore()));
    await tester.pumpAndSettle();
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

  testWidgets('Linux shows the Sync notice without configuring GitHub or offering actions', (tester) async {
    final store = TestLibraryStore();
    await tester.pumpWidget(
      ElseplaneApp(
        libraryStore: store,
        attachmentStore: TestAttachmentStore(),
        githubMediatorUrl: Uri.parse('https://mediator.example'),
        githubAppSlug: 'test-app',
        consumeGitHubCompletion: () => fail('Unexpected GitHub completion check'),
        createShareHttpClient: () => fail('Unexpected share client'),
      ),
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

class _ExportFiles extends TestProjectFiles {
  late Uint8List bytes;

  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    expect(suggestedName, 'library.elseplane.zip');
    this.bytes = bytes;
    return true;
  }
}
