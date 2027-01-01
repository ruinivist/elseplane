// Verifies text editing, Markdown rendering, resources, and interaction.

import 'dart:math' as math;

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/elements/markdown/text_markdown_field.dart';
import 'package:elseplane/canvas/elements/markdown/text_markdown_preview.dart';
import 'package:elseplane/canvas/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/view/element_transform_controls.dart';
import 'package:elseplane/canvas/widgets/canvas_color_control.dart';
import 'package:elseplane/canvas/widgets/canvas_colors.dart';
import 'package:elseplane/canvas/widgets/tool_options.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts_lite.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../test_helpers.dart';

void main() {
  setUp(() => GoogleFontsLite.config.allowRuntimeFetching = false);
  tearDown(() => GoogleFontsLite.config.allowRuntimeFetching = true);

  testWidgets('renderer owns initial and live rotation with rotated pointer targets', (tester) async {
    await pumpCanvas(tester, TestLibraryStore(_rendererDocument(rotation: math.pi / 2)));
    final model = textBlock(tester);
    final controller = canvasController(tester);
    expect(controller.getInfo(model.data.id).rotation, math.pi / 2);
    expect(controller.getInfo(model.data.id).gsPosition, model.canvasPosition);

    // The rotated left end lies above the unrotated layout rectangle.
    await tester.tapAt(const Offset(320, 190), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.showControls, isTrue);
    expect(model.editing, isTrue);
    expect(model.canvasSize, const Size(240, 80));
    expect(find.byKey(const ValueKey('text-block-handle')).hitTestable(), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(model.editing, isFalse);
    expect(model.canvasSize, const Size(240, 80));

    model.rotate(math.pi);
    expect(controller.getInfo(model.data.id).rotation, math.pi);
    await tester.pump();
    controller.updateScalebyDelta(-0.25, focalPoint: Offset.zero);
    await tester.pump();
    final before = model.canvasPosition;
    await tester.drag(
      find.byKey(const ValueKey('text-block-handle')),
      const Offset(30, 15),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(model.canvasPosition, before + const Offset(40, 20));
    expect(controller.getInfo(model.data.id).gsPosition, model.canvasPosition);
    expect(controller.childOrder, ['renderer-text']);
    await tester.pumpAndSettle();
  });

  testWidgets('text places one focused source editor', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final editor = find.byKey(const ValueKey('text-markdown-editor'));

    expect(find.byType(TextField), findsOneWidget);
    expect(model.showControls, isTrue);
    expect(model.editing, isTrue);
    expect(find.byType(ElementTransformControls), findsOneWidget);
    expect(
      find.byKey(const ValueKey('text-settings-panel')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('text-block-rotate-control')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('text-block-delete-control')),
      findsOneWidget,
    );
    expect(model.field.focusNode.hasFocus, isTrue);
    await tester.enterText(editor, 'focused typing');
    await tester.pump();
    expect(model.data.markdown, 'focused typing');
    expect(
      tester.getTopLeft(editor),
      const Offset(120, 200),
    );
    expect(find.byKey(const ValueKey('text-block-handle')), findsOneWidget);
    expect(
      tester.getCenter(find.byKey(const ValueKey('text-block-handle'))).dx,
      lessThan(tester.getTopLeft(editor).dx),
    );
    expect(
      find.byKey(const ValueKey('text-block-resize-handle')),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(model.field.focusNode.hasFocus, isFalse);
    expect(find.byType(TextField), findsNothing);
    expect(model.selected, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(model.field.focusNode.hasFocus, isFalse);
    expect(model.showControls, isFalse);
    expect(model.selected, isFalse);
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('text-block-handle')).hitTestable(),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('text-block-resize-handle')).hitTestable(),
      findsNothing,
    );
    expect(find.byType(ElementTransformControls), findsOneWidget);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('text-block-resize-handle')),
      findsNothing,
    );
    expect(find.byType(ElementTransformControls), findsNothing);
  });

  testWidgets('font size applies while typing and shows in the preview afterwards', (tester) async {
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final source = find.byKey(const ValueKey('text-markdown-editor'));
    final model = textBlock(tester);
    await tester.enterText(source, '# Heading\nBody');
    await tester.pump();
    expect(model.editing, isTrue);
    expect(model.field.focusNode.hasFocus, isTrue);

    final trigger = _selectTrigger('text-font-size-select');
    await tester.tap(trigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, '24'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.field.focusNode.hasFocus, isTrue);
    expect(tester.widget<TextField>(source).style!.fontSize, 24);
    expect(model.data.style.fontSize, 24);
    expect(model.data.markdown, '# Heading\nBody');
    model.session.endTyping();
    await tester.pumpAndSettle();
    final preview = tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!;
    expect(preview.p!.fontSize, 24);
    expect(preview.h1!.fontSize, greaterThan(24));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('outline membership undoes without undoing typing', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final source = find.byKey(const ValueKey('text-markdown-editor'));
    await tester.enterText(source, '# Heading\nBody');
    await tester.pump();
    expect(model.editing, isTrue);

    final toggle = find.text('Outline item');
    await tester.ensureVisible(toggle);
    await tester.tap(toggle, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.session.isElementInOutline(model.data.id), isTrue);

    model.session.undo();
    await tester.pumpAndSettle();
    expect(model.session.isElementInOutline(model.data.id), isFalse);
    expect(model.data.markdown, '# Heading\nBody');
  });

  for (final label in [false, true]) {
    final name = label ? 'a shape label' : 'a Text';

    testWidgets('formatting shortcuts in $name wrap selections and retain direction', (tester) async {
      final field = await _pumpField(tester, 'abcdef', label: label);
      await _open(tester, field);
      for (final (key, text, base, extent) in [
        (LogicalKeyboardKey.keyB, 'ab**cde**f', 7, 4),
        (LogicalKeyboardKey.keyI, 'ab*cde*f', 6, 3),
      ]) {
        field.controller
          ..text = 'abcdef'
          ..selection = const TextSelection(baseOffset: 5, extentOffset: 2, isDirectional: true);
        await pressCommand(tester, key);
        expect(field.controller.text, text);
        expect(
          field.controller.selection,
          TextSelection(baseOffset: base, extentOffset: extent, isDirectional: true),
        );
      }
    });

    testWidgets('an image pasted into $name is imported, shown and kept with the canvas', (tester) async {
      final store = TestAttachmentStore();
      final field = await _pumpField(tester, '', label: label, attachmentStore: store);
      await _open(tester, field);
      await tester.runAsync(() => field.insertPastedImage(onePixelPngBytes, 'png'));
      await clickAt(tester, const Offset(30, 540));
      expect(store.files.values, [onePixelPngBytes]);
      expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
      expect(canvasAttachmentPaths(canvasSession(tester).document.elements), store.files.keys.toSet());
    });

    testWidgets('typing in $name goes on while a pasted image is saved', (tester) async {
      final store = TestAttachmentStore();
      final field = await _pumpField(tester, '', label: label, attachmentStore: store);
      await _open(tester, field);
      final original = canvasSession(tester).document.elements;
      await tester.enterText(find.byType(EditableText), 'one');
      late PausedCall write;
      late Future<void> paste;
      await tester.runAsync(() async {
        write = store.pauseNextWrite();
        paste = field.insertPastedImage(onePixelPngBytes, 'png');
        await write.started.future;
      });
      await tester.enterText(find.byType(EditableText), 'one two ');
      await tester.runAsync(() async {
        write.release.complete();
        await paste;
      });
      await tester.pump();
      expect(field.controller.text, 'one two ![pasted image](${store.files.keys.single})');
      expect(field.resources.editing, isTrue);
      final session = canvasSession(tester)..endTyping();
      expect(canvasAttachmentPaths(session.document.elements), store.files.keys.toSet());
      session.undo();
      expect(session.document.elements, original, reason: 'the image joins the typing in one undo step');
      await pumpPastSave(tester);
    });

    testWidgets('a link in $name opens and selects without typing', (tester) async {
      final launcher = installUrlLauncher();
      final field = await _pumpField(
        tester,
        '[safe](example.com) [unsafe](javascript:alert(1))',
        label: label,
      );
      final links = find.byWidgetPredicate(
        (widget) => widget is Text && widget.textSpan?.toPlainText() == 'safe unsafe',
      );
      Offset linkPoint(int start, int end) => tester
          .renderObject<RenderParagraph>(links)
          .localToGlobal(
            tester
                .renderObject<RenderParagraph>(links)
                .getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: end))
                .single
                .toRect()
                .center,
          );

      for (final (start, end) in [(0, 4), (5, 11)]) {
        canvasSession(tester).setSelection([]);
        await tester.tapAt(linkPoint(start, end), kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(launcher.launched, ['https://example.com']);
        expect(launcher.options.single.mode, PreferredLaunchMode.externalApplication);
        expect(field.resources.selected, isTrue);
        expect(field.resources.editing, isFalse);
      }
      expect(find.text('Could not open link'), findsOneWidget);
    });
  }

  testWidgets('text formatting shortcuts use Cmd on macOS', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200), platform: TargetPlatform.macOS);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'abcdef');
    model.field.controller.selection = const TextSelection(baseOffset: 5, extentOffset: 2, isDirectional: true);
    await pressCommand(tester, LogicalKeyboardKey.keyI, platform: TargetPlatform.macOS);

    expect(model.data.markdown, 'ab*cde*f');
    expect(model.field.controller.selection.baseOffset, 6);
    expect(model.field.controller.selection.extentOffset, 3);
    expect(model.field.controller.selection.isDirectional, isTrue);
  });

  testWidgets('text formatting ignores missing selections and active composition', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200), platform: TargetPlatform.linux);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'hello');

    await pressCommand(tester, LogicalKeyboardKey.keyB);
    expect(model.field.controller.text, 'hello');

    for (final composing in [const TextRange(start: 0, end: 5), const TextRange.collapsed(2)]) {
      model.field.controller.value = model.field.controller.value.copyWith(
        selection: const TextSelection(baseOffset: 0, extentOffset: 5),
        composing: composing,
      );
      await pressCommand(tester, LogicalKeyboardKey.keyB);
      expect(model.field.controller.text, 'hello');
      expect(model.field.controller.value.composing, composing);
    }
  });

  testWidgets('text undo stays local while focused and returns to canvas history', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200), platform: TargetPlatform.linux);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'hello');
    await tester.pump(const Duration(milliseconds: 600));
    model.field.controller.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await pressCommand(tester, LogicalKeyboardKey.keyB);
    await tester.pump(const Duration(milliseconds: 600));
    expect(model.data.markdown, '**hello**');

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.field.controller.text, 'hello');
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.field.controller.text, isEmpty);
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(model.field.controller.text, 'hello');
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(model.field.controller.text, '**hello**');

    await tester.tapAt(const Offset(30, 540), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.editing, isFalse);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.data.markdown, isEmpty);
    expect(model.editing, isFalse);
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(model.data.markdown, '**hello**');
    expect(model.editing, isFalse);
  });

  testWidgets('native Delete removes the selected text and keeps every block', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    await placeCodeBlock(tester, const Offset(300, 200));
    final text = await _placeTextBlock(tester, const Offset(120, 200));
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'native text');
    text.field.controller.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(text.field.controller.text, 'text');
    expect(text.data.markdown, 'text');
    expect(find.byType(TextElementView), findsOneWidget);
    expect(find.byType(CodeElementView), findsOneWidget);
    // Let the code editor's caret timer finish.
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('text blocks move from their handle', (tester) async {
    await _addTextBlock(tester, const Offset(120, 200));

    final block = find.byType(TextElementView);
    final handle = find.byKey(const ValueKey('text-block-handle'));
    final model = textBlock(tester);
    final originalTopLeft = tester.getTopLeft(block);
    final originalWidth = model.data.size.width;
    const delta = Offset(80, 60);

    await tester.drag(handle, delta, kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(tester.getTopLeft(block), originalTopLeft + delta);
    expect(model.data.position, const Offset(200, 260));
    expect(model.data.size.width, originalWidth);
    expect(model.editing, isFalse);

    expect(find.byKey(const ValueKey('text-block-handle')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('text-block-resize-handle')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
    expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);
  });

  testWidgets('dragging text moves and selects it without typing when zoomed', (
    tester,
  ) async {
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final canvas = canvasController(tester)..updateScalebyDelta(1, focalPoint: Offset.zero);
    await tester.pump();

    final model = textBlock(tester);
    final originalPosition = model.data.position;
    const delta = Offset(80, 60);

    final gesture = await tester.startGesture(
      tester.getTopLeft(
            find.byKey(const ValueKey('text-markdown-preview-surface')),
          ) +
          const Offset(32, 32),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(delta);
    await tester.pump();

    expect(canvas.scale, 2);
    expect(model.data.position, originalPosition + delta / 2);
    expect(model.selected, isTrue);
    expect(model.field.focusNode.hasFocus, isFalse);
    expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);

    await gesture.up();
    await tester.pump();

    expect(model.editing, isFalse);
    expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);
  });

  testWidgets('rotated preview movement stays in screen coordinates', (
    tester,
  ) async {
    final model = await _addTextBlock(tester, const Offset(120, 200))
      ..rotate(math.pi / 2);
    await tester.pump();
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final originalPosition = model.data.position;
    const delta = Offset(40, 0);
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey('text-markdown-preview-surface')),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(delta);
    await tester.pump();

    expect(model.data.position, originalPosition + delta);
    expect(model.editing, isFalse);

    await gesture.up();
    await tester.pump();
  });

  testWidgets(
    'text blocks rotate without clamping and keep controls coherent',
    (
      tester,
    ) async {
      await _addTextBlock(tester, const Offset(120, 200));

      final block = find.byType(TextElementView);
      final model = textBlock(tester);
      final rotate = find.byKey(const ValueKey('text-block-rotate-control'));
      final center = tester.getCenter(block);
      final start = tester.getCenter(rotate);
      final radius = (start - center).distance;
      final startAngle = math.atan2(
        start.dy - center.dy,
        start.dx - center.dx,
      );
      final controlOffset = start - center;
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );

      for (var step = 1; step <= 3; step++) {
        await gesture.moveTo(
          center + Offset.fromDirection(startAngle + step * math.pi / 2, radius),
        );
        await tester.pump();
        if (step == 2) {
          expect(model.data.rotation.abs(), closeTo(math.pi, 0.01));
          final rotatedControl = tester.getCenter(rotate);
          expect(rotatedControl.dx, closeTo((center - controlOffset).dx, 1));
          expect(rotatedControl.dy, closeTo((center - controlOffset).dy, 1));
        }
      }
      await gesture.up();
      await tester.pump();

      expect(model.data.rotation.abs(), closeTo(math.pi * 1.5, 0.01));
      expect(model.editing, isFalse);
      expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);
    },
  );

  testWidgets(
    'text resizing clamps and scrolls overflow',
    (tester) async {
      await _addTextBlock(
        tester,
        const Offset(120, 200),
        platform: TargetPlatform.linux,
      );
      final block = find.byType(TextElementView);
      final model = textBlock(tester);
      final scrollbars = find.descendant(
        of: block,
        matching: find.byType(Scrollbar),
      );
      final position = model.data.position;
      final style = model.data.style;
      final originalHeight = tester.getSize(block).height;
      const source =
          'word word word word word word word word word word word word word '
          'word word word word word word word';

      await tester.enterText(
        find.byKey(const ValueKey('text-markdown-editor')),
        source,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      final originalWidth = model.data.size.width;
      expect(model.data.size.height, textNodeDefaultSize.height);
      expect(scrollbars, findsOneWidget);
      final resizeHandle = find.byKey(
        const ValueKey('text-block-resize-handle'),
      );

      await tester.drag(resizeHandle, const Offset(80, 40), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(model.data.size, Size(originalWidth + 80, originalHeight + 40));
      expect(tester.getSize(block).width, originalWidth + 80);
      expect(tester.getSize(block).height, originalHeight + 40);
      expect(model.data.position, position);
      expect(model.data.markdown, source);
      expect(model.data.style, same(style));

      await tester.drag(resizeHandle, const Offset(-1000, -1000), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(model.data.size, const Size(textNodeMinimumWidth, textNodeMinimumHeight));
      expect(tester.getSize(block).height, textNodeMinimumHeight);
      expect(model.field.scrollController.position.maxScrollExtent, greaterThan(0));
      expect(model.editing, isFalse);
      expect(model.showControls, isTrue);
      expect(scrollbars, findsOneWidget);
      expect(
        tester.widget<Scrollbar>(scrollbars).thumbVisibility,
        isTrue,
      );
      expect(model.data.position, position);
      expect(model.data.markdown, source);
      expect(model.data.style, same(style));

      await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(tester.getSize(block).height, textNodeMinimumHeight);
      expect(model.field.scrollController.position.maxScrollExtent, greaterThan(0));
      expect(model.editing, isFalse);
      expect(scrollbars, findsOneWidget);

      final canvas = canvasController(tester);
      final canvasOffset = canvas.offset;
      final scroll = model.field.scrollController;
      scroll.jumpTo(scroll.position.minScrollExtent);
      await tester.pump();
      final preview = find.byKey(const ValueKey('text-markdown-preview-surface'));
      Future<void> wheel(double dy) async {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(preview),
            scrollDelta: Offset(0, dy),
          ),
        );
        await tester.pumpAndSettle();
      }

      await wheel(20);
      expect(scroll.offset, greaterThan(scroll.position.minScrollExtent));
      expect(canvas.offset, canvasOffset);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      await wheel(20);
      expect(scroll.offset, scroll.position.maxScrollExtent);
      expect(canvas.offset, canvasOffset + const Offset(0, 20));

      await tester.tap(preview, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(model.editing, isTrue);
      expect(tester.getSize(block), const Size(textNodeMinimumWidth, textNodeMinimumHeight));
      expect(model.field.scrollController.position.maxScrollExtent, greaterThan(0));
    },
  );

  testWidgets('text resizing converts screen delta at canvas scale', (
    tester,
  ) async {
    final model = await _addTextBlock(tester, const Offset(120, 200));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    final canvas = canvasController(tester)..updateScalebyDelta(1);
    await tester.pump();

    final originalSize = tester.getSize(find.byType(TextElementView));
    final child = canvas.widgetsWithScreenPositions().single;
    final blockSize = tester.getSize(find.byType(TextElementView));
    final handleSize = tester.getSize(
      find.byKey(const ValueKey('text-block-resize-handle')),
    );
    final handlePosition =
        child.ssPosition +
        Offset(
          (model.data.size.width - handleSize.width / 2) * canvas.scale,
          (blockSize.height - handleSize.height / 2) * canvas.scale,
        );
    await tester.dragFrom(handlePosition, const Offset(80, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(canvas.scale, 2);
    expect(model.data.size, Size(originalSize.width + 40, originalSize.height + 20));
  });

  testWidgets('text source survives preview edit cycles', (tester) async {
    await _addTextBlock(tester, const Offset(120, 200));
    const source = '**exact** _source_\n\n- [x] task';

    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      source,
    );
    final model = textBlock(tester);
    expect(model.data.markdown, source);

    await tester.tapAt(const Offset(30, 540), kind: PointerDeviceKind.mouse);
    await tester.pump();
    final preview = tester.widget<MarkdownBody>(
      find.byKey(const ValueKey('text-markdown-preview')),
    );
    expect(preview.data, source);

    await tester.tap(
      find.byKey(const ValueKey('text-markdown-preview-surface')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.pumpAndSettle();
    expect(model.field.focusNode.hasFocus, isTrue);
    expect(model.editing, isTrue);
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsOneWidget);
    expect(find.byKey(const ValueKey('text-block-handle')), findsOneWidget);
    expect(find.byType(ElementTransformControls), findsOneWidget);
    expect(model.field.controller.text, source);
    expect(model.data.markdown, source);

    const editedSource = '$source\n\nedited';
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      editedSource,
    );
    await tester.pump();
    expect(model.data.markdown, editedSource);

    await tester.tapAt(const Offset(30, 540), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(
      tester
          .widget<MarkdownBody>(
            find.byKey(const ValueKey('text-markdown-preview')),
          )
          .data,
      editedSource,
    );
  });

  testWidgets('text preview passes GFM, LaTeX, and semantic styles', (
    tester,
  ) async {
    await _addTextBlock(tester, const Offset(120, 200));
    const source = r'''
# Heading

**bold** and _italic_.

- [x] done

| A | B |
| - | - |
| 1 | 2 |

Inline $x^2$ and \(y_1\).

$$
a^2 + b^2 = c^2
$$

\[
x+y
\]''';

    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      source,
    );
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(find.text('Heading', findRichText: true), findsOneWidget);
    expect(find.byIcon(LucideIcons.squareCheck), findsOneWidget);
    final equations = tester.widgetList<Math>(find.byType(Math)).toList();
    expect(equations.map((equation) => equation.mathStyle), [
      MathStyle.text,
      MathStyle.text,
      MathStyle.display,
      MathStyle.display,
    ]);
    expect(equations.every((equation) => equation.parseError == null), isTrue);

    final preview = tester.widget<MarkdownBody>(
      find.byKey(const ValueKey('text-markdown-preview')),
    );
    expect(preview.data, source);
  });

  testWidgets('Markdown follows the theme until a custom color overrides every role', (tester) async {
    const custom = ExactColor(0x80ABCDEF);
    for (final theme in [
      buildThemeData(starlessLight),
      buildThemeData(starlessDark),
    ]) {
      final colors = theme.extension<BTheme>()!.colors;
      for (final (color, heading, body) in [
        (null, colors.strong, colors.text),
        (custom, custom.color, custom.color),
      ]) {
        final style = TextNodeStyle(fontFamily: defaultFontFamily, color: color);
        await _pumpPreview(tester, '# Heading\nBody\n\n\$x^2\$', style: style, theme: theme);
        await tester.pumpAndSettle();
        final styles = tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!;
        expect(styles.h1!.color, heading);
        expect(styles.p!.color, body);
        expect(tester.widget<Math>(find.byType(Math)).textStyle!.color, body);
      }
    }
  });

  testWidgets('Markdown highlights known code languages and leaves other blocks plain', (tester) async {
    const highlighted = {
      'python': 'class Greeter:\n    def greet(self):\n        return "hello"',
      'py': 'return "alias"',
      'c#': 'public class Greeter {}',
      'zsh': 'if true; then echo ok; fi',
      'js': 'class Person {}\nconst value = `size \${7}`;',
      'ts': 'const value: number = 42;',
      'PYTHON': 'return "uppercase"',
    };
    const plain = {
      '': 'def unlabeled(): pass',
      'unknown': 'def unknown(): pass',
      'text': 'def plain(): pass',
    };
    final source = [
      for (final entry in {...highlighted, ...plain}.entries) '```${entry.key}\n${entry.value}\n```',
      '`inline`',
    ].join('\n\n');
    await _pumpPreview(tester, source);

    InlineSpan rendered(String code) => tester.widget<Text>(find.text(code)).textSpan!;
    Set<String> tokens(InlineSpan span, String scope) {
      final color = BTheme(starlessLight).syntaxTheme[scope]!.color;
      final tokens = <String>{};
      span.visitChildren((child) {
        if (child is TextSpan && child.style?.color == color) tokens.add(child.text ?? '');
        return true;
      });
      return tokens;
    }

    for (final code in highlighted.values) {
      expect(tokens(rendered(code), 'keyword'), isNotEmpty, reason: code);
      expect(rendered(code).toPlainText(), code);
    }
    // Dotted scopes such as title.class use the style of their parent scope.
    expect(tokens(rendered(highlighted['python']!), 'title'), containsAll(['Greeter', 'greet']));
    // Code inside a template string keeps its own highlighting.
    expect(tokens(rendered(highlighted['js']!), 'number'), contains('7'));
    for (final code in plain.values) {
      expect((rendered(code) as TextSpan).children, isNull, reason: code);
    }
    expect(find.text('inline'), findsOneWidget);

    final highlighter = tester.widget<MarkdownBody>(find.byType(MarkdownBody)).syntaxHighlighter!;
    for (final oversized in ['a' * (1024 * 1024 + 1), 'a\n' * (2 * 1024 * 1024 + 1)]) {
      final span = highlighter.format(oversized, language: 'python');
      expect(span.children, isNull);
      expect(span.text, oversized);
    }
    expect(highlighter.format('', language: 'python').toPlainText(), isEmpty);
    expect(tokens(highlighter.format('return 1', language: 'PY extra'), 'keyword'), contains('return'));
  });

  testWidgets('task checkboxes align with the first line of wrapped tasks', (tester) async {
    const checked = 'Checked task';
    const unchecked = 'Unchecked task with enough words to wrap onto several lines';
    await _pumpPreview(tester, '- [x] $checked\n- [ ] $unchecked', width: 220);
    for (final (icon, task) in [(LucideIcons.squareCheck, checked), (LucideIcons.square, unchecked)]) {
      final text = find.byWidgetPredicate((widget) => widget is RichText && widget.text.toPlainText() == task);
      final firstLetter = tester
          .renderObject<RenderParagraph>(text)
          .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 1))
          .single
          .toRect();
      if (task == unchecked) expect(tester.getSize(text).height, greaterThan(firstLetter.height * 1.5));
      expect(tester.getCenter(find.byIcon(icon)).dy, closeTo(tester.getTopLeft(text).dy + firstLetter.center.dy, 1));
    }
  });

  testWidgets('text preview loads only secure images', (tester) async {
    await _pumpPreview(tester, '''
![secure](https://example.com/image.png)

![unsafe](http://example.com/image.png)

![malformed](<https://[bad> "broken")''');

    expect(tester.widget<Image>(find.byType(Image)).image, const NetworkImage('https://example.com/image.png'));
    for (final alt in ['unsafe', 'malformed']) {
      expect(_labelled(alt), findsOneWidget);
    }
  });

  testWidgets('failed images use an alt-labelled broken-image fallback', (
    tester,
  ) async {
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      '![failed](https://example.com/fails.png)',
    );
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    final fallback = image.errorBuilder!(
      tester.element(find.byKey(const ValueKey('text-markdown-preview'))),
      Exception('failed image'),
      StackTrace.current,
    );
    await tester.pumpWidget(MaterialApp(home: fallback));

    expect(
      _labelled('failed'),
      findsOneWidget,
    );
  });

  testWidgets('stored attachment images resolve asynchronously', (
    tester,
  ) async {
    const path = 'attachments/00000000-0000-4000-8000-000000000000.png';
    final store = TestAttachmentStore()..files[path] = onePixelPngBytes;
    await _addTextBlock(
      tester,
      const Offset(120, 200),
      attachmentStore: store,
    );
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      '![stored]($path)',
    );

    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();

    expect(store.reads, [path]);
    expect(
      tester.widget<Image>(find.byType(Image)).image,
      isA<MemoryImage>(),
    );
  });

  testWidgets('missing attachments use the alt-labelled fallback', (
    tester,
  ) async {
    const path = 'attachments/00000000-0000-4000-8000-000000000000.webp';
    await _addTextBlock(
      tester,
      const Offset(120, 200),
      attachmentStore: TestAttachmentStore(),
    );
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      '![missing]($path)',
    );

    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();

    expect(
      _labelled('missing'),
      findsOneWidget,
    );
  });

  testWidgets('linked images keep their enclosing link gesture', (
    tester,
  ) async {
    final launcher = installUrlLauncher();
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      '[![linked](https://example.com/image.png "title")](https://example.com/image)',
    );
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final model = textBlock(tester);
    final image = find.byType(Image);
    expect(image, findsOneWidget);
    final imageLink = tester.widget<GestureDetector>(
      find.ancestor(of: image, matching: find.byType(GestureDetector)).first,
    );
    imageLink.onTap!();
    await tester.pump();

    expect(launcher.launched, ['https://example.com/image']);
    expect(model.field.focusNode.hasFocus, isFalse);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('empty text preview has a clickable minimum area', (
    tester,
  ) async {
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final block = find.byType(TextElementView);
    expect(tester.getSize(block).height, greaterThanOrEqualTo(52));

    await tester.tap(
      find.byKey(const ValueKey('text-markdown-preview-surface')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsOneWidget);
  });

  testWidgets(
    'text settings change model style without changing source',
    (
      tester,
    ) async {
      await _addTextBlock(tester, const Offset(120, 200));
      const source = '**styled source**';
      await tester.enterText(
        find.byKey(const ValueKey('text-markdown-editor')),
        source,
      );
      await tester.pumpAndSettle();

      final model = textBlock(tester);
      expect(find.byType(ElementTransformControls), findsOneWidget);
      expect(
        find.byKey(const ValueKey('text-settings-panel')).hitTestable(),
        findsOneWidget,
      );

      model.setStyle(model.data.style.copyWith(fontFamily: 'ABeeZee'));
      await tester.pump();
      await tester.tap(_selectTrigger('text-font-select'));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('searchable-select-search')), defaultFontFamily);
      await tester.pumpAndSettle();
      await tester.tap(find.text(defaultFontFamily).last);
      await tester.pumpAndSettle();

      expect(model.data.style.fontFamily, defaultFontFamily);
      expect(model.data.markdown, source);
      expect(model.editing, isTrue);
      expect(find.byType(ElementTransformControls), findsOneWidget);

      final orangeSwatch = _labelled('Use Orange');
      await tester.tap(orangeSwatch);
      await tester.pumpAndSettle();

      const orange = PresetColor(CanvasPreset.orange);
      expect(model.data.style.color, orange);
      expect(model.data.markdown, source);

      expect(model.data.style.background, BlockBackgroundKind.glass);
      for (final background in BlockBackgroundKind.values) {
        await _chooseBackground(tester, background);
        expect(model.data.style.background, background);
        expect(model.data.style.fontFamily, defaultFontFamily);
        expect(model.data.style.color, orange);
        expect(model.data.markdown, source);
        expect(model.editing, isTrue);
      }
    },
  );

  testWidgets('custom text color picker expands and follows active text', (
    tester,
  ) async {
    final first = await _addTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('text-settings-panel'));
    final collapsedSize = tester.getSize(panel);

    await tester.tap(
      find.byKey(const ValueKey('color-picker-toggle')),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(panel).height, greaterThan(collapsedSize.height));

    final controlFinder = find.byType(CanvasColorControl);
    final pickerFinder = find.byKey(const ValueKey('color-picker-custom'));
    final control = tester.widget<CanvasColorControl>(controlFinder);
    control.onChanged(const ExactColor(0xff123456));
    await tester.pump();
    expect(first.data.style.color, const ExactColor(0xff123456));

    final opacity = find.byWidgetPredicate((widget) => widget is Semantics && widget.properties.label == 'Alpha');
    await tester.ensureVisible(opacity);
    await tester.pumpAndSettle();
    await tester.tap(opacity);
    await tester.pump();
    expect(first.data.style.color, const ExactColor(0x80123456));

    final second = await _placeTextBlock(tester, const Offset(480, 360));
    await tester.pumpAndSettle();
    expect(second.data.style.color, defaultCanvasColor);
    expect(pickerFinder, findsOneWidget);
    expect(
      tester.widget<CanvasColorControl>(controlFinder).color,
      defaultCanvasColor,
    );

    await tester.tap(
      find.byKey(const ValueKey('color-picker-toggle')),
    );
    await tester.pumpAndSettle();
    expect(pickerFinder, findsNothing);
    expect(tester.getSize(panel), collapsedSize);
  });

  testWidgets('transparent background keeps editing border without a selection border', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('text-block-surface'));

    BorderSide border() => (tester.widget<Material>(surface).shape! as RoundedRectangleBorder).side;

    expect(model.data.style.background, BlockBackgroundKind.glass);
    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    expect(model.data.style.background, BlockBackgroundKind.transparent);
    expect(model.editing, isTrue);
    expect(tester.widget<Material>(surface).type, MaterialType.transparency);
    expect(
      find.descendant(
        of: surface,
        matching: find.byType(PhysicalShape),
      ),
      findsNothing,
    );
    expect(border(), isNot(BorderSide.none));

    await tester.tapAt(const Offset(30, 540), kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(model.editing, isFalse);
    expect(border(), BorderSide.none);

    model.setSelected(value: true);
    await tester.pump();

    expect(border(), BorderSide.none);
    expect(tester.widget<Material>(surface).type, MaterialType.transparency);
    expect(tester.widget<Material>(surface).color, isNull);
  });

  testWidgets('glass blurs what is behind it in preview, selection, and editing', (tester) async {
    final document = _rendererDocument();
    final behind = ShapeElementData(
      id: 'behind-text',
      kind: ShapeKind.roundedRectangle,
      position: const Offset(185, 250),
      size: const Size(80, 80),
      strokeColor: const ExactColor(0xffffffff),
      fillColor: null,
      strokeWidth: 2,
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(document.copyWith(elements: [behind, ...document.elements])),
    );
    await tester.pumpAndSettle();
    final block = find.byType(TextElementView);
    final model = textBlock(tester);
    final preview = find.byKey(const ValueKey('text-markdown-preview-surface'));
    final surface = find
        .descendant(of: find.byKey(const ValueKey('text-block-surface')), matching: find.byType(Material))
        .first;
    final filter = find.descendant(of: block, matching: find.byType(BackdropFilter));
    Color color() => tester.widget<Material>(surface).color!;

    void expectGlass() {
      expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
      final clip = find.ancestor(of: filter, matching: find.byType(ClipRRect)).first;
      expect(tester.getRect(clip), tester.getRect(surface));
      expect(color().a, inExclusiveRange(0, 1));
    }

    await tester.tap(preview, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await _chooseBackground(tester, BlockBackgroundKind.glass);
    expectGlass();

    await tester.tapAt(const Offset(30, 540), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.showControls, isFalse);
    expectGlass();

    final unselected = color();
    model.setSelected(value: true);
    await tester.pump();
    expectGlass();
    expect(color(), unselected);

    await tester.tap(preview, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.editing, isTrue);
    expectGlass();

    await _chooseBackground(tester, BlockBackgroundKind.card);
    expect(tester.widget<BackdropFilter>(filter).enabled, isFalse);
    expect(color().a, 1, reason: 'a card hides what is behind it');

    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    expect(filter, findsNothing);
  });

  testWidgets('changing the background keeps the undo history of open text', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200));
    await tester.enterText(find.byType(EditableText).last, 'first');
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(EditableText).last, 'second');
    await tester.pump(const Duration(seconds: 1));

    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    await _chooseBackground(tester, BlockBackgroundKind.card);
    expect(model.editing, isTrue);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.data.markdown, 'first');
    expect(model.data.style.background, BlockBackgroundKind.card);
  });

  testWidgets('text editing is cleared by other blocks and empty canvas', (
    tester,
  ) async {
    final model = await _addTextBlock(tester, const Offset(120, 200));
    expect(model.editing, isTrue);
    expect(find.byType(ElementTransformControls), findsOneWidget);

    await placeCodeBlock(tester, const Offset(300, 200));
    await tester.pumpAndSettle();
    expect(model.editing, isFalse);
    expect(find.byKey(const ValueKey('code-block-handle')), findsOneWidget);

    await tester.tapAt(const Offset(24, 550), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(model.editing, isFalse);
    expect(find.byType(ElementTransformControls), findsNothing);
  });

  for (final picker in ['text-font-select', 'text-background-select']) {
    testWidgets('$picker owns Escape before the open text', (tester) async {
      await pumpCanvas(tester, TestLibraryStore(_rendererDocument()));
      await tester.tap(
        find.byKey(const ValueKey('text-markdown-preview-surface')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final model = textBlock(tester);
      expect(model.editing, isTrue);
      await tester.tap(_selectTrigger(picker));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(model.editing, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(model.editing, isFalse);
    });
  }

  testWidgets('editing a second text rebinds top-right settings', (
    tester,
  ) async {
    await tester.pumpWidget(testElseplaneApp());
    await tester.pump();

    final first = await _placeTextBlock(tester, const Offset(120, 200));
    final second = await _placeTextBlock(tester, const Offset(480, 360));
    await tester.pumpAndSettle();
    first.setStyle(first.data.style.copyWith(fontFamily: 'Inter'));
    second.setStyle(second.data.style.copyWith(fontFamily: 'ABeeZee'));
    await tester.pump();

    tester
        .widget<SearchableSelect<String>>(find.byKey(const ValueKey('text-font-select')))
        .onChanged!
        .call(defaultFontFamily);
    await tester.pump();
    expect(second.data.style.fontFamily, defaultFontFamily);
    expect(first.data.style.fontFamily, 'Inter');
    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    expect(second.data.style.background, BlockBackgroundKind.transparent);
    expect(first.data.style.background, BlockBackgroundKind.glass);

    await tester.tap(
      find.byKey(const ValueKey('text-markdown-preview-surface')).first,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('text-settings-panel')).hitTestable(),
      findsOneWidget,
    );
    tester
        .widget<SearchableSelect<String>>(find.byKey(const ValueKey('text-font-select')))
        .onChanged!
        .call(defaultFontFamily);
    await tester.pump();
    expect(first.data.style.fontFamily, defaultFontFamily);
    expect(second.data.style.fontFamily, defaultFontFamily);
    expect(
      tester.widget<BackgroundSetting>(find.byKey(const ValueKey('text-background-select'))).value,
      BlockBackgroundKind.glass,
    );
    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    await _chooseBackground(tester, BlockBackgroundKind.card);
    expect(first.data.style.background, BlockBackgroundKind.card);
    expect(second.data.style.background, BlockBackgroundKind.transparent);
  });
}

// ---------- Test helpers ----------

Finder _labelled(String label) =>
    find.byWidgetPredicate((widget) => widget is Semantics && widget.properties.label == label);

/// Mounts the read-only Markdown preview without a canvas.
Future<void> _pumpPreview(
  WidgetTester tester,
  String source, {
  TextNodeStyle style = const TextNodeStyle(fontFamily: defaultFontFamily),
  ThemeData? theme,
  double? width,
}) => tester.pumpWidget(
  provideEditor(
    child: MaterialApp(
      theme: theme ?? buildThemeData(starlessLight),
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: Builder(
              builder: (context) => TextMarkdownPreview(
                source: source,
                images: testMarkdownImages(source),
                fontFamily: style.fontFamily,
                fontSize: style.fontSize ?? defaultTextFontSize,
                color: style.color?.resolve(BTheme.of(context).colors),
                onActivate: () {},
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Shows [markdown] in a Text block, or in a shape label.
Future<TextMarkdownField> _pumpField(
  WidgetTester tester,
  String markdown, {
  required bool label,
  AttachmentStore? attachmentStore,
}) async {
  const position = Offset(120, 200);
  const size = Size(420, 220);
  final element = label
      ? ShapeElementData(
          id: 'element',
          kind: ShapeKind.rectangle,
          position: position,
          size: size,
          strokeColor: const ExactColor(0xff201C1A),
          fillColor: null,
          strokeWidth: 2,
          text: markdown,
        )
      : TextElementData(
          id: 'element',
          position: position,
          size: size,
          markdown: markdown,
          style: const TextNodeStyle(fontFamily: defaultFontFamily),
        );
  await pumpCanvas(
    tester,
    TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [element])),
    attachmentStore: attachmentStore,
    platform: TargetPlatform.linux,
  );
  return label
      ? tester.widget<ShapeElementView>(find.byType(ShapeElementView)).resources.field
      : textBlock(tester).field;
}

Future<void> _open(WidgetTester tester, TextMarkdownField field) async {
  await doubleClickAt(tester, const Offset(330, 310));
  expect(field.resources.editing, isTrue);
  expect(tester.testTextInput.hasAnyClients, isTrue);
}

Finder _selectTrigger(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byKey(ValueKey(key == 'text-font-select' ? 'searchable-select-trigger' : 'select-trigger')),
);

Future<void> _chooseBackground(WidgetTester tester, BlockBackgroundKind background) async {
  await tester.tap(_selectTrigger('text-background-select'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.widgetWithText(MenuItemButton, switch (background) {
      BlockBackgroundKind.transparent => 'Transparent',
      BlockBackgroundKind.card => 'Card',
      BlockBackgroundKind.glass => 'Glass',
    }),
  );
  await tester.pumpAndSettle();
}

Future<TextEditorResources> _addTextBlock(
  WidgetTester tester,
  Offset position, {
  AttachmentStore? attachmentStore,
  TargetPlatform? platform,
}) async {
  if (platform == null) {
    await pumpElseplaneApp(tester, attachmentStore: attachmentStore);
  } else {
    await pumpCanvas(
      tester,
      TestLibraryStore(),
      attachmentStore: attachmentStore,
      platform: platform,
    );
  }
  return await _placeTextBlock(tester, position);
}

Future<TextEditorResources> _placeTextBlock(
  WidgetTester tester,
  Offset position,
) async {
  await placeTextBlock(tester, position);
  return tester.widget<TextElementView>(find.byType(TextElementView).last).resources;
}

// ---------- Test doubles ----------

CanvasDocument _rendererDocument({double rotation = 0}) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    TextElementData(
      id: 'renderer-text',
      position: const Offset(200, 250),
      size: const Size(240, 80),
      rotation: rotation,
      markdown: 'rotated text',
      style: const TextNodeStyle(fontFamily: defaultFontFamily, color: ExactColor(0xff201C1A)),
    ),
  ],
);
