import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/media/pdf_reader.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../test_helpers.dart';
import 'media_element_fixtures.dart';

const _path = 'attachments/123e4567-e89b-42d3-a456-426614174000.pdf';

MediaElementData _block() => MediaElementData(
  id: 'pdf',
  position: const Offset(150, 130),
  width: 400,
  url: _path,
  pdf: (title: 'Notes', height: 320.0, position: initialPdfPosition),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Pdfrx.cacheDirectoryPath = '.';
    await pdfrxFlutterInitialize();
  });

  test('only readable PDFs are stored and rendered locally', () async {
    final store = TestAttachmentStore();
    Future<String?> upload(Uint8List bytes) =>
        importCanvasPdf(bytes, store, canvasDirectory: 'Notes', isLive: () => true);
    await expectLater(upload(onePixelPngBytes), throwsA(isA<PdfException>()));
    await expectLater(upload(Uint8List(attachmentMaximumBytes + 1)), throwsFormatException);
    expect(store.files, isEmpty);
    final bytes = samplePdf();
    final path = await upload(bytes);
    expect(path, endsWith('.pdf'));
    expect(store.files['Notes/$path'], bytes);
    final doc = await openCanvasPdf(bytes);
    addTearDown(doc.dispose);
    expect(doc.pages.map((page) => page.height), [600, 800]);
    final image = await doc.pages.last.renderForDisplay();
    expect(image?.width, 400);
    image?.dispose();
  });

  test('PDF dimensions, title and position round trip only for local PDFs', () {
    final block = _block().withPdfPosition((page: 2, offset: 0.25, zoom: 1.5));
    expect(MediaElementData.fromJson(block.toJson()), block);
    expect(newPdfView('book.v2.PDF').title, 'book.v2');
    final link = block.copyWith(url: 'https://example.com/file.pdf', width: 200);
    expect(link.pdf, isNull);
    final replaced = link.copyWith(url: _path);
    expect(replaced.pdf!.position, initialPdfPosition);
    expect(Size(replaced.width, replaced.pdf!.height), pdfDefaultSize);
    expect(MediaElementData.fromJson(replaced.toJson()), replaced);
    for (final url in ['https://example.com/file.pdf', '../$_path', 'attachments/bad.pdf']) {
      expect(() => MediaElementData.fromJson(block.toJson()..['url'] = url), throwsFormatException);
    }
    for (final edit in [
      {'page': 0},
      {'page': 1.25},
      {'offset': 1},
      {'zoom': double.nan},
      {'height': -1},
    ]) {
      final json = block.toJson();
      (json['pdf']! as Map).addAll(edit);
      expect(() => MediaElementData.fromJson(json), throwsFormatException);
    }
    final resized = resizeMediaElement(block, const Offset(50, -20), 1);
    expect((resized.width, resized.pdf!.height), (450, 300));
    expect(resized.pdf!.position, block.pdf!.position);
  });

  test('reading is independent of undo, redo and other views of the same file', () {
    final model = testMediaModel(_block(), TestAttachmentStore());
    addTearDown(model.dispose);
    final session = model.session;
    const position = (page: 2, offset: 0.25, zoom: 1.5);
    session
      ..insert([model.data.copyWith(id: 'copy')])
      ..finishOperation()
      ..setPdfTitle('pdf', 'New title')
      ..finishOperation()
      ..setPdfPosition('pdf', position)
      ..undo();
    expect(model.data.pdf!.title, 'Notes');
    expect(model.data.pdf!.position, position);
    expect((session.element('copy')! as MediaElementData).pdf!.position, initialPdfPosition);
    session
      ..setPdfPosition('pdf', initialPdfPosition)
      ..redo();
    expect(model.data.pdf!.title, 'New title');
    expect(model.data.pdf!.position, initialPdfPosition);
  });

  testWidgets('missing PDF recovers when the same attachment is replaced', (tester) async {
    final attachments = TestAttachmentStore();
    await pumpCanvas(tester, TestLibraryStore(mediaDocument(_block())), attachmentStore: attachments);
    await tester.pumpAndSettle();
    expect(find.text('PDF missing or unreadable'), findsOneWidget);
    final model = tester.widget<MediaElementView>(find.byType(MediaElementView)).resources;
    final first = model.pdfDocument;
    attachments.files[_path] = samplePdf();
    model.invalidateAttachmentPaths({'Elsewhere/$_path'});
    expect(model.pdfDocument, same(first));
    model.invalidateAttachmentPaths({_path});
    await _waitForPages(tester);
    expect(find.text('PDF missing or unreadable'), findsNothing);
    expect(model.data.url, _path);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wheel scrolls the reader, then pans the canvas at its edge', (tester) async {
    final store = TestLibraryStore(mediaDocument(_block()));
    await pumpCanvas(tester, store, attachmentStore: TestAttachmentStore({_path: samplePdf()}));
    await _waitForPages(tester);
    final model = tester.widget<MediaElementView>(find.byType(MediaElementView)).resources;
    final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    final point = tester.getCenter(find.byType(PdfReader));
    Future<void> wheel(double dy) async {
      await tester.sendEventToBinding(PointerScrollEvent(position: point, scrollDelta: Offset(0, dy)));
      await tester.pumpAndSettle();
    }

    expect(find.byTooltip('Next page'), findsNothing);
    await wheel(150);
    expect(model.data.pdf!.position.offset, closeTo(0.25, 0.0001));
    expect(canvas.offset, Offset.zero);
    await tester.tap(find.byKey(const ValueKey('pdf-title-text')), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.titleFocusNode.hasFocus, isTrue);
    await tester.enterText(find.byKey(const ValueKey('pdf-title-input')), 'New notes');
    expect(model.data.pdf!.title, 'New notes');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next page'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.data.pdf!.position.page, 2);
    await wheel(80);
    final beforeZoom = model.data.pdf!.position;
    var positionNotifications = 0;
    void countPosition() => positionNotifications++;
    model.session.addListener(countPosition);
    addTearDown(() => model.session.removeListener(countPosition));
    await tester.tap(find.byTooltip('Zoom in'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.data.pdf!.position, (page: beforeZoom.page, offset: beforeZoom.offset, zoom: 1.25));
    expect(positionNotifications, 1);
    final scrollbar = find.descendant(of: find.byType(PdfReader), matching: find.byType(Scrollbar));
    expect(scrollbar, findsOneWidget);
    expect(tester.getTopRight(scrollbar).dx, tester.getTopRight(find.byType(PdfReader)).dx);
    positionNotifications = 0;
    model.session.resizeMedia('pdf', const Offset(-60, 40), 1);
    await tester.pumpAndSettle();
    expect(model.data.pdf!.position, (page: beforeZoom.page, offset: beforeZoom.offset, zoom: 1.25));
    expect(positionNotifications, 1);
    expect(tester.getSize(find.byType(PdfReader)), const Size(340, 360));
    positionNotifications = 0;
    await tester.tap(find.byTooltip('Fit to width'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.data.pdf!.position, (page: beforeZoom.page, offset: beforeZoom.offset, zoom: 1));
    expect(positionNotifications, 1);
    await wheel(2000);
    expect(canvas.offset, Offset.zero);
    await wheel(20);
    expect(canvas.offset, const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 400));
    expect(store.persisted!.elements.single, model.data);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('jumping to a short last page emits once and preserves matching body border', (tester) async {
    final block = _block().copyWith(
      width: 300,
      pdf: (title: 'Notes', height: 500.0, position: initialPdfPosition),
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(mediaDocument(block)),
      attachmentStore: TestAttachmentStore({_path: samplePdf()}),
    );
    await _waitForPages(tester);
    final model = tester.widget<MediaElementView>(find.byType(MediaElementView)).resources;
    ClipRRect bodyClip() => tester.widget<ClipRRect>(
      find.ancestor(of: find.byType(PdfReader), matching: find.byType(ClipRRect)).first,
    );
    BoxDecoration bodyBorder() => tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.ancestor(of: find.byType(PdfReader), matching: find.byType(Stack)).first,
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .singleWhere((decoration) => decoration.border != null);
    final unselectedBox = bodyBorder();
    expect(unselectedBox.borderRadius, bodyClip().borderRadius);
    expect(unselectedBox.border!.top.width, 1);

    model.session.setSelection({'pdf'});
    await tester.pumpAndSettle();
    final selectedBox = bodyBorder();
    expect(selectedBox.borderRadius, bodyClip().borderRadius);
    expect(selectedBox.border!.top.width, 2);

    await tester.tap(find.byKey(const ValueKey('pdf-title-text')), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    var notifications = 0;
    void count() => notifications++;
    model.session.addListener(count);
    addTearDown(() => model.session.removeListener(count));
    await tester.tap(find.byTooltip('Next page'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.data.pdf!.position, (page: 2, offset: 0.0, zoom: 1.0));
    expect(notifications, 1);
    await tester.pumpWidget(const SizedBox());
  });
}

Future<void> _waitForPages(WidgetTester tester) async {
  for (var i = 0; i < 50 && find.byType(PdfPageView).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(find.byType(PdfPageView), findsWidgets);
}
