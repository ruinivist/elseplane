@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../../../test_helpers.dart';
import 'media_element_fixtures.dart';

void main() {
  for (final media in [false, true]) {
    testWidgets(
      '${media ? 'media' : 'text'} image paste reports write failure',
      (tester) async {
        final attachments = (await tester.runAsync(() async => _FailedWrite()))!;
        var document = mediaDocument();
        if (media) {
          document = document.withElements(
            (elements) => elements.add(
              MediaElementData(id: 'media', position: const Offset(120, 150), width: 280, url: unusableMediaSource),
            ),
          );
        } else {
          document = document.withElements(
            (elements) => elements.add(
              TextElementData(
                id: 'text',
                position: const Offset(120, 150),
                size: const Size(280, 120),
                markdown: 'original',
                style: const TextNodeStyle(fontFamily: 'Inter', color: ExactColor(0xff201C1A)),
              ),
            ),
          );
        }
        await pumpCanvas(tester, TestLibraryStore(document), attachmentStore: attachments);
        final text = media ? null : textBlock(tester);
        final image = media ? mediaBlock(tester) : null;
        await tester.tap(
          find.byKey(ValueKey(media ? 'media-url-panel' : 'text-markdown-preview')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await tester.runAsync(() async {
          _dispatchImagePaste(onePixelPngBytes);
          await attachments.started.future;
        });
        await tester.runAsync(() async {
          attachments.release.completeError(StateError('write failed'));
          await attachments.finished.future;
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pump();
        expect(find.text('Could not paste image'), findsOneWidget);
        expect(media ? image!.data.url : text!.data.markdown, media ? unusableMediaSource : 'original');
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('pasting a picture over the size limit into text names the limit', (tester) async {
    final attachments = TestAttachmentStore();
    await pumpCanvas(
      tester,
      TestLibraryStore(
        mediaDocument().withElements(
          (elements) => elements.add(
            TextElementData(
              id: 'text',
              position: const Offset(120, 150),
              size: const Size(280, 120),
              markdown: 'original',
              style: const TextNodeStyle(fontFamily: 'Inter', color: ExactColor(0xff201C1A)),
            ),
          ),
        ),
      ),
      attachmentStore: attachments,
    );
    await tester.tap(find.byKey(const ValueKey('text-markdown-preview')), kind: PointerDeviceKind.mouse);
    await tester.pump();

    await tester.runAsync(() async => _dispatchImagePaste(Uint8List(attachmentMaximumBytes + 1)));
    final notification = find.byTooltip('Dismiss notification');
    await pumpUntil(tester, () => notification.evaluate().isNotEmpty);
    expect(find.text('File exceeds 40 MB'), findsOneWidget);
    expect(textBlock(tester).data.markdown, 'original');
    expect(attachments.writes, isEmpty);
  });

  testWidgets('focused media editor consumes browser paste', (tester) async {
    final attachments = TestAttachmentStore();
    const source = 'foo://x me';
    await pumpCanvas(
      tester,
      TestLibraryStore(
        mediaDocument(
          MediaElementData(
            id: 'media',
            position: const Offset(120, 150),
            width: 400,
            url: source,
          ),
        ),
      ),
      attachmentStore: attachments,
    );

    final model = mediaBlock(tester);
    await tester.tap(find.byKey(const ValueKey('media-url-panel')), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    model.controller.selection = const TextSelection(baseOffset: 0, extentOffset: 7);

    await tester.runAsync(() async => _dispatchTextPaste('keep'));
    await pumpUntil(tester, () => model.controller.text != source);
    expect(model.controller.text, 'keep me');
    expect(model.data.url, source);

    await tester.runAsync(() async => _dispatchImagePaste(onePixelPngBytes));
    await pumpUntil(tester, () => model.hasImage);

    expect(find.byType(MediaElementView), findsOneWidget);
    expect(model.data.url, matches(attachmentPathPattern));
    expect(isImageMediaSource(model.data.url), isTrue);
    expect(attachments.files[model.data.url], onePixelPngBytes);
    expect(model.image, isA<MemoryImage>());
  });
}

void _dispatchTextPaste(String text) => _dispatchPaste(web.DataTransfer()..setData('text/plain', text));

void _dispatchImagePaste(Uint8List bytes) {
  final data = web.DataTransfer();
  data.items.add(
    web.File(
      <web.BlobPart>[bytes.toJS].toJS,
      'pasted.png',
      web.FilePropertyBag(type: 'image/png'),
    ),
  );
  _dispatchPaste(data);
}

void _dispatchPaste(web.DataTransfer data) => web.window.dispatchEvent(
  web.ClipboardEvent(
    'paste',
    web.ClipboardEventInit(clipboardData: data),
  ),
);

class _FailedWrite extends TestAttachmentStore {
  final started = Completer<void>();
  final release = Completer<void>();
  final finished = Completer<void>();

  @override
  Future<void> write(String path, Uint8List bytes) async {
    started.complete();
    try {
      await release.future;
    } finally {
      finished.complete();
    }
  }
}
