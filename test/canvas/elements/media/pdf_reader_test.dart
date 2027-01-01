import 'dart:async';
import 'dart:io';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/elements/media/pdf_reader.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:super_clipboard/super_clipboard.dart';

import '../../test_helpers.dart';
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
    Future<String?> upload(Uint8List bytes) => importCanvasPdf(bytes, Attachments(store), isLive: () => true);
    await expectLater(upload(onePixelPngBytes), throwsA(isA<PdfException>()));
    await expectLater(upload(Uint8List(attachmentMaximumBytes + 1)), throwsFormatException);
    expect(store.files, isEmpty);
    final bytes = samplePdf();
    final path = await upload(bytes);
    expect(path, endsWith('.pdf'));
    expect(store.files[path], bytes);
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

  for (final (name, file, bytes, moves) in [
    ('PDF', 'picked.pdf', samplePdf(), false),
    ('image', 'picked.png', onePixelPngBytes, false),
    ('image picked before the canvas moved to another folder', 'picked.png', onePixelPngBytes, true),
  ]) {
    testWidgets('a picked $name is one step beneath the typing in another object', (tester) async {
      final directory = Directory.systemTemp.createTempSync('elseplane-test');
      addTearDown(() => directory.deleteSync(recursive: true));
      final path = (File('${directory.path}/$file')..writeAsBytesSync(bytes)).path;
      final picker = Completer<List<String>>();
      const channel = MethodChannel('plugins.flutter.io/file_selector');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) => picker.future);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

      final empty = MediaElementData(id: 'media', position: const Offset(150, 130), width: 400, url: '');
      final shape = ShapeElementData(
        id: 'shape',
        position: const Offset(150, 400),
        size: const Size(200, 100),
        kind: ShapeKind.rectangle,
        strokeColor: const ExactColor(0xff000000),
        fillColor: null,
        strokeWidth: 2,
      );
      await pumpCanvas(tester, TestLibraryStore(mediaDocument(empty).copyWith(elements: [empty, shape])));
      final model = mediaBlock(tester);
      await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-device-picker'))));
      const field = (id: 'shape', field: EditorField.markdown);
      final session = canvasSession(tester)
        ..editField(field)
        ..setMarkdown('shape', 'one');
      if (moves) model.setCanvasDirectory('Elsewhere');
      picker.complete([path]);
      await pumpUntil(
        tester,
        () => model.data.url.isNotEmpty && (model.data.pdf == null || find.byType(PdfPageView).evaluate().isNotEmpty),
      );
      expect(session.editing, field);
      session
        ..setMarkdown('shape', 'one two')
        ..undo();
      expect((session.element('shape')! as ShapeElementData).text, '');
      expect(model.data.url, isNotEmpty);
      session.undo();
      expect(model.data, empty);
      await pumpPastSave(tester);
    });
  }

  test('pasting a PDF into a media URL field imports it and ends typing', () async {
    final empty = MediaElementData(id: 'media', position: const Offset(150, 130), width: 400, url: '');
    final store = TestAttachmentStore();
    final model = testMediaModel(empty, store);
    addTearDown(model.dispose);
    final bytes = samplePdf();
    model.session.editField((id: 'media', field: EditorField.mediaUrl));
    await model.paste(Future.value(_PdfClipboardReader(bytes, 'Notes.pdf')));
    expect(model.data.pdf!.title, 'Notes');
    expect(store.files[model.data.url], bytes);
    expect(model.session.editing, isNull);
    expect(model.session.selectedIds, {'media'});
    model.session.undo();
    expect(model.data, empty);
  });

  testWidgets('missing PDF recovers when the same attachment is replaced', (tester) async {
    final attachments = TestAttachmentStore();
    await pumpCanvas(tester, TestLibraryStore(mediaDocument(_block())), attachmentStore: attachments);
    await tester.pumpAndSettle();
    expect(find.text('PDF missing or unreadable'), findsOneWidget);
    final model = mediaBlock(tester);
    final first = model.pdfDocument;
    attachments.files[_path] = samplePdf();
    model.invalidateAttachmentPaths({_path.replaceFirst('.pdf', '.png')});
    expect(model.pdfDocument, same(first));
    model.invalidateAttachmentPaths({_path});
    await _waitForPages(tester);
    expect(find.text('PDF missing or unreadable'), findsNothing);
    expect(model.data.url, _path);
  });

  testWidgets('a PDF and its title hide what is behind them', (tester) async {
    final behind = ShapeElementData(
      id: 'behind',
      kind: ShapeKind.rectangle,
      position: const Offset(100, 80),
      size: const Size(500, 400),
      strokeColor: const ExactColor(0xff000000),
      fillColor: null,
      strokeWidth: 2,
    );
    await pumpCanvas(tester, TestLibraryStore(mediaDocument().copyWith(elements: [behind, _block()])));
    await tester.pumpAndSettle();
    final filters = tester.widgetList<BackdropFilter>(
      find.descendant(of: find.byType(MediaElementView), matching: find.byType(BackdropFilter)),
    );
    expect(filters.map((filter) => filter.enabled), [false, false]);
  });

  testWidgets('wheel scrolls the reader, then pans the canvas at its edge', (tester) async {
    final store = TestLibraryStore(mediaDocument(_block()));
    await pumpCanvas(tester, store, attachmentStore: TestAttachmentStore({_path: samplePdf()}));
    await _waitForPages(tester);
    final model = mediaBlock(tester);
    final canvas = canvasController(tester);
    final point = tester.getCenter(find.byType(PdfReader));
    Future<void> wheel(double dy) async {
      await tester.sendEventToBinding(PointerScrollEvent(position: point, scrollDelta: Offset(0, dy)));
      await tester.pumpAndSettle();
    }

    expect(find.byTooltip('Next page'), findsNothing);
    await wheel(150);
    expect(model.data.pdf!.position.offset, closeTo(0.25, 0.0001));
    expect(canvas.offset, Offset.zero);
    await doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('pdf-title-text'))));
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
  });

  testWidgets('jumping to a short last page moves the reading position once', (tester) async {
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
    final model = mediaBlock(tester);
    await doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('pdf-title-text'))));

    var notifications = 0;
    void count() => notifications++;
    model.session.documentChanges.addListener(count);
    addTearDown(() => model.session.documentChanges.removeListener(count));
    await tester.tap(find.byTooltip('Next page'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.data.pdf!.position, (page: 2, offset: 0.0, zoom: 1.0));
    expect(notifications, 1);
    expect(model.session.editing, isNull, reason: 'page controls are outside the title field');
    expect(model.titleFocusNode.hasFocus, isFalse);
    expect(model.showControls, isTrue);
  });
}

