@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/app/app.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/transfer/canvas_transfer_zip.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../canvas/test_helpers.dart';

const _image = 'attachments/00000000-0000-4000-8000-000000000001.png';
const _extraImage = 'attachments/00000000-0000-4000-8000-000000000002.png';
const _route = '/s/gh/owner/repo/Guides/Demo.canvas.json?branch=main';

void main() {
  testWidgets('edits and exports a temporary canvas, then opens the library without saving it', (tester) async {
    final store = _CountingLibraryStore();
    final persistentImages = TestAttachmentStore();
    final files = _ExportFiles();
    final firstImage = Completer<http.Response>();
    var imageRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('.canvas.json')) return _documentResponse();
      if (request.url.path.endsWith(_extraImage)) return http.Response.bytes(onePixelPngBytes, 200);
      imageRequests++;
      return imageRequests == 1 ? await firstImage.future : http.Response('', 404);
    });
    _setLocation(_route);
    await tester.pumpWidget(
      ElseplaneApp(
        libraryStore: store,
        attachmentStore: persistentImages,
        projectFiles: files,
        initialTheme: starlessLight,
        initialSurfaceStyle: SurfaceStyle.solid,
        createShareHttpClient: () => client,
      ),
    );
    await pumpUntil(tester, () => find.byType(CanvasPage).evaluate().isNotEmpty && imageRequests == 1);
    final page = tester.widget<CanvasPage>(find.byType(CanvasPage));
    final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    expect(grid.offset, const Offset(30, -20));
    expect(grid.scale, 1.5);
    expect('${web.window.location.pathname}${web.window.location.search}', _route);
    expect(page.titleIndicator, isNull);
    expect(page.titleIndicatorLabel, isNull);
    expect(page.onImport, isNull);
    expect(page.onExportLibrary, isNull);
    // The viewer's own appearance applies, but only their library can change it.
    final theme = BTheme.of(tester.element(find.byType(CanvasPage)));
    expect(theme.colors.canvas, starlessLight.canvas);
    expect(theme.surfaceStyle, SurfaceStyle.solid);
    expect(canvasProvided<AppearanceController?>(tester), isNull);
    canvasSession(tester).setBackground(CanvasBackgroundKind.dotGrid);
    await expectLater(page.onExportCanvas(), throwsFormatException);
    expect(files.saved, isNull);
    firstImage.complete(http.Response('failed', 503));
    await pumpUntil(tester, () => find.text('Retry missing images').evaluate().isNotEmpty);
    canvasSession(tester).setMarkdown('text', '![missing]($_image)\n\n![added]($_extraImage)');
    await expectLater(page.onExportCanvas(), throwsFormatException);
    await tester.pumpAndSettle();
    expect(imageRequests, 1);
    expect(files.saved, isNull);
    await tester.tap(find.text('Retry missing images').first);
    await tester.pumpAndSettle();
    expect(imageRequests, 2);

    grid.scrollBy(const Offset(15, 0));
    expect(await page.onExportCanvas(), isTrue);
    final exported = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
    final canvas = exported.canvases['Guides/Demo.canvas.json']!;
    expect(canvas.background, CanvasBackgroundKind.dotGrid);
    expect(canvas.viewport, (offset: const Offset(40, -20), scale: 1.5));
    expect((canvas.elements.single as TextElementData).markdown, contains(_image));
    expect(exported.attachments, {'Guides/$_extraImage': onePixelPngBytes});
    expect(store.loads, 0);
    expect(store.persisted, isNull);
    expect(persistentImages.files, isEmpty);

    await tester.pumpAndSettle();
    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    expect(find.text('Explorer'), findsOneWidget);
    expect(find.text('Temporary edits aren’t saved.'), findsOneWidget);
    expect(find.text('Untitled'), findsNothing);
    await tester.tap(find.text('Open my library'));
    await tester.pumpAndSettle();
    expect(web.window.location.pathname, '/');
    expect(store.loads, 1);
    expect(canvasProvided<AppearanceController?>(tester), isNotNull);
    expect(store.library.current.name, 'Untitled');
    expect(store.persisted, isNull);
  });

  testWidgets('pasted images and messages stay with the shared canvas', (tester) async {
    final persistentImages = TestAttachmentStore();
    _setLocation(_route);
    await tester.pumpWidget(
      ElseplaneApp(
        libraryStore: TestLibraryStore(),
        attachmentStore: persistentImages,
        createShareHttpClient: () => MockClient(
          (request) async => request.url.path.endsWith('.canvas.json') ? _documentResponse() : http.Response('', 404),
        ),
      ),
    );
    await pumpUntil(tester, () => find.byType(CanvasPage).evaluate().isNotEmpty);
    final sharedImages = canvasProvided<AttachmentStore>(tester);
    final sharedMessages = canvasProvided<NotificationController>(tester);

    final text = textBlock(tester);
    await tester.runAsync(
      () => text.field.insertPastedImage(onePixelPngBytes, 'png', canvasDirectory: text.field.images.canvasDirectory),
    );
    final pasted = canvasAttachmentPaths([text.data]).singleWhere((path) => path != _image);
    expect(await sharedImages.read('Guides/$pasted'), onePixelPngBytes);
    expect(persistentImages.writes, isEmpty);

    sharedMessages.showError('Shared canvas message');
    await tester.pumpAndSettle();
    expect(find.text('Shared canvas message'), findsOneWidget);

    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open my library'));
    await tester.pumpAndSettle();
    expect(canvasProvided<AttachmentStore>(tester), same(persistentImages));
    expect(canvasProvided<NotificationController>(tester), isNot(same(sharedMessages)));
    expect(find.text('Shared canvas message'), findsNothing);
    expect(persistentImages.writes, isEmpty);
  });

  testWidgets('shows Not found without starting the local workspace or guessing a path', (tester) async {
    final store = _CountingLibraryStore();
    final requests = <Uri>[];
    _setLocation(_route);
    await tester.pumpWidget(
      ElseplaneApp(
        libraryStore: store,
        createShareHttpClient: () => MockClient((request) async {
          requests.add(request.url);
          return http.Response('', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The shared canvas was not found.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CanvasPage), findsNothing);
    expect(store.loads, 0);
    expect(requests.map((uri) => uri.pathSegments), [
      ['owner', 'repo', 'refs/heads/main', 'Guides', 'Demo.canvas.json'],
    ]);
  });
}

void _setLocation(String path) {
  final original = web.window.location.href;
  addTearDown(() => web.window.history.replaceState(null, '', original));
  web.window.history.replaceState(null, '', path);
}

http.Response _documentResponse() => http.Response(
  jsonEncode(
    CanvasDocument(
      background: CanvasBackgroundKind.plain,
      viewport: (offset: const Offset(30, -20), scale: 1.5),
      elements: [
        TextElementData(
          id: 'text',
          position: const Offset(10, 20),
          size: const Size(280, 120),
          markdown: '![image]($_image)',
          style: const TextNodeStyle(fontFamily: 'ABeeZee', color: ExactColor(0xff201c1a)),
        ),
      ],
    ).toJson(),
  ),
  200,
);

class _CountingLibraryStore extends TestLibraryStore {
  int loads = 0;

  @override
  Future<CanvasLibrary?> load() {
    loads++;
    return super.load();
  }
}

class _ExportFiles extends TestProjectFiles {
  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    expect(suggestedName, 'canvas.elseplane.zip');
    expect(mimeType, 'application/zip');
    await super.save(bytes, suggestedName: suggestedName, mimeType: mimeType);
    return true;
  }
}
