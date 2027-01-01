@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/app/app.dart';
import 'package:elseplane/app/app_platform_web.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/settings/appearance_controller.dart';
import 'package:elseplane/sync/github/github_public_share_client.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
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
const _goneImage = 'attachments/00000000-0000-4000-8000-000000000003.png';
const _route = '/s/gh/owner/repo/Guides/Demo.canvas.json?branch=main';

void main() {
  testWidgets('edits and exports a temporary canvas, then opens the library without saving it', (tester) async {
    final store = _CountingStore();
    final persistentImages = TestAttachmentStore();
    final files = _ExportFiles();
    final images = <Completer<http.Response>>[];
    final client = MockClient((request) async {
      if (request.url.path.endsWith('.canvas.json')) return _documentResponse();
      if (request.url.path.endsWith(_extraImage)) return http.Response.bytes(onePixelPngBytes, 200);
      if (request.url.path.endsWith(_goneImage)) return http.Response('', 404);
      images.add(Completer());
      return await images.last.future;
    });
    _setLocation(_route);
    await tester.pumpWidget(
      ElseplaneApp(
        services: testServices(
          library: store,
          attachments: persistentImages,
          projectFiles: files,
          share: currentShareRoute(createHttpClient: () => client),
        ),
        initialTheme: starlessLight,
      ),
    );
    await pumpUntil(tester, () => find.byType(CanvasPage).evaluate().isNotEmpty && images.length == 1);
    CanvasPage currentPage() => tester.widget<CanvasPage>(find.byType(CanvasPage));
    final page = currentPage();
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
    expect(canvasProvided<AppearanceController?>(tester), isNull);
    canvasSession(tester).setBackground(CanvasBackgroundKind.dotGrid);

    final failedExport = expectLater(page.onExportCanvas(), throwsA(isA<GitHubShareFailure>()));
    await tester.pumpAndSettle();
    images.single.complete(http.Response('failed', 503));
    await tester.pumpAndSettle();
    await failedExport;
    expect(find.text('Retry missing images'), findsOneWidget);
    expect(files.saved, isNull);

    canvasSession(tester).setMarkdown('text', '![image]($_image)\n\n![added]($_extraImage)\n\n![gone]($_goneImage)');
    await expectLater(currentPage().onExportCanvas(), throwsA(isA<GitHubShareFailure>()));
    await tester.pumpAndSettle();
    expect(images, hasLength(1));
    expect(find.text('Retry missing images'), findsOneWidget);
    await tester.tap(find.text('Retry missing images'));
    await tester.pumpAndSettle();
    expect(images, hasLength(2));
    expect(find.text('Retry missing images'), findsNothing);

    grid.scrollBy(const Offset(15, 0));
    final export = currentPage().onExportCanvas();
    final again = currentPage().onExportCanvas();
    await tester.pumpAndSettle();
    expect(files.saved, isNull);
    images.last.complete(http.Response.bytes(onePixelPngBytes, 200));
    await tester.pumpAndSettle();
    expect(await Future.wait([export, again]), [true, true]);
    expect(files.saves, 1);
    expect(find.byWidgetPredicate((widget) => widget is Image && widget.image is MemoryImage), findsNWidgets(2));
    expect(files.saved!.name, 'canvas.elseplane.zip');
    expect(files.saved!.mimeType, 'application/zip');
    final exported = await decodeTransfer(ZipTransferSource(files.saved!.bytes));
    final canvas = exported.canvases['Guides/Demo.canvas.json']!;
    expect(canvas.background, CanvasBackgroundKind.dotGrid);
    expect(canvas.viewport, (offset: const Offset(40, -20), scale: 1.5));
    expect((canvas.elements.single as TextElementData).markdown, contains(_image));
    expect(exported.attachmentPaths, {'Guides/$_image', 'Guides/$_extraImage'});
    expect(await exported.readAttachment('Guides/$_extraImage'), onePixelPngBytes);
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
    expect(store.current.name, 'Untitled');
    expect(store.persisted, isNull);
  });

  testWidgets('pasted images and messages stay with the shared canvas', (tester) async {
    final persistentImages = TestAttachmentStore();
    _setLocation(_route);
    await tester.pumpWidget(
      ElseplaneApp(
        services: testServices(
          attachments: persistentImages,
          share: currentShareRoute(
            createHttpClient: () => MockClient(
              (request) async =>
                  request.url.path.endsWith('.canvas.json') ? _documentResponse() : http.Response('', 404),
            ),
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => find.byType(CanvasPage).evaluate().isNotEmpty);
    final sharedImages = canvasProvided<Attachments>(tester);
    final sharedMessages = canvasProvided<NotificationController>(tester);

    final text = textBlock(tester);
    await tester.runAsync(
      () => text.field.insertPastedImage(onePixelPngBytes, 'png'),
    );
    final pasted = canvasAttachmentPaths([text.data]).singleWhere((path) => path != _image);
    expect(await tester.runAsync(() => sharedImages.read(pasted)), onePixelPngBytes);
    expect(persistentImages.writes, isEmpty);

    sharedMessages.showError('Shared canvas message');
    await tester.pumpAndSettle();
    expect(find.text('Shared canvas message'), findsOneWidget);

    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open my library'));
    await tester.pumpAndSettle();
    expect(canvasProvided<Attachments>(tester), isNot(same(sharedImages)));
    expect(canvasProvided<NotificationController>(tester), isNot(same(sharedMessages)));
    expect(find.text('Shared canvas message'), findsNothing);
    expect(persistentImages.writes, isEmpty);
  });

  testWidgets('shows Not found without starting the local workspace or guessing a path', (tester) async {
    final store = _CountingStore();
    final requests = <Uri>[];
    _setLocation(_route);
    await tester.pumpWidget(
      ElseplaneApp(
        services: testServices(
          library: store,
          share: currentShareRoute(
            createHttpClient: () => MockClient((request) async {
              requests.add(request.url);
              return http.Response('', 404);
            }),
          ),
        ),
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

class _CountingStore extends TestCanvasStore {
  int loads = 0;

  @override
  Future<T> transaction<T>(Future<T> Function(StoreRecords records) action, {required bool write}) {
    loads++;
    return super.transaction(action, write: write);
  }
}

class _ExportFiles extends TestProjectFiles {
  int saves = 0;

  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    saves++;
    await super.save(bytes, suggestedName: suggestedName, mimeType: mimeType);
    return true;
  }
}