Future<void> _waitForPages(WidgetTester tester) =>
    pumpUntil(tester, () => find.byType(PdfPageView).evaluate().isNotEmpty);

class _PdfClipboardReader extends Fake implements ClipboardReader {
  _PdfClipboardReader(this.bytes, this.name);

  final Uint8List bytes;
  final String name;

  @override
  List<DataFormat> getFormats(List<DataFormat> formats) => [if (formats.contains(Formats.pdf)) Formats.pdf];

  @override
  ReadProgress? getFile(
    FileFormat? format,
    void Function(DataReaderFile) onFile, {
    ValueChanged<Object>? onError,
    bool allowVirtualFiles = true,
    bool synthesizeFilesFromURIs = true,
  }) {
    onFile(_PdfDataReaderFile(bytes, name));
    return _FakeReadProgress();
  }

  @override
  bool canProvide(DataFormat format) => false;
}

class _FakeReadProgress extends Fake implements ReadProgress;

class _PdfDataReaderFile extends Fake implements DataReaderFile {
  _PdfDataReaderFile(this.bytes, this.name);

  final Uint8List bytes;
  final String name;

  @override
  int? get fileSize => bytes.length;

  @override
  String? get fileName => name;

  @override
  Future<Uint8List> readAll() async => bytes;
}
