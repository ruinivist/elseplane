// Verifies media editing, rendering resources, and asynchronous workflows.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/media/media_link_card.dart';
import 'package:elseplane/canvas/editor/elements/media/media_resources.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../../test_helpers.dart';
import 'media_element_fixtures.dart';

void main() {
  testWidgets('URL changes publish the value after clearing the previous image', (tester) async {
    const url = 'https://example.com/image.png';
    const link = 'https://example.com/articles/design';
    await _cacheImage(url);
    final model = testMediaModel(
      _media(url),
      TestAttachmentStore(),
    );
    addTearDown(model.dispose);
    expect(model.hasImage, isTrue);
    final changes = <(String, bool)>[];
    model.session.documentChanges.addListener(() => changes.add((model.data.url, model.hasImage)));
    model.controller.text = link;
    model.commitUrl();
    expect(changes, [(link, false)]);
    expect(model.isLink, isTrue);
  });

  testWidgets('animated image decodes only while its block is mounted', (tester) async {
    const url = 'https://example.com/loop.gif';
    final codec = _LoopingCodec(await _image());
    PaintingBinding.instance.imageCache.putIfAbsent(
      const NetworkImage(url),
      () => MultiFrameImageStreamCompleter(codec: SynchronousFuture(codec), scale: 1),
    );
    final model = testMediaModel(_media(url), TestAttachmentStore());
    addTearDown(model.dispose);
    Future<int> framesPlayed() async {
      // Let a frame that was already decoding finish first.
      await tester.pump(const Duration(milliseconds: 100));
      final before = codec.frames;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return codec.frames - before;
    }

    await tester.pumpWidget(_mediaView(model));
    expect(await framesPlayed(), greaterThan(2));
    final handles = codec.image.debugGetOpenHandleStackTraces()!.length;
    expect(await framesPlayed(), greaterThan(2));
    expect(codec.image.debugGetOpenHandleStackTraces(), hasLength(handles), reason: 'shown frames are released');
    final size = model.canvasSize;

    await tester.pumpWidget(const SizedBox());
    expect(await framesPlayed(), 0);
    expect(model.canvasSize, size);

    await tester.pumpWidget(_mediaView(model));
    expect(await framesPlayed(), greaterThan(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('saved image shape sizes the block before and after its bytes load', (tester) async {
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final attachments = _DelayedAttachment();
    final model = testMediaModel(_media(path).copyWith(aspectRatio: 1), attachments);
    addTearDown(model.dispose);
    await tester.pumpWidget(_mediaView(model));
    expect(model.canvasSize, const Size(400, 400));
    expect(find.byKey(const ValueKey('media-image-placeholder')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-url-field')), findsNothing);

    var changes = 0;
    model.session.documentChanges.addListener(() => changes++);
    attachments.bytes.complete(onePixelPngBytes);
    await pumpUntil(tester, () => find.byKey(const ValueKey('media-image-placeholder')).evaluate().isEmpty);
    expect(model.canvasSize, const Size(400, 400));
    expect(changes, 0);
  });

  testWidgets('unmeasured image uses a fixed box, then saves its shape outside undo', (tester) async {
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final attachments = _DelayedAttachment();
    final model = testMediaModel(_media(path), attachments);
    addTearDown(model.dispose);
    await tester.pumpWidget(_mediaView(model));
    expect(model.canvasSize, const Size(400, 300));
    model.session
      ..move([model.data.id], const Offset(10, 0))
      ..finishOperation()
      ..undo();

    attachments.bytes.complete(onePixelPngBytes);
    await pumpUntil(tester, () => model.data.aspectRatio != null);
    expect(model.canvasSize, const Size(400, 400));

    model.session.redo();
    expect(model.data.position, const Offset(130, 150), reason: 'measuring keeps the redo step');
    expect(model.data.aspectRatio, 1);
    for (var i = 0; i < 2; i++) {
      model.session.undo();
      expect(model.data.position, const Offset(120, 150));
      expect(model.data.aspectRatio, 1, reason: 'measuring is not an undo step');
    }
  });

  testWidgets('evicted image that cannot reload falls back to the URL panel', (tester) async {
    const url = 'https://example.com/evicted.png';
    await _cacheImage(url);
    final model = testMediaModel(_media(url), TestAttachmentStore());
    addTearDown(model.dispose);
    await tester.pumpWidget(_mediaView(model));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('media-image')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(_mediaView(model));
    await tester.pumpAndSettle();
    expect(model.hasImage, isFalse);
    expect(find.byKey(const ValueKey('media-url-field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing image attachment falls back to the URL panel', (tester) async {
    const path = 'attachments/11111111-1111-4111-8111-111111111111.png';
    final model = testMediaModel(_media(path).copyWith(aspectRatio: 1), TestAttachmentStore());
    addTearDown(model.dispose);
    await tester.pumpWidget(_mediaView(model));
    await tester.pumpAndSettle();
    expect(model.hasImage, isFalse);
    expect(find.byKey(const ValueKey('media-url-field')), findsOneWidget);
    expect(model.data.aspectRatio, 1);
  });

  testWidgets('unsupported stored media source stays unresolved and inert', (tester) async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('', 500);
    });
    addTearDown(client.close);
    final model = testMediaModel(
      _media('javascript:alert(1)'),
      TestAttachmentStore(),
      previewClient: client,
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(_mediaView(model));
    await tester.pumpAndSettle();

    expect(model.data.url, 'javascript:alert(1)');
    expect(model.image, isNull);
    expect(model.hasImage, isFalse);
    expect(model.isLink, isFalse);
    expect(find.byKey(const ValueKey('media-url-field')), findsOneWidget);
    expect(find.byType(MediaLinkCard), findsNothing);
    expect(find.byKey(const ValueKey('media-open-link')), findsNothing);
    expect(requests, 0);
  });

  test('bare image source loads through resolved HTTPS without rewriting saved text', () async {
    const source = '  example.com/image.png  ';
    await _cacheImage('https://example.com/image.png');
    final model = testMediaModel(
      _media(source),
      TestAttachmentStore(),
    );
    addTearDown(model.dispose);

    expect(model.data.url, source);
    expect(model.image, const NetworkImage('https://example.com/image.png'));
    expect(model.hasImage, isTrue);
  });

  for (final source in ['https://example.com/extensionless?format=image', 'http://youtu.be/M7lc1UVf-VE']) {
    testWidgets('generic link "$source" makes no image or metadata request', (tester) async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('', 500);
      });
      addTearDown(client.close);
      final model = testMediaModel(_media(source), TestAttachmentStore(), previewClient: client);
      addTearDown(model.dispose);
      await tester.pumpWidget(_mediaView(model));
      await tester.pumpAndSettle();

      expect(model.isLink, isTrue);
      expect(model.image, isNull);
      expect(requests, 0);
      expect(find.byType(MediaLinkCard), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('provider preview stays retained while the media body is culled', (tester) async {
    const url = 'https://www.youtube.com/watch?v=M7lc1UVf-VE';
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response(jsonEncode({'title': 'Retained', 'provider_name': 'YouTube'}), 200);
    });
    addTearDown(client.close);
    final model = testMediaModel(
      _media(url),
      TestAttachmentStore(),
      previewClient: client,
    );
    addTearDown(model.dispose);

    await tester.pumpWidget(_mediaView(model));
    await tester.pumpAndSettle();
    expect(model.linkMetadata?.title, 'Retained');
    expect(requests, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_mediaView(model));
    await tester.pumpAndSettle();
    expect(model.linkMetadata?.title, 'Retained');
    expect(requests, 1);
  });

  testWidgets('media places as a selectable URL-only node', (tester) async {
    await pumpCanvas(tester, TestLibraryStore(mediaDocument()));

    await tester.tap(find.byKey(const ValueKey('toolbar-media')));
    await tester.pump();
    await tester.tapAt(const Offset(120, 180), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();

    final model = mediaBlock(tester);
    expect(model.data.position, const Offset(120, 180));
    expect(model.data.width, mediaNodeDefaultWidth);
    expect(model.hasImage, isFalse);
    expect(find.byKey(const ValueKey('media-url-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-device-picker')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-block-handle')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-block-rotate-control')), findsNothing);
    expect(find.byKey(const ValueKey('media-block-delete-control')), findsOneWidget);
    expect(model.focusNode.hasFocus, isTrue);

    const rawLink = '  example.com/articles/design?source=field  ';
    var publications = 0;
    model.session.documentChanges.addListener(() => publications++);
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-url-field'))));
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), rawLink);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(model.hasImage, isFalse);
    expect(model.isLink, isTrue);
    expect(model.data.url, rawLink);
    expect(model.controller.text, rawLink);
    expect(find.byKey(const ValueKey('media-url-field')), findsOneWidget);
    expect(publications, 1);

    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-url-field'))));
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), rawLink);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(model.data.url, rawLink);
    expect(model.controller.text, rawLink);
    expect(publications, 1);

    const validUrl = 'https://example.com/new-image.png';
    await _cacheImage(validUrl);
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-url-field'))));
    await tester.enterText(
      find.byKey(const ValueKey('media-url-field')),
      validUrl,
    );
    await tester.pump();
    expect(model.hasImage, isFalse);
    expect(model.data.url, rawLink);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(model.hasImage, isTrue);
    expect(model.active, isTrue);
    expect(find.byKey(const ValueKey('media-image')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-url-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-block-rotate-control')), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(MediaElementView)), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(model.selected, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('link bodies cancel zoomed drags as one history operation', (tester) async {
    const position = Offset(120, 150);
    final launcher = installUrlLauncher();
    final model = await _pumpMedia(tester, 'https://example.com/articles/design', width: 480);
    final canvas = canvasController(tester)..updateScalebyDelta(0.5, focalPoint: Offset.zero);
    await tester.pumpAndSettle();
    final canceledDrag = await tester.startGesture(
      tester.getCenter(find.byType(MediaLinkCard)),
      kind: PointerDeviceKind.mouse,
    );
    await canceledDrag.moveBy(const Offset(12, 0));
    await tester.pump();
    await canceledDrag.cancel();
    await tester.pumpAndSettle();
    expect(model.data.position, position + const Offset(12, 0) / canvas.scale);
    expect(launcher.launched, isEmpty);
    model.session.undo();
    expect(model.data.position, position);
  });

  testWidgets('rejected second pointer does not activate or open a link', (tester) async {
    const firstUrl = 'https://first.example/articles/design';
    const secondUrl = 'https://second.example/articles/design';
    final launcher = installUrlLauncher();
    await pumpCanvas(
      tester,
      TestLibraryStore(
        CanvasDocument(
          background: CanvasBackgroundKind.plain,
          elements: [
            MediaElementData(id: 'first', position: const Offset(120, 150), width: 480, url: firstUrl),
            MediaElementData(id: 'second', position: const Offset(120, 300), width: 480, url: secondUrl),
          ],
        ),
      ),
    );
    final firstModel = tester.widget<MediaElementView>(find.byType(MediaElementView).at(0)).resources;
    final secondModel = tester.widget<MediaElementView>(find.byType(MediaElementView).at(1)).resources;
    final cards = find.byType(MediaLinkCard);
    expect(cards, findsNWidgets(2));
    final firstCardPosition = tester.getCenter(cards.at(0));
    final mouse = await tester.startGesture(
      firstCardPosition,
      pointer: 1,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    final stylus = await tester.startGesture(
      tester.getCenter(cards.at(1)),
      pointer: 2,
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await stylus.up();
    await tester.pumpAndSettle();

    expect(secondModel.active, isFalse);
    expect(launcher.launched, isEmpty);

    await mouse.up();
    await tester.pumpAndSettle();
    expect(firstModel.active, isTrue);
    expect(secondModel.active, isFalse);
    expect(launcher.launched, isEmpty);
    await tester.tapAt(firstCardPosition, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(firstModel.active, isTrue);
    expect(secondModel.active, isFalse);
    expect(launcher.launched, [firstUrl]);
  });

  testWidgets('provider link body uses the same combined activation', (tester) async {
    const url = 'https://www.youtube.com/watch?v=M7lc1UVf-VE';
    final client = MockClient((_) async => http.Response('{}', 200));
    addTearDown(client.close);
    final launcher = installUrlLauncher();
    final model = testMediaModel(
      _media(url),
      TestAttachmentStore(),
      previewClient: client,
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(
      _mediaView(
        model,
        onActivateLink: (openLink, {required fromPointer}) {
          model.session.setActive(model.data.id);
          openLink();
        },
      ),
    );

    await tester.pumpAndSettle();
    final cursor = find.byKey(const ValueKey('media-link-body-cursor'));
    expect(tester.widget<MouseRegion>(cursor).cursor, SystemMouseCursors.basic);
    await tester.tap(find.byType(MediaLinkCard), kind: PointerDeviceKind.mouse);
    expect(model.active, isTrue);
    expect(launcher.launched, isEmpty);
    await tester.tap(find.byType(MediaLinkCard), kind: PointerDeviceKind.mouse);
    expect(launcher.launched, [url], reason: 'a rapid second click reads the activated model state');
    await tester.pumpAndSettle();
    expect(tester.widget<MouseRegion>(cursor).cursor, SystemMouseCursors.click);
    await tester.tap(find.byType(MediaLinkCard), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(launcher.launched, [url, url]);
  });

  testWidgets('modified and source-changed link clicks never open', (tester) async {
    const url = 'https://example.com/articles/design';
    final launcher = installUrlLauncher();
    final model = await _pumpMedia(tester, url, width: 480);
    final card = find.byType(MediaLinkCard);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(card, kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(model.selected, isTrue);
    expect(model.active, isFalse);
    expect(launcher.launched, isEmpty);

    model.session.setSelection(const []);
    final click = await tester.startGesture(tester.getCenter(card), kind: PointerDeviceKind.mouse);
    await tester.pump();
    model.session.setMediaUrl(model.data.id, 'https://example.com/changed');
    await tester.pump();
    await click.up();
    await tester.pumpAndSettle();
    expect(model.active, isFalse);
    expect(launcher.launched, isEmpty);

    await tester.tap(card, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.active, isTrue);
    expect(launcher.launched, isEmpty);
    final activeClick = await tester.startGesture(tester.getCenter(card), kind: PointerDeviceKind.mouse);
    await tester.pump();
    model.session.setMediaUrl(model.data.id, 'https://example.com/changed-again');
    await tester.pump();
    await activeClick.up();
    await tester.pumpAndSettle();
    expect(model.active, isTrue);
    expect(launcher.launched, isEmpty);
  });

  testWidgets('link body drags while inactive, then activates and opens on separate clicks', (tester) async {
    const url = 'http://user:secret@example.com/articles/design?tracking=preserved#details';
    final launcher = installUrlLauncher();
    final model = await _pumpMedia(tester, url, width: 480);
    final card = find.byType(MediaLinkCard);
    final body = find.byKey(const ValueKey('media-link-body-cursor'));
    MouseCursor cursor() => tester.widget<MouseRegion>(body).cursor;
    expect(model.canvasSize, const Size(480, 80));
    expect(cursor(), SystemMouseCursors.basic);
    expect(find.byKey(const ValueKey('media-block-rotate-control')), findsNothing);
    final initialPosition = model.data.position;
    await tester.drag(card, const Offset(30, 20), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.data.position, initialPosition + const Offset(30, 20));
    expect(model.active, isFalse);

    await tester.tap(card, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.active, isTrue);
    expect(launcher.launched, isEmpty, reason: 'the first inactive click activates only');
    expect(cursor(), SystemMouseCursors.click);
    for (final control in ['media-url-field', 'media-resize-handle']) {
      expect(find.byKey(ValueKey(control)), findsOneWidget);
      expect(find.descendant(of: body, matching: find.byKey(ValueKey(control))), findsNothing);
    }

    await tester.tap(card, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(launcher.launched, [url]);
    expect(launcher.options.single.mode, PreferredLaunchMode.externalApplication);
    expect(model.active, isTrue);

    for (final leave in [
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      () => tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse),
    ]) {
      model.setActive(value: true);
      await tester.pumpAndSettle();
      await leave();
      await tester.pumpAndSettle();
      expect(model.active, isFalse);
      expect(cursor(), SystemMouseCursors.basic);
    }
  });

  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    testWidgets('${key.debugName} on a focused link card activates, then opens once despite key repeat', (
      tester,
    ) async {
      const url = 'https://example.com/articles/design';
      final launcher = installUrlLauncher();
      final model = await _pumpMedia(tester, url);
      Future<void> press() async {
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyRepeatEvent(key);
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
      }

      model.cardFocusNode.requestFocus();
      await tester.pump();
      await press();
      expect(model.active, isTrue);
      expect(launcher.launched, isEmpty);
      await press();
      expect(launcher.launched, [url]);
    });
  }

  testWidgets('semantics activation of a link card activates, then opens it', (tester) async {
    const url = 'https://example.com/articles/design';
    final launcher = installUrlLauncher();
    final model = await _pumpMedia(tester, url);
    final semantics = tester.ensureSemantics();
    final card = find.semantics.byLabel('Link card: example.com');
    tester.semantics.tap(card);
    await tester.pumpAndSettle();
    expect(model.active, isTrue);
    expect(launcher.launched, isEmpty);
    tester.semantics.tap(card);
    await tester.pumpAndSettle();
    expect(launcher.launched, [url]);
    semantics.dispose();
  });

  testWidgets('active link cards rotate and resize without opening', (tester) async {
    final launcher = installUrlLauncher();
    final model = await _pumpMedia(tester, 'https://example.com/articles/design')
      ..setActive(value: true);
    await tester.pumpAndSettle();
    final width = model.data.width;
    await tester.drag(
      find.byKey(const ValueKey('media-resize-handle')),
      const Offset(30, 20),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(model.data.width, greaterThan(width));
    expect(model.canvasSize.height / model.canvasSize.width, closeTo(80 / 480, 0.0001));

    await tester.drag(
      find.byKey(const ValueKey('media-block-rotate-control')),
      const Offset(0, 40),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    final rotation = model.rotation;
    expect(rotation, isNot(0));
    model.session.undo();
    expect(model.rotation, 0);
    model.session.redo();
    expect(model.rotation, rotation);
    expect(launcher.launched, isEmpty);
  });

  testWidgets('Open link uses the saved URL and reports launch failures', (tester) async {
    const url = 'https://example.com/articles/design';
    final launcher = installUrlLauncher();
    final model = await _pumpMedia(tester, url)
      ..setActive(value: true);
    await tester.pumpAndSettle();
    Future<void> open() async {
      await tester.tap(find.byKey(const ValueKey('media-open-link')));
      await tester.pumpAndSettle();
    }

    await open();
    expect(launcher.launched, [url]);
    expect(launcher.options.single.mode, PreferredLaunchMode.externalApplication);
    expect(find.text('Could not open link'), findsNothing);
    launcher.successful = false;
    await open();
    expect(find.text('Could not open link'), findsOneWidget);
    launcher.error = Exception('launcher unavailable');
    await open();
    expect(find.text('Could not open link'), findsNWidgets(2));
    expect(launcher.launched, [url, url, url]);
    expect(model.active, isTrue);
  });

  testWidgets('bare source edits stay raw while opening and undo use the resolved destination', (tester) async {
    const original = 'https://example.com/original';
    const rawSource = '  example.com/articles/design?source=field#details  ';
    final launcher = installUrlLauncher();
    final model = await _pumpMedia(tester, original);
    await tester.tap(find.byType(MediaLinkCard), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-url-field'))));
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), rawSource);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(model.data.url, rawSource);
    expect(model.controller.text, rawSource);
    expect(model.isLink, isTrue);
    expect(launcher.launched, isEmpty, reason: 'the first body click only activates');
    await tester.tap(find.byType(MediaLinkCard), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(launcher.launched, ['https://example.com/articles/design?source=field#details']);
    await tester.tap(find.byKey(const ValueKey('media-open-link')));
    await tester.pump();
    expect(launcher.launched, [
      'https://example.com/articles/design?source=field#details',
      'https://example.com/articles/design?source=field#details',
    ]);

    model.session.undo();
    await tester.pumpAndSettle();
    expect(model.data.url, original);
    model.session.redo();
    await tester.pumpAndSettle();
    expect(model.data.url, rawSource);
  });

  for (final source in ['', unusableMediaSource, 'attachments/11111111-1111-4111-8111-111111111111.png']) {
    testWidgets('inactive URL-only media with "$source" drags before editing', (tester) async {
      const position = Offset(120, 150);
      await pumpCanvas(
        tester,
        TestLibraryStore(mediaDocument(MediaElementData(id: 'media', position: position, width: 400, url: source))),
      );
      final model = mediaBlock(tester);
      final panel = find.byKey(const ValueKey('media-url-panel'));
      final selection = model.controller.selection;
      expect(model.active, isFalse);
      expect(model.focusNode.hasFocus, isFalse);
      expect(model.hasImage, isFalse);

      const delta = Offset(60, 30);
      await tester.drag(panel, delta, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(model.data.position, position + delta);
      expect(model.active, isFalse);
      expect(model.focusNode.hasFocus, isFalse);
      expect(model.controller.selection, selection);
      expect(model.data.url, source);
      expect(find.byKey(const ValueKey('media-block-handle')), findsNothing);

      final click = await tester.startGesture(tester.getCenter(panel), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(model.active, isFalse);
      expect(model.focusNode.hasFocus, isFalse);
      await click.moveBy(const Offset(1, 1));
      await click.up();
      await tester.pumpAndSettle();
      expect(model.active, isTrue);
      expect(model.focusNode.hasFocus, isTrue);
      expect(model.data.position, position + delta);
      expect(find.byKey(const ValueKey('media-block-handle')), findsOneWidget);
    });
  }

  testWidgets('inactive media picker opens on one click and cancellation preserves content', (tester) async {
    final model = await _pumpMedia(tester, unusableMediaSource);
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    final picker = Completer<List<String>?>();
    var pickerCalls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
      expect(call.method, 'openFile');
      pickerCalls++;
      return picker.future;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    final button = find.byKey(const ValueKey('media-device-picker'));
    await tester.drag(button, const Offset(60, 30), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(pickerCalls, 0);
    expect(model.active, isFalse);
    expect(model.focusNode.hasFocus, isFalse);

    await tester.tap(button, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(pickerCalls, 1);
    expect(model.active, isTrue);
    picker.complete(null);
    await tester.pumpAndSettle();
    expect(model.data.url, unusableMediaSource);
    expect(model.hasImage, isFalse);
  });

  testWidgets('URL-only media keeps its draft while moving the caret and selecting text', (tester) async {
    const url = 'https://example.com/image.png';
    await _cacheImage(url);
    final model = await _pumpMedia(tester, unusableMediaSource);
    final field = find.byKey(const ValueKey('media-url-field'));
    await tester.tap(find.byKey(const ValueKey('media-url-panel')), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final position = model.data.position;
    await tester.enterText(field, url);
    await tester.pump();

    final rect = tester.getRect(field);
    final click = await tester.startGesture(
      Offset(rect.left + 30, rect.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(model.focusNode.hasFocus, isTrue);
    expect(model.data.url, unusableMediaSource);
    expect(model.hasImage, isFalse);
    await click.moveBy(const Offset(80, 0));
    await tester.pump();
    await click.up();
    await tester.pump();
    expect(model.focusNode.hasFocus, isTrue);
    expect(model.controller.selection.isCollapsed, isFalse);
    expect(model.data.position, position);
    expect(model.controller.text, url);
    expect(model.data.url, unusableMediaSource);
    expect(model.hasImage, isFalse);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(model.data.url, url);
    expect(model.hasImage, isTrue);
  });

  testWidgets('loaded media path accepts mouse editing and Escape', (tester) async {
    const url = 'https://example.com/image.png';
    const editedUrl = 'https://example.com/edited.png';
    await _cacheImage(url);
    await _cacheImage(editedUrl);
    final model = await _pumpMedia(tester, url);
    await tester.tap(find.byKey(const ValueKey('media-image')), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('media-url-field'));
    final fieldRect = tester.getRect(field);
    final click = await tester.startGesture(
      Offset(fieldRect.left + 100, fieldRect.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(model.active, isTrue);
    await click.up();
    await tester.pump();
    expect(model.focusNode.hasFocus, isTrue);
    final selection = model.controller.selection;
    expect(selection.isCollapsed, isTrue);
    expect(selection.isValid, isTrue);

    await tester.tapAt(
      Offset(fieldRect.left + 20, fieldRect.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(model.focusNode.hasFocus, isTrue);
    expect(model.controller.selection.baseOffset, lessThan(selection.baseOffset));
    tester.testTextInput.enterText(editedUrl);
    await tester.pump();
    expect(model.data.url, url);
    model.setSelected(value: true);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(model.focusNode.hasFocus, isFalse);
    expect(model.data.url, editedUrl);
    expect(model.active, isFalse);
    expect(model.selected, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('media-url-field')), findsNothing);
  });

  for (final exit in ['Enter', 'mouse outside', 'focus loss']) {
    testWidgets('loaded media keeps its image while drafting until $exit', (tester) async {
      const url = 'https://example.com/image.png';
      const editedUrl = 'https://example.com/edited.png';
      await _cacheImage(url);
      await _cacheImage(editedUrl);
      final store = TestLibraryStore(
        mediaDocument(_media(url)),
      );
      await pumpCanvas(tester, store);
      final model = mediaBlock(tester);
      final image = model.image;
      final size = model.canvasSize;
      var changes = 0;
      model.session.documentChanges.addListener(() => changes++);
      await tester.tap(find.byKey(const ValueKey('media-image')), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('media-url-field'));
      await clickAt(tester, tester.getCenter(field));

      for (final draft in ['', 'incomplete path', editedUrl]) {
        await tester.enterText(field, draft);
        await tester.pump();
        expect(model.controller.text, draft);
        expect(model.data.url, url);
        expect(model.image, same(image));
        expect(model.canvasSize, size);
        expect(find.byKey(const ValueKey('media-image')), findsOneWidget);
        expect(changes, 0);
      }

      switch (exit) {
        case 'Enter':
          await tester.testTextInput.receiveAction(TextInputAction.done);
        case 'mouse outside':
          await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
        case 'focus loss':
          model.focusNode.unfocus();
      }
      await tester.pumpAndSettle();
      expect(model.data.url, editedUrl);
      expect(model.image, const NetworkImage(editedUrl));
      expect(model.hasImage, isTrue);
      expect(changes, 2, reason: 'the edit, then its measured shape');
      expect(model.data.aspectRatio, 2);
      model.commitUrl();
      expect(changes, 2);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect((store.persisted!.elements.single as MediaElementData).url, editedUrl);
      // Losing focus keeps the field open, where Undo belongs to its text.
      if (exit == 'focus loss') await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pressCommand(tester, LogicalKeyboardKey.keyZ);
      expect(model.data.url, url);
    });
  }

  testWidgets('submitting an empty media source keeps the URL panel available', (tester) async {
    const url = 'https://example.com/image.png';
    await _cacheImage(url);
    final model = await _pumpMedia(tester, url);
    await tester.tap(find.byKey(const ValueKey('media-image')), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-url-field'))));
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(model.data.url, '');
    expect(model.hasImage, isFalse);
    expect(find.byKey(const ValueKey('media-url-field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restoring media clears a draft before focus loss can apply it', (tester) async {
    const url = 'https://example.com/image.png';
    await _cacheImage(url);
    final model = await _pumpMedia(tester, url);
    final image = model.image;
    await tester.tap(find.byKey(const ValueKey('media-image')), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-url-field'))));
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), 'unfinished');
    model.session
      ..setBackground(CanvasBackgroundKind.dotGrid)
      ..finishOperation()
      ..undo();
    model.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(model.controller.text, url);
    expect(model.data.url, url);
    expect(model.image, same(image));
  });

  testWidgets('device images are stored and rendered from memory', (
    tester,
  ) async {
    final attachments = TestAttachmentStore();
    await pumpCanvas(
      tester,
      TestLibraryStore(mediaDocument()),
      attachmentStore: attachments,
    );

    await tester.tap(find.byKey(const ValueKey('toolbar-media')));
    await tester.pump();
    await tester.tapAt(const Offset(120, 180), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();

    final model = mediaBlock(tester);
    final controller = canvasController(tester);
    final urlPanelSize = controller.getInfo(model.data.id).childSize;
    final bytes = onePixelPngBytes;
    await tester.runAsync(() => model.setDeviceImage(bytes, 'PNG', canvasDirectory: model.canvasDirectory));
    await tester.pumpAndSettle();

    expect(model.data.url, matches(attachmentPathPattern));
    expect(isImageMediaSource(model.data.url), isTrue);
    expect(attachments.files, {model.data.url: bytes});
    expect(model.image, isA<MemoryImage>());
    expect(model.canvasSize, const Size.square(mediaNodeDefaultWidth));
    expect(controller.getInfo(model.data.id).childSize, model.canvasSize);
    expect(controller.getInfo(model.data.id).childSize, isNot(urlPanelSize));
    model.rotate(math.pi / 4);
    expect(controller.getInfo(model.data.id).rotation, model.rotation);
    expect(controller.getInfo(model.data.id).childSize, model.canvasSize);
    await tester.pump();
    expect(find.byKey(const ValueKey('media-image')), findsOneWidget);
    expect(model.active, isTrue);
  });

  testWidgets('media left with Enter leaves paste to the canvas', (
    tester,
  ) async {
    final attachments = TestAttachmentStore();
    await pumpCanvas(
      tester,
      TestLibraryStore(mediaDocument()),
      attachmentStore: attachments,
      readClipboard: () async => (
        text: null,
        image: (name: null, bytes: onePixelPngBytes, extension: 'png'),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('toolbar-media')));
    await tester.pump();
    await tester.tapAt(const Offset(120, 180), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final model = mediaBlock(tester);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(model.active, isTrue);
    expect(model.focusNode.hasFocus, isFalse);

    // Image decoding needs real time, so start the paste outside fake async.
    await tester.runAsync(() => pressCommand(tester, LogicalKeyboardKey.keyV));
    await pumpUntil(tester, () => find.byType(MediaElementView).evaluate().length == 2);
  });

  testWidgets('image drags while inactive, activates on click, and hides its controls on click-away', (tester) async {
    const url = 'https://example.com/image.png';
    final launcher = installUrlLauncher();
    await _cacheImage(url);
    final model = await _pumpMedia(tester, url);
    final image = find.byKey(const ValueKey('media-image'));
    final field = find.byKey(const ValueKey('media-url-field'));
    final resizeHandle = find.byKey(const ValueKey('media-resize-handle'));
    expect(model.canvasSize, const Size(400, 200));

    final position = model.data.position;
    await tester.drag(image, const Offset(30, 20), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.data.position, position + const Offset(30, 20));
    expect(model.active, isFalse);
    expect(field, findsNothing);
    expect(find.byKey(const ValueKey('media-block-handle')), findsNothing);

    await tester.tap(image, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.active, isTrue);
    expect(launcher.launched, isEmpty, reason: 'image clicks only activate');
    expect(model.selected, isFalse);
    expect(field, findsOneWidget);
    expect(resizeHandle, findsOneWidget);
    for (final control in ['handle', 'rotate-control', 'delete-control']) {
      expect(find.byKey(ValueKey('media-block-$control')), findsOneWidget);
    }

    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.active, isFalse);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(resizeHandle, findsNothing);
  });

  testWidgets('image URL panel stays centered below the image at every zoom and widens with it', (tester) async {
    const url = 'https://example.com/image.png';
    await _cacheImage(url);
    final model = await _pumpMedia(tester, url)
      ..setActive(value: true);
    await tester.pumpAndSettle();
    final canvas = canvasController(tester);
    for (final zoom in [1.0, 2.0]) {
      canvas.updateScalebyDelta(zoom - canvas.scale, focalPoint: Offset.zero);
      await tester.pump();
      final image = _transformedRect(tester, find.byKey(const ValueKey('media-image')));
      final panel = _transformedRect(tester, find.byKey(const ValueKey('media-url-panel')));
      expect(image.width, 400 * zoom);
      expect(panel.width, mediaUrlPanelMinimumWidth * zoom);
      expect(panel.center.dx, image.center.dx);
      expect(panel.top, greaterThan(image.bottom));
    }

    model.session.resizeMedia('media', const Offset(100, 50), 2);
    await tester.pumpAndSettle();
    expect(model.data.width, greaterThan(mediaUrlPanelMinimumWidth));
    expect(tester.getSize(find.byKey(const ValueKey('media-url-panel'))).width, model.data.width);
  });

  testWidgets('active image resizes to its ratio, rotates around its center, moves and persists', (tester) async {
    const url = 'https://example.com/image.png';
    await _cacheImage(url);
    final store = TestLibraryStore(mediaDocument(_media(url)));
    await pumpCanvas(tester, store);
    final model = mediaBlock(tester)..setActive(value: true);
    await tester.pumpAndSettle();

    final resize = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('media-resize-handle'))),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; i++) {
      await resize.moveBy(const Offset(10, 5));
      await tester.pump();
    }
    await resize.up();
    expect(model.data.width, closeTo(500, 0.01));
    expect(model.canvasSize.height, closeTo(250, 0.01));

    final rotate = find.byKey(const ValueKey('media-block-rotate-control'));
    final center = tester.getCenter(find.byKey(const ValueKey('media-image')));
    final controlOffset = tester.getCenter(rotate) - center;
    await tester.drag(rotate, const Offset(0, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.rotation, isNot(0));
    Offset rotated(Offset value) {
      final (cosine, sine) = (math.cos(model.rotation), math.sin(model.rotation));
      return Offset(value.dx * cosine - value.dy * sine, value.dx * sine + value.dy * cosine);
    }

    expect((tester.getCenter(rotate) - center - rotated(controlOffset)).distance, lessThan(1));

    await tester.drag(
      find.byKey(const ValueKey('media-resize-handle')),
      rotated(const Offset(50, 25)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(model.data.width, closeTo(550, 0.01));

    final position = model.data.position;
    await tester.drag(
      find.byKey(const ValueKey('media-image')),
      const Offset(30, 20),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect((model.data.position - position - const Offset(30, 20)).distance, lessThan(0.01));

    model.setActive(value: false);
    await pumpPastSave(tester);
    expect(store.persisted!.elements, [model.data]);
  });

  for (final style in SurfaceStyle.values) {
    testWidgets('floating ${style.name} media URL editor scales without fading', (tester) async {
      const url = 'https://example.com/image.png';
      await _cacheImage(url);
      await _pumpMedia(tester, url, surfaceStyle: style);
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('media-url-panel'));
      final scale = find.ancestor(of: panel, matching: find.byType(ScaleTransition));
      final fades = find.ancestor(of: panel, matching: find.byType(FadeTransition));
      final filter = find.descendant(of: panel, matching: find.byType(BackdropFilter));

      expect(panel, findsNothing);
      await tester.tap(find.byKey(const ValueKey('media-image')), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(tester.widget<ScaleTransition>(scale).scale.value, lessThan(1));
      expect(tester.widgetList<FadeTransition>(fades).every((fade) => fade.opacity.value == 1), isTrue);
      if (style == SurfaceStyle.glass) {
        expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
      } else {
        expect(filter, findsNothing);
      }
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.widget<ScaleTransition>(scale).scale.value, lessThan(1));
      expect(tester.widgetList<FadeTransition>(fades).every((fade) => fade.opacity.value == 1), isTrue);
      if (style == SurfaceStyle.glass) expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
    });
  }
}

/// Bounds on screen, including the canvas zoom.
Rect _transformedRect(WidgetTester tester, Finder finder) =>
    Rect.fromPoints(tester.getTopLeft(finder), tester.getBottomRight(finder));

MediaElementData _media(String url, {double width = 400}) =>
    MediaElementData(id: 'media', position: const Offset(120, 150), width: width, url: url);

/// Opens a canvas holding one inactive media block and returns that block.
Future<MediaResources> _pumpMedia(
  WidgetTester tester,
  String url, {
  double width = 400,
  SurfaceStyle surfaceStyle = SurfaceStyle.solid,
}) async {
  await pumpCanvas(
    tester,
    TestLibraryStore(mediaDocument(_media(url, width: width))),
    surfaceStyle: surfaceStyle,
  );
  return mediaBlock(tester);
}

/// Mounts one media block without a canvas. Link clicks do nothing by default.
Widget _mediaView(
  MediaResources model, {
  void Function(VoidCallback openLink, {required bool fromPointer})? onActivateLink,
}) => provideEditor(
  session: model.session,
  child: MaterialApp(
    theme: starlessLightThemeData,
    home: Scaffold(
      body: MediaElementView(
        resources: model,
        data: model.data,
        selected: false,
        showControls: false,
        onMove: (_) {},
        onActivate: () => model.session.setActive(model.data.id),
        onEditUrl: () {},
        onActivateLink: onActivateLink ?? (_, {required fromPointer}) {},
      ),
    ),
  ),
);

Future<ui.Image> _image() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 200, 100),
    Paint()..color = Colors.black,
  );
  return recorder.endRecording().toImage(200, 100);
}

Future<void> _cacheImage(String url) async {
  final image = await _image();
  PaintingBinding.instance.imageCache.putIfAbsent(
    NetworkImage(url),
    () => OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: image)),
    ),
  );
}

class _LoopingCodec implements ui.Codec {
  _LoopingCodec(this.image);

  final ui.Image image;
  int frames = 0;

  @override
  int get frameCount => 2;

  @override
  int get repetitionCount => -1;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    frames++;
    return _Frame(image.clone());
  }

  @override
  void dispose() {}
}

class _Frame implements ui.FrameInfo {
  _Frame(this.image);

  @override
  final ui.Image image;

  @override
  Duration get duration => const Duration(milliseconds: 100);
}

class _DelayedAttachment extends TestAttachmentStore {
  final bytes = Completer<Uint8List>();

  @override
  Future<Uint8List> read(String path) => bytes.future;
}
