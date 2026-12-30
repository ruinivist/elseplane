// Verifies rendering-resource lifetimes through lazy culling and removal.
// Exercises the real canvas projection with controlled attachment reads.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/media/media_resources.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_field.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_preview.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts_lite.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  setUp(() => GoogleFontsLite.config.allowRuntimeFetching = false);
  tearDown(() => GoogleFontsLite.config.allowRuntimeFetching = true);

  testWidgets('culling preserves controllers, independent scroll offsets, images, and measurements', (tester) async {
    await _cacheImage(tester);
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final attachments = TestAttachmentStore({path: onePixelPngBytes});
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        _text(List.generate(70, (i) => 'Paragraph $i\n').join('\n')),
        CodeElementData(
          id: 'code',
          position: const ui.Offset(400, 80),
          size: const ui.Size(300, 240),
          language: CodeLanguage.dart,
          source: List.generate(80, (i) => 'line $i').join('\n'),
          title: 'Code',
          showLineNumbers: true,
        ),
        MediaElementData(id: 'image', position: const ui.Offset(30, 360), width: 120, url: path),
      ],
    );
    await pumpCanvas(tester, TestLibraryStore(document), attachmentStore: attachments);
    await tester.pumpAndSettle();
    final text = textBlock(tester);
    final code = codeBlock(tester);
    final media = mediaBlock(tester);
    final canvas = canvasController(tester);
    final image = media.image;
    expect(media.hasImage, isTrue);
    expect(attachments.reads, hasLength(1));
    text.field.scrollController.jumpTo(80);
    code.scrollController.verticalScroller.jumpTo(120);
    final horizontal = code.scrollController.horizontalScroller;
    await tester.pumpAndSettle();
    final textOffset = text.field.scrollController.offset;
    final codeOffset = code.scrollController.verticalScroller.offset;
    final measured = canvas.getInfo('code').childSize;
    await _pan(tester, -20000);
    expect(find.byType(TextElementView), findsNothing);
    expect(find.byType(CodeElementView), findsNothing);
    expect(find.byType(MediaElementView), findsNothing);
    expect(canvas.getInfo('code').childSize, measured);
    await _pan(tester, 20000);
    expect(textBlock(tester), same(text));
    expect(codeBlock(tester), same(code));
    expect(mediaBlock(tester), same(media));
    expect(text.field.scrollController.offset, textOffset);
    expect(code.scrollController.horizontalScroller, same(horizontal));
    expect(media.image, same(image));
    expect(attachments.reads, hasLength(1));
    expect(code.scrollController.verticalScroller.offset, codeOffset);
  });

  testWidgets('shape editor controller, focus node, and scroll offset survive culling', (tester) async {
    final value = _shape(List.generate(80, (index) => 'Shape label line $index').join('\n'));
    await pumpCanvas(
      tester,
      TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [value])),
    );
    final initial = tester.widget<ShapeElementView>(find.byType(ShapeElementView)).resources
      ..session.setSelection([value.id])
      ..session.editField((id: value.id, field: EditorField.markdown));
    await tester.pumpAndSettle();
    initial.field.scrollController.jumpTo(100);
    await tester.pumpAndSettle();
    final scrollOffset = initial.field.scrollController.offset;
    expect(scrollOffset, greaterThan(0));

    await _pan(tester, -20000);
    expect(find.byType(ShapeElementView), findsNothing);
    await _pan(tester, 20000);
    final restored = tester.widget<ShapeElementView>(find.byType(ShapeElementView)).resources;
    expect(restored, same(initial));
    expect(restored.field.controller.text, value.text);
    expect(restored.field.focusNode, same(initial.field.focusNode));
    expect(restored.field.scrollController.offset, scrollOffset);
    expect(tester.takeException(), isNull);
  });

  for (final delayed in [false, true]) {
    testWidgets('Markdown images survive culling and editing with delayed load $delayed', (tester) async {
      await _cacheImage(tester);
      const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
      final delay = delayed ? Completer<Uint8List>() : null;
      final attachments = _DelayedAttachments({path: onePixelPngBytes}, delay: delay);
      final value = _text('![first]($path)\n\n![second][shared]\n\n[shared]: $path');
      await pumpCanvas(
        tester,
        TestLibraryStore(
          CanvasDocument(
            background: CanvasBackgroundKind.plain,
            elements: [value],
          ),
        ),
        attachmentStore: attachments,
      );
      final text = textBlock(tester);
      final uri = Uri.parse(path);
      final provider = text.field.images.resolve(uri).provider;
      expect(attachments.reads, hasLength(1));
      text.session.setSelection(['text']);
      await tester.pumpAndSettle();
      expect(attachments.reads, hasLength(1));
      await _pan(tester, -20000);
      expect(find.byType(TextElementView), findsNothing);
      if (provider != null) {
        // Remove ordinary cache entries: the resource's live stream still pins
        // the decoded image when there are no mounted Image widgets.
        PaintingBinding.instance.imageCache.clear();
        expect(PaintingBinding.instance.imageCache.statusForKey(provider).live, isTrue);
      }
      await _pan(tester, 20000);
      expect(textBlock(tester), same(text));
      expect(attachments.reads, hasLength(1));
      if (delay != null) {
        delay.complete(onePixelPngBytes);
        await tester.pumpAndSettle();
      }
      final loaded = text.field.images.resolve(uri).provider;
      expect(loaded, isA<MemoryImage>());
      expect(tester.widgetList<Image>(find.byType(Image)).every((widget) => identical(widget.image, loaded)), isTrue);
      text.session
        ..setSelection(['text'])
        ..editField((id: 'text', field: EditorField.markdown));
      await tester.pumpAndSettle();
      text.session.endTyping();
      await tester.pumpAndSettle();
      text.session
        ..move(['text'], const ui.Offset(5, 0))
        ..finishOperation()
        ..undo();
      await tester.pumpAndSettle();
      expect(text.field.images.resolve(uri).provider, same(loaded));
      expect(attachments.reads, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('HTTPS Markdown images retain their decoded stream while culled', (tester) async {
    const url = 'https://example.com/retained.png';
    const key = NetworkImage(url);
    await _cacheImage(tester, provider: key);
    await pumpCanvas(
      tester,
      TestLibraryStore(
        CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [
            _text('![remote]($url)'),
          ],
        ),
      ),
    );
    final text = textBlock(tester);
    final provider = text.field.images.resolve(Uri.parse(url)).provider;
    expect(provider, isA<NetworkImage>());
    await _pan(tester, -20000);
    expect(find.byType(Image), findsNothing);
    PaintingBinding.instance.imageCache.clear();
    expect(PaintingBinding.instance.imageCache.statusForKey(key).live, isTrue);
    await _pan(tester, 20000);
    expect(text.field.images.resolve(Uri.parse(url)).provider, same(provider));
    expect(tester.widget<Image>(find.byType(Image)).image, same(provider));
    expect(tester.takeException(), isNull);
  });

  for (final change in ['source', 'removal', 'disposal']) {
    testWidgets('retired Markdown $change rejects a delayed image completion', (tester) async {
      await _cacheImage(tester);
      const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
      const other = 'attachments/22222222-2222-4222-8222-222222222222.png';
      final delay = Completer<Uint8List>();
      final attachments = _DelayedAttachments({}, delay: delay);
      final text = testTextModel(
        _text('![first]($path)'),
        attachmentStore: attachments,
      );
      expect(attachments.reads, isEmpty);
      final uri = Uri.parse(path);
      expect(text.field.images.resolve(uri).provider, isNull);
      expect(attachments.reads, hasLength(1));
      var completions = 0;
      text.field.images.addListener(() => completions++);
      if (change == 'source') {
        text.session.setMarkdown('text', '![replacement]($other)');
      } else if (change == 'removal') {
        text.session.remove(['text']);
        expect(text.disposed, isFalse);
      } else {
        text.dispose();
      }
      delay.complete(onePixelPngBytes);
      await tester.pumpAndSettle();
      expect(completions, 0);
      expect(text.field.images.resolve(uri).provider, isNull);
      expect(text.field.images.resolve(uri).failed, isTrue);
      if (!text.disposed) text.dispose();
    });
  }

  testWidgets('Markdown source reconciliation preserves survivors and reloads restored sources', (tester) async {
    await _cacheImage(tester);
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    const ignored = 'attachments/22222222-2222-4222-8222-222222222222.png';
    final attachments = TestAttachmentStore({path: onePixelPngBytes});
    final text = testTextModel(
      _text('![first]($path)\n\n`![code]($ignored)`\n\n\$![math]($ignored)\$'),
      attachmentStore: attachments,
    );
    addTearDown(text.dispose);
    final uri = Uri.parse(path);
    expect(text.field.images.resolve(Uri.parse(ignored)).failed, isTrue);
    expect(attachments.reads, isEmpty);
    text.field.images.resolve(uri);
    await tester.pumpAndSettle();
    final provider = text.field.images.resolve(uri).provider;
    text.session
      ..setMarkdown('text', 'Different prose\n\n![same][ref]\n\n[ref]: $path')
      ..finishOperation()
      ..undo();
    expect(text.field.images.resolve(uri).provider, same(provider));
    expect(attachments.reads, hasLength(1));
    text.session
      ..setMarkdown('text', 'No image')
      ..finishOperation()
      ..undo();
    expect(text.field.images.resolve(uri).provider, isNull);
    await tester.pumpAndSettle();
    expect(text.field.images.resolve(uri).provider, isA<MemoryImage>());
    expect(attachments.reads, hasLength(2));
  });

  testWidgets('Markdown image read failures remain stable until the source is removed', (tester) async {
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final attachments = TestAttachmentStore();
    final text = testTextModel(
      _text('![missing]($path)'),
      attachmentStore: attachments,
    );
    addTearDown(text.dispose);
    final uri = Uri.parse(path);
    text.field.images.resolve(uri);
    await tester.pumpAndSettle();
    expect(text.field.images.resolve(uri).failed, isTrue);
    expect(text.field.images.resolve(uri).failed, isTrue);
    expect(attachments.reads, hasLength(1));
  });

  for (final label in [false, true]) {
    testWidgets(
      'directory changes and full-key invalidation refresh images in ${label ? 'a label' : 'a Text'} and Media',
      (tester) async {
        await _cacheImage(tester);
        const reference = 'attachments/11111111-1111-4111-8111-111111111111.png';
        const oldPath = 'Old/Folder/$reference';
        const newPath = 'New/Folder/$reference';
        final delayedOldRead = Completer<Uint8List>();
        final attachments = _ContextAttachments(oldPath, delayedOldRead);
        final document = CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [
            if (label) _shape('![local]($reference)') else _text('![local]($reference)'),
            MediaElementData(id: 'media', position: const ui.Offset(30, 360), width: 120, url: reference),
          ],
        );
        final session = testSession(document);
        void Function(Set<String>)? invalidate;
        void registerInvalidator(void Function(Set<String>)? value) => invalidate = value;
        Widget canvas(String directory) => provideEditor(
          session: session,
          attachmentStore: attachments,
          child: MaterialApp(
            theme: buildThemeData(starlessLight, SurfaceStyle.solid),
            home: Scaffold(
              body: CanvasView(
                key: const ValueKey('canvas-view'),
                session: session,
                canvasDirectory: directory,
                onAttachmentInvalidatorChanged: registerInvalidator,
                chrome: const SizedBox.shrink(),
                onOpenLibrary: (_) async {},
              ),
            ),
          ),
        );

        await tester.pumpWidget(canvas('Old/Folder'));
        await tester.pumpAndSettle();
        TextMarkdownField field() => label
            ? tester.widget<ShapeElementView>(find.byType(ShapeElementView)).resources.field
            : textBlock(tester).field;
        final markdown = field();
        final media = mediaBlock(tester);
        markdown.images.resolve(Uri.parse(reference));
        await tester.pumpAndSettle();
        expect(invalidate, isNotNull);
        expect(attachments.reads, contains(oldPath));

        await tester.pumpWidget(canvas('New/Folder'));
        await tester.pumpAndSettle();
        expect(field(), same(markdown));
        expect(mediaBlock(tester), same(media));
        expect(markdown.images.canvasDirectory, 'New/Folder');
        expect(media.canvasDirectory, 'New/Folder');
        expect(attachments.reads, contains(newPath));
        expect(media.hasImage, isTrue);
        expect(media.imageFailed, isTrue);
        expect(markdown.images.resolve(Uri.parse(reference)).failed, isTrue);

        delayedOldRead.complete(onePixelPngBytes);
        await tester.pumpAndSettle();
        expect(media.imageFailed, isTrue, reason: 'the old-folder read must not replace the current source');
        expect(media.image, isNull);
        expect(markdown.images.resolve(Uri.parse(reference)).failed, isTrue);

        attachments.files[newPath] = onePixelPngBytes;
        invalidate!({newPath});
        await tester.pumpAndSettle();
        expect(media.hasImage, isTrue);
        expect(media.imageFailed, isFalse);
        expect(markdown.images.resolve(Uri.parse(reference)).provider, isA<MemoryImage>());
        expect(attachments.reads.where((path) => path == newPath), hasLength(4));
        expect(media.data.aspectRatio, 1);

        final oldMediaProvider = media.image;
        await _pan(tester, -20000);
        expect(find.byType(TextMarkdownPreview), findsNothing);
        expect(find.byType(MediaElementView), findsNothing);
        invalidate!({newPath});
        await tester.pumpAndSettle();
        expect(media.image, isNot(same(oldMediaProvider)));
        expect(attachments.reads.where((path) => path == newPath), hasLength(5));
        await _pan(tester, 20000);
        expect(markdown.images.resolve(Uri.parse(reference)).provider, isA<MemoryImage>());
        expect(attachments.reads.where((path) => path == newPath), hasLength(6));

        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(invalidate, isNull, reason: 'CanvasView unregisters when detached');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('CanvasView re-registers the invalidator across callback and session changes', (tester) async {
    final document = CanvasDocument(background: CanvasBackgroundKind.plain, elements: const []);
    final firstSession = testSession(document);
    final nextSession = testSession(document);
    final firstRegistrations = <void Function(Set<String>)?>[];
    final nextRegistrations = <void Function(Set<String>)?>[];
    void registerFirst(void Function(Set<String>)? callback) => firstRegistrations.add(callback);
    void registerNext(void Function(Set<String>)? callback) => nextRegistrations.add(callback);

    Widget view(EditorSession session, void Function(void Function(Set<String>)?) callback) => provideEditor(
      session: session,
      child: MaterialApp(
        theme: buildThemeData(starlessLight, SurfaceStyle.solid),
        home: Scaffold(
          body: CanvasView(
            key: const ValueKey('canvas-view'),
            session: session,
            chrome: const SizedBox.shrink(),
            onOpenLibrary: (_) async {},
            onAttachmentInvalidatorChanged: callback,
          ),
        ),
      ),
    );

    await tester.pumpWidget(view(firstSession, registerFirst));
    expect(firstRegistrations, [isNotNull]);
    await tester.pumpWidget(view(firstSession, registerNext));
    expect(firstRegistrations, [isNotNull, isNull]);
    expect(nextRegistrations, [isNotNull]);
    await tester.pumpWidget(view(nextSession, registerNext));
    expect(nextRegistrations, [isNotNull, isNull, isNotNull]);
    await tester.pumpWidget(const SizedBox());
    expect(nextRegistrations, [isNotNull, isNull, isNotNull, isNull]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('removal invalidates a delayed image read before resources dispose', (tester) async {
    PaintingBinding.instance.imageCache.clear();
    await _cacheImage(tester);
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final result = Completer<Uint8List>();
    final attachments = _DelayedAttachments({}, delay: result);
    final value = MediaElementData(id: 'image', position: ui.Offset.zero, width: 120, url: path);
    final session = testSession(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [value]));
    final old = MediaResources(session, value, attachments);
    addTearDown(old.dispose);
    session.remove([value.id]);
    expect(old.attached, isFalse);
    expect(old.disposed, isFalse);
    session.insert([value]);
    final current = MediaResources(session, value, attachments);
    addTearDown(current.dispose);
    result.complete(onePixelPngBytes);
    await tester.pumpAndSettle();
    expect(old.image, isNull);
    expect(current.image, isNotNull);
  });

  // ---------- Text fields ----------

  testWidgets('closing an element leaves the open field of another alone', (tester) async {
    final (:session, :shape, :frame) = await _pumpFields(tester);
    session
      ..setSelection(['shape'])
      ..editField((id: 'shape', field: EditorField.markdown));
    await _pumpFrame(tester);
    frame.finishEditing();
    await _pumpFrame(tester);
    expect(session.editing, (id: 'shape', field: EditorField.markdown));
    expect(shape.field.focusNode.hasFocus, isTrue);
  });

  for (final change in ['the field closes', 'another field opens', 'the element is replaced', 'input is blocked']) {
    testWidgets('a pending focus is dropped when $change', (tester) async {
      final (:session, :shape, :frame) = await _pumpFields(tester);
      session
        ..setSelection(['shape'])
        ..editField((id: 'shape', field: EditorField.markdown));
      switch (change) {
        case 'the field closes':
          session.endTyping();
        case 'another field opens':
          session
            ..setSelection(['frame'])
            ..editField((id: 'frame', field: EditorField.frameName));
        case 'the element is replaced':
          _replaceShape(session);
        default:
          shape.canFocus = () => false;
      }
      await _pumpFrame(tester);
      expect(shape.field.focusNode.hasFocus, isFalse);
      expect(frame.focusNode.hasFocus, change == 'another field opens');
    });
  }

  testWidgets('resources of a replaced element do not close its field', (tester) async {
    final (:session, :shape, frame: _) = await _pumpFields(tester);
    _replaceShape(session);
    session.editField((id: 'shape', field: EditorField.markdown));
    shape.finishEditing();
    expect(session.editing, (id: 'shape', field: EditorField.markdown));
  });
}

// ---------- Helpers ----------

/// Mounts only the focus nodes, so the resources are tested without the canvas.
Future<({EditorSession session, ShapeEditorResources shape, FrameEditorResources frame})> _pumpFields(
  WidgetTester tester,
) async {
  final shapeData = ShapeElementData(
    id: 'shape',
    position: ui.Offset.zero,
    size: const ui.Size(200, 100),
    kind: ShapeKind.rectangle,
    strokeColor: const ExactColor(0xff000000),
    strokeWidth: 2,
    fillColor: null,
    text: 'text',
  );
  const frameData = FrameElementData(
    id: 'frame',
    position: ui.Offset(300, 0),
    size: ui.Size(200, 150),
    name: 'name',
    color: ExactColor(0xff000000),
  );
  final session = testSession(
    CanvasDocument(background: CanvasBackgroundKind.plain, elements: [frameData, shapeData]),
  );
  final shape = ShapeEditorResources(session, shapeData, TestAttachmentStore());
  final frame = FrameEditorResources(session, frameData);
  addTearDown(shape.dispose);
  addTearDown(frame.dispose);
  await tester.pumpWidget(
    Column(
      children: [
        for (final focus in [shape.field.focusNode, frame.focusNode]) Focus(focusNode: focus, child: const SizedBox()),
      ],
    ),
  );
  return (session: session, shape: shape, frame: frame);
}

/// Runs a frame even if no widget needs one, as focus waits for the end of it.
Future<void> _pumpFrame(WidgetTester tester) {
  tester.binding.scheduleFrame();
  return tester.pump();
}

/// Deletes the shape and adds an equal one with the same ID.
void _replaceShape(EditorSession session) {
  final shape = session.element('shape')!;
  session
    ..remove({'shape'})
    ..insert([shape]);
}

ShapeElementData _shape(String text) => ShapeElementData(
  id: 'shape',
  position: const ui.Offset(30, 80),
  size: const ui.Size(300, 200),
  kind: ShapeKind.rectangle,
  strokeColor: const ExactColor(0xff000000),
  strokeWidth: 2,
  fillColor: null,
  text: text,
);

TextElementData _text(String markdown) => TextElementData(
  id: 'text',
  position: const ui.Offset(30, 80),
  size: const Size(300, 200),
  markdown: markdown,
  style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
);

class _DelayedAttachments extends TestAttachmentStore {
  _DelayedAttachments(super.initial, {this.delay});

  final Completer<Uint8List>? delay;

  @override
  Future<Uint8List> read(String path) {
    final delay = this.delay;
    if (delay == null) return super.read(path);
    reads.add(path);
    return delay.future;
  }
}

class _ContextAttachments extends TestAttachmentStore {
  _ContextAttachments(this.delayedPath, this.delayedRead);

  final String delayedPath;
  final Completer<Uint8List> delayedRead;

  @override
  Future<Uint8List> read(String path) {
    if (path != delayedPath) return super.read(path);
    reads.add(path);
    return delayedRead.future;
  }
}

Future<void> _cacheImage(WidgetTester tester, {ImageProvider<Object>? provider}) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 1, 1), ui.Paint()..color = const ui.Color(0xff000000));
  final image = (await tester.runAsync(() => recorder.endRecording().toImage(1, 1)))!;
  // An earlier test can leave an entry for the same bytes, which would win over this one.
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages()
    ..putIfAbsent(
      provider ?? MemoryImage(onePixelPngBytes),
      () => OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image))),
    );
}

Future<void> _pan(WidgetTester tester, double dx) async {
  canvasController(tester)
    ..onScaleStart(ScaleStartDetails())
    ..onScaleUpdate(ScaleUpdateDetails(focalPointDelta: ui.Offset(dx, 0)));
  await tester.pumpAndSettle();
}
