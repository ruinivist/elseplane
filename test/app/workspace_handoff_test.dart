// Checks editor handoffs, saves, and target lifetimes across navigation.
// Exercises clipboard and attachment lifetimes across editor-to-workspace handoffs.

import 'dart:async';

import 'package:elseplane/attachments/media_files.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_clipboard_payload.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../canvas/test_helpers.dart';

// ---------- Tests ----------

void main() {
  for (final media in [false, true]) {
    for (final failed in [false, true]) {
      testWidgets(
        '${media ? 'media' : 'text'} upload ${failed ? 'failure' : 'completion'} cannot update a switched-out target',
        (tester) async {
          final store = _twoCanvases(_document(media: media));
          final attachments = TestAttachmentStore();
          final write = (await tester.runAsync(() async => attachments.pauseNextWrite()))!;
          await pumpCanvas(tester, store, attachmentStore: attachments);
          late Future<void> upload;
          await tester.runAsync(() async {
            upload = media
                ? tester.widget<MediaElementView>(find.byType(MediaElementView)).resources.importFile((
                    bytes: onePixelPngBytes,
                    extension: 'png',
                    name: null,
                  ))
                : tester
                      .widget<TextElementView>(find.byType(TextElementView))
                      .resources
                      .field
                      .insertPastedImage(onePixelPngBytes, 'png');
            await write.started.future;
          });
          await _switchToB(tester);
          expect(store.library.currentId, 'b');
          await tester.runAsync(() async {
            if (failed) {
              write.release.completeError(StateError('write failed'));
            } else {
              write.release.complete();
            }
            // Pasting ignores this error once the block is gone.
            await (failed && !media ? expectLater(upload, throwsStateError) : upload);
          });
          await tester.pumpAndSettle();
          expect(canvasAttachmentPaths(store.document('a').elements), isEmpty);
          expect(store.document('b').elements, isEmpty);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets('a media upload survives temporary browser focus loss in its original context', (tester) async {
    final store = _twoCanvases(_document(media: true));
    final attachments = TestAttachmentStore();
    final write = (await tester.runAsync(() async => attachments.pauseNextWrite()))!;
    await pumpCanvas(tester, store, attachmentStore: attachments);
    await tester.tap(find.byKey(const ValueKey('media-url-panel')));
    await tester.pumpAndSettle();
    final model = tester.widget<MediaElementView>(find.byType(MediaElementView)).resources;
    late Future<void> upload;
    await tester.runAsync(() async {
      upload = model.importFile((bytes: onePixelPngBytes, extension: 'png', name: null));
      await write.started.future;
    });
    model.focusNode.unfocus();
    await tester.pump();
    model.focusNode.requestFocus();
    await tester.pump();
    await tester.runAsync(() async {
      write.release.complete();
      await upload;
    });
    await tester.pumpAndSettle();
    expect(model.hasImage, isTrue);
    expect(attachments.files.keys, [model.data.url]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a completed upload remains dirty after a failed save and saves on retry', (tester) async {
    final store = _twoCanvases(_document());
    final attachments = TestAttachmentStore();
    await pumpCanvas(tester, store, attachmentStore: attachments);
    final model = tester.widget<TextElementView>(find.byType(TextElementView)).resources;
    await tester.runAsync(() => model.field.insertPastedImage(onePixelPngBytes, 'png'));
    store.failSaves = true;
    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(NotificationHost), matching: find.text('Could not save canvas')),
      findsOneWidget,
    );
    expect(model.data.markdown, contains('![pasted image]'));
    expect(canvasAttachmentPaths(store.document('a').elements), isEmpty);
    store.failSaves = false;
    await tester.tap(find.byKey(const ValueKey('file-tree-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CanvasTitle));
    await tester.pump();
    final picker = find.byType(CanvasFilePicker);
    final route = ModalRoute.of(tester.element(picker))!;
    expect(route.barrierColor, Colors.transparent);
    final scale = find.ancestor(of: picker, matching: find.byType(ScaleTransition));
    expect(tester.widget<ScaleTransition>(scale).scale.value, lessThan(1));
    final fades = find.ancestor(of: picker, matching: find.byType(FadeTransition));
    expect(tester.widgetList<FadeTransition>(fades).every((fade) => fade.opacity.value == 1), isTrue);
    await tester.pumpAndSettle();
    expect(canvasAttachmentPaths(store.document('a').elements), attachments.files.keys.toSet());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a canvas image upload changes no canvas after navigation and never blocks the picker', (tester) async {
    final store = _twoCanvases(CanvasDocument.empty());
    final attachments = TestAttachmentStore();
    final write = (await tester.runAsync(() async => attachments.pauseNextWrite()))!;
    await pumpCanvas(
      tester,
      store,
      attachmentStore: attachments,
      readClipboard: () async => (text: null, file: (name: null, bytes: onePixelPngBytes, extension: 'png')),
    );
    await tester.runAsync(() async {
      await pressCommand(tester, LogicalKeyboardKey.keyV);
      await write.started.future;
    });
    await _switchToB(tester);
    await tester.runAsync(() async {
      write.release.complete();
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect([store.document('a'), store.document('b')].every((document) => document.elements.isEmpty), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  for (final intoTitle in [false, true]) {
    testWidgets(
      '${intoTitle ? 'title' : 'source'} paste can finish after switching without touching a disposed controller',
      (tester) async {
        final read = Completer<Map<String, Object>>();
        _mockClipboard(tester, () => read.future);
        final store = _twoCanvases(_codeDocument());
        await pumpCanvas(tester, store);
        final model = await _focusCode(tester, intoTitle: intoTitle);
        await _pasteCode(tester, intoTitle: intoTitle);
        await _switchToB(tester);
        read.complete({'text': 'NEW'});
        await tester.pumpAndSettle();
        final saved = store.document('a').elements.single as CodeElementData;
        expect(saved.source, 'old source');
        expect(saved.title, 'old title');
        expect(model.data.source, 'old source');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('${intoTitle ? 'title' : 'source'} paste survives temporary focus loss in the same context', (
      tester,
    ) async {
      final read = Completer<Map<String, Object>>();
      _mockClipboard(tester, () => read.future);
      await pumpCanvas(tester, _twoCanvases(_codeDocument()));
      final model = await _focusCode(tester, intoTitle: intoTitle);
      await _pasteCode(tester, intoTitle: intoTitle);
      final node = (intoTitle ? model.titleFocusNode : model.focusNode)..unfocus();
      await tester.pump();
      node.requestFocus();
      await tester.pump();
      if (intoTitle) {
        model.titleController.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
      } else {
        model.controller.selection = const CodeLineSelection(
          baseIndex: 0,
          baseOffset: 0,
          extentIndex: 0,
          extentOffset: 3,
        );
      }
      read.complete({'text': 'NEW'});
      await tester.pumpAndSettle();
      expect(intoTitle ? model.title : model.data.source, intoTitle ? 'NEW title' : 'NEW source');
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  }

  testWidgets('temporary browser blur keeps a code field in one canvas undo group', (tester) async {
    await pumpCanvas(tester, _twoCanvases(_codeDocument()));
    final model = await _focusCode(tester, intoTitle: false);
    model.controller.text = 'first';
    model.focusNode.unfocus();
    await tester.pump();
    model.focusNode.requestFocus();
    await tester.pump();
    model.controller.text = 'second';
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.data.source, 'old source');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the chosen drawing options stay when another canvas opens', (tester) async {
    await pumpCanvas(tester, _twoCanvases(CanvasDocument.empty()));
    final session = canvasSession(tester);
    final chosen = session.defaults.copyWith(width: session.defaults.width + 2);
    session.setDrawingDefaults(chosen);
    await _switchToB(tester);
    expect(canvasSession(tester), isNot(same(session)));
    expect(canvasSession(tester).defaults, chosen);
  });

  testWidgets('delayed Cut does not delete after its session is replaced', (tester) async {
    final store = _twoCanvases(_document());
    final write = Completer<void>();
    await pumpCanvas(tester, store, writeClipboardText: (_) => write.future);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.setSelected(value: true);
    await pressCommand(tester, LogicalKeyboardKey.keyX);
    await _switchToB(tester);
    write.complete();
    await tester.pumpAndSettle();
    expect(store.document('a').elements, hasLength(1));
    expect(store.library.currentId, 'b');
    await tester.pumpWidget(const SizedBox());
  });

  for (final serialized in [false, true]) {
    testWidgets(
      'pending ${serialized ? 'serialized object' : 'URL'} paste completes in Settings while modal shortcuts stay blocked',
      (tester) async {
        final read = Completer<CanvasClipboardSnapshot>();
        var reads = 0;
        await pumpCanvas(
          tester,
          _twoCanvases(CanvasDocument.empty()),
          readClipboard: () {
            reads++;
            return read.future;
          },
        );
        await pressCommand(tester, LogicalKeyboardKey.keyV);
        await tester.tap(find.byKey(const ValueKey('settings-button')));
        await tester.pumpAndSettle();
        await pressCommand(tester, LogicalKeyboardKey.keyV);
        expect(reads, 1);

        read.complete((
          text: serialized ? encodeCanvasClipboard(_document().elements) : 'https://example.com/image.png',
          file: null,
        ));
        await tester.pumpAndSettle();
        if (serialized) {
          expect(find.byType(TextElementView), findsOneWidget);
          expect(tester.widget<TextElementView>(find.byType(TextElementView)).resources.data.markdown, 'Original');
        } else {
          expect(find.byType(MediaElementView), findsOneWidget);
          expect(
            tester.widget<MediaElementView>(find.byType(MediaElementView)).resources.data.url,
            'https://example.com/image.png',
          );
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}

// ---------- Fixtures ----------

/// Opens [document] as canvas A, beside an empty canvas B.
TestCanvasStore _twoCanvases(CanvasDocument document) =>
    TestCanvasStore.holding([testCanvas('a', 'A', document: document), testCanvas('b', 'B')]);

CanvasDocument _document({bool media = false}) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    if (media)
      MediaElementData(id: 'media', position: const Offset(150, 200), width: 280, url: 'https:///missing-host')
    else
      TextElementData(
        id: 'text',
        position: const Offset(150, 200),
        size: const Size(280, 120),
        markdown: 'Original',
        style: const TextNodeStyle(fontFamily: defaultFontFamily),
      ),
  ],
);

CanvasDocument _codeDocument() => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    CodeElementData(
      id: 'code',
      position: const Offset(150, 200),
      size: const Size(280, 240),
      language: CodeLanguage.dart,
      source: 'old source',
      title: 'old title',
      showLineNumbers: false,
    ),
  ],
);

Future<void> _switchToB(WidgetTester tester) async {
  await tester.tap(find.byType(CanvasTitle));
  await tester.pumpAndSettle();
  expect(find.byType(CanvasFilePicker), findsOneWidget);
  expect(find.byType(CircularProgressIndicator), findsNothing);
  await tester.tap(find.byKey(const ValueKey('file-tree-node-b')));
  await tester.pumpAndSettle();
}

Future<CodeEditorResources> _focusCode(WidgetTester tester, {required bool intoTitle}) async {
  final tool = tester.widget<CodeElementView>(find.byType(CodeElementView));
  tool.onEdit();
  await tester.pumpAndSettle();
  final model = tool.resources;
  if (intoTitle) {
    model.session.editField((id: model.data.id, field: EditorField.title));
    await tester.pumpAndSettle();
    model.titleController.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
  } else {
    model.controller.selection = const CodeLineSelection(baseIndex: 0, baseOffset: 0, extentIndex: 0, extentOffset: 3);
  }
  return model;
}

Future<void> _pasteCode(WidgetTester tester, {required bool intoTitle}) async {
  if (intoTitle) {
    final field = find.descendant(
      of: find.byKey(const ValueKey('code-title-input')),
      matching: find.byType(EditableText),
    );
    Actions.invoke(tester.element(field), const PasteTextIntent(SelectionChangedCause.keyboard));
  } else {
    await pressCommand(tester, LogicalKeyboardKey.keyV);
  }
}

void _mockClipboard(WidgetTester tester, Future<Map<String, Object>> Function() read) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? await read() : null,
  );
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
}
