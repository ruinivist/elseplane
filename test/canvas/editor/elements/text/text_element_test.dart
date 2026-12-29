// Verifies text editing, Markdown rendering, resources, and interaction.

import 'dart:math' as math;

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_preview.dart';
import 'package:elseplane/canvas/editor/widgets/element_transform_controls.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/color_picker.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts_lite.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../../test_helpers.dart';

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
    expect(model.active, isTrue);
    expect(model.editing, isTrue);
    expect(find.byKey(const ValueKey('text-block-handle')).hitTestable(), findsOneWidget);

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

  testWidgets('auto-height measurements survive transient changes, rotation, and culling', (tester) async {
    await pumpCanvas(tester, TestLibraryStore(_rendererDocument(autoHeight: true)));
    final model = textBlock(tester);
    final controller = canvasController(tester);
    final measured = tester.getSize(find.byType(TextElementView));
    expect(measured.height, greaterThan(model.canvasSize.height));
    expect(controller.getInfo(model.data.id).childSize, measured);

    model
      ..setSelected(value: true)
      ..setActive(value: true);
    expect(controller.getInfo(model.data.id).childSize, measured);
    model
      ..setActive(value: false)
      ..rotate(math.pi / 4);
    expect(controller.getInfo(model.data.id).childSize, measured);
    await tester.pump();
    controller.scrollBy(const Offset(10000, 10000));
    await tester.pumpAndSettle();
    expect(find.byType(TextElementView), findsNothing);
    model
      ..setSelected(value: false)
      ..rotate(math.pi / 2)
      ..moveBy(const Offset(20, 10));
    expect(controller.getInfo(model.data.id).childSize, measured);
    expect(controller.getInfo(model.data.id).gsPosition, model.canvasPosition);
    expect(controller.getInfo(model.data.id).rotation, math.pi / 2);
    controller.scrollBy(const Offset(-10000, -10000));
    await tester.pumpAndSettle();
    expect(find.byType(TextElementView), findsOneWidget);
    expect(controller.getInfo(model.data.id).childSize, measured);

    model.session.resizeText(model.data.id, measured, const Offset(20, 30));
    expect(controller.getInfo(model.data.id).childSize, model.canvasSize);
    await tester.pump();
    expect(tester.getSize(find.byType(TextElementView)), model.canvasSize);
  });

  testWidgets('text places one focused source editor', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final editor = find.byKey(const ValueKey('text-markdown-editor'));

    expect(find.byType(TextField), findsOneWidget);
    expect(model.active, isTrue);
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
    expect(model.focusNode.hasFocus, isTrue);
    await tester.enterText(editor, 'focused typing');
    await tester.pump();
    expect(model.node.markdown, 'focused typing');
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

    model.setSelected(value: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(model.focusNode.hasFocus, isFalse);
    expect(model.active, isFalse);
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

  testWidgets('font size closes the Markdown source and updates the active block preview', (tester) async {
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.pumpAndSettle();
    final source = find.byKey(const ValueKey('text-markdown-editor'));
    final model = textBlock(tester);
    await tester.enterText(source, '# Heading\nBody');
    await tester.pump();
    expect(model.editing, isTrue);
    expect(model.focusNode.hasFocus, isTrue);

    final trigger = _selectTrigger('text-font-size-select');
    await tester.tap(trigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.editing, isFalse);
    expect(model.active, isTrue);
    expect(model.focusNode.hasFocus, isFalse);
    expect(source, findsNothing);

    await tester.tap(find.widgetWithText(MenuItemButton, '24'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.editing, isFalse);
    expect(model.active, isTrue);
    expect(model.style.fontSize, 24);
    expect(model.node.markdown, '# Heading\nBody');
    final preview = tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!;
    expect(preview.p!.fontSize, 24);
    expect(preview.h1!.fontSize, greaterThan(24));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('outline item closes editing and undoes membership without undoing typing', (tester) async {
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
    expect(source, findsNothing);
    expect(model.active, isTrue);
    expect(model.session.isElementInOutline(model.data.id), isTrue);

    model.session.undo();
    await tester.pumpAndSettle();
    expect(model.session.isElementInOutline(model.data.id), isFalse);
    expect(model.node.markdown, '# Heading\nBody');
  });

  testWidgets('text formatting shortcuts wrap selections and retain direction', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200), platform: TargetPlatform.linux);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'abcdef');

    model.controller.selection = const TextSelection(baseOffset: 5, extentOffset: 2, isDirectional: true);
    await pressCommand(tester, LogicalKeyboardKey.keyB);
    expect(model.node.markdown, 'ab**cde**f');
    expect(model.controller.selection.baseOffset, 7);
    expect(model.controller.selection.extentOffset, 4);
    expect(model.controller.selection.isDirectional, isTrue);

    model.controller.text = 'abcdef';
    model.controller.selection = const TextSelection(baseOffset: 5, extentOffset: 2, isDirectional: true);
    await pressCommand(tester, LogicalKeyboardKey.keyI);
    expect(model.node.markdown, 'ab*cde*f');
    expect(model.controller.selection.baseOffset, 6);
    expect(model.controller.selection.extentOffset, 3);
    expect(model.controller.selection.isDirectional, isTrue);
  });

  testWidgets('text formatting shortcuts use Cmd on macOS', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200), platform: TargetPlatform.macOS);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'abcdef');
    model.controller.selection = const TextSelection(baseOffset: 5, extentOffset: 2, isDirectional: true);
    await pressCommand(tester, LogicalKeyboardKey.keyI, platform: TargetPlatform.macOS);

    expect(model.node.markdown, 'ab*cde*f');
    expect(model.controller.selection.baseOffset, 6);
    expect(model.controller.selection.extentOffset, 3);
    expect(model.controller.selection.isDirectional, isTrue);
  });

  testWidgets('text formatting ignores missing selections and active composition', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200), platform: TargetPlatform.linux);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'hello');

    await pressCommand(tester, LogicalKeyboardKey.keyB);
    expect(model.controller.text, 'hello');

    for (final composing in [const TextRange(start: 0, end: 5), const TextRange.collapsed(2)]) {
      model.controller.value = model.controller.value.copyWith(
        selection: const TextSelection(baseOffset: 0, extentOffset: 5),
        composing: composing,
      );
      await pressCommand(tester, LogicalKeyboardKey.keyB);
      expect(model.controller.text, 'hello');
      expect(model.controller.value.composing, composing);
    }
  });

  testWidgets('text undo stays local while focused and returns to canvas history', (tester) async {
    final model = await _addTextBlock(tester, const Offset(120, 200), platform: TargetPlatform.linux);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'hello');
    await tester.pump(const Duration(milliseconds: 600));
    model.controller.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await pressCommand(tester, LogicalKeyboardKey.keyB);
    await tester.pump(const Duration(milliseconds: 600));
    expect(model.node.markdown, '**hello**');

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.controller.text, 'hello');
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.controller.text, isEmpty);
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(model.controller.text, 'hello');
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(model.controller.text, '**hello**');

    await tester.tapAt(const Offset(30, 540), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model.editing, isFalse);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model.node.markdown, isEmpty);
    expect(model.editing, isFalse);
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    expect(model.node.markdown, '**hello**');
    expect(model.editing, isFalse);
  });

  testWidgets('native Delete removes the selected text and keeps the block and canvas selection', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    await placeCodeBlock(tester, const Offset(300, 200));
    final code = codeBlock(tester)..setSelected(value: true);
    final text = await _placeTextBlock(tester, const Offset(120, 200));
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'native text');
    text.controller.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(text.controller.text, 'text');
    expect(text.data.markdown, 'text');
    expect(find.byType(TextElementView), findsOneWidget);
    expect(find.byType(CodeElementView), findsOneWidget);
    expect(code.selected, isTrue);
    // Let the code editor's caret timer finish.
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('text blocks move from their handle', (tester) async {
    await _addTextBlock(tester, const Offset(120, 200));

    final block = find.byType(TextElementView);
    final handle = find.byKey(const ValueKey('text-block-handle'));
    final model = textBlock(tester);
    final originalTopLeft = tester.getTopLeft(block);
    final originalWidth = model.node.width;
    const delta = Offset(80, 60);

    await tester.drag(handle, delta, kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(tester.getTopLeft(block), originalTopLeft + delta);
    expect(model.node.position, const Offset(200, 260));
    expect(model.node.width, originalWidth);
    expect(model.editing, isFalse);

    expect(find.byKey(const ValueKey('text-block-handle')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('text-block-resize-handle')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
    expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);
  });

  testWidgets('inactive text blocks move without activating when zoomed', (
    tester,
  ) async {
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final canvas = canvasController(tester)..updateScalebyDelta(1, focalPoint: Offset.zero);
    await tester.pump();

    final model = textBlock(tester);
    final originalPosition = model.node.position;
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
    expect(model.node.position, originalPosition + delta / 2);
    expect(model.active, isFalse);
    expect(model.editing, isFalse);
    expect(model.focusNode.hasFocus, isFalse);
    expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(ElementTransformControls), findsNothing);
    expect(
      find.byKey(const ValueKey('text-block-resize-handle')),
      findsNothing,
    );

    await gesture.up();
    await tester.pump();

    expect(model.editing, isFalse);
    expect(find.byKey(const ValueKey('text-markdown-preview')), findsOneWidget);
    expect(find.byType(ElementTransformControls), findsNothing);
  });

  testWidgets('rotated preview movement stays in screen coordinates', (
    tester,
  ) async {
    final model = await _addTextBlock(tester, const Offset(120, 200))
      ..rotate(math.pi / 2);
    await tester.pump();
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final originalPosition = model.node.position;
    const delta = Offset(40, 0);
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey('text-markdown-preview-surface')),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(delta);
    await tester.pump();

    expect(model.node.position, originalPosition + delta);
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
          expect(model.node.rotation.abs(), closeTo(math.pi, 0.01));
          final rotatedControl = tester.getCenter(rotate);
          expect(rotatedControl.dx, closeTo((center - controlOffset).dx, 1));
          expect(rotatedControl.dy, closeTo((center - controlOffset).dy, 1));
        }
      }
      await gesture.up();
      await tester.pump();

      expect(model.node.rotation.abs(), closeTo(math.pi * 1.5, 0.01));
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
      final position = model.node.position;
      final style = model.node.style;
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

      final originalWidth = model.node.width;
      expect(model.node.height, textNodeDefaultHeight);
      expect(scrollbars, findsOneWidget);
      final resizeHandle = find.byKey(
        const ValueKey('text-block-resize-handle'),
      );

      await tester.drag(resizeHandle, const Offset(80, 40), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(model.node.width, originalWidth + 80);
      expect(model.node.height, originalHeight + 40);
      expect(tester.getSize(block).width, originalWidth + 80);
      expect(tester.getSize(block).height, originalHeight + 40);
      expect(model.node.position, position);
      expect(model.node.markdown, source);
      expect(model.node.style, same(style));

      await tester.drag(resizeHandle, const Offset(-1000, -1000), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(model.node.width, textNodeMinimumWidth);
      expect(model.node.height, textNodeMinimumHeight);
      expect(tester.getSize(block).height, textNodeMinimumHeight);
      expect(model.scrollController.position.maxScrollExtent, greaterThan(0));
      expect(model.editing, isFalse);
      expect(model.active, isTrue);
      expect(scrollbars, findsOneWidget);
      expect(
        tester.widget<Scrollbar>(scrollbars).thumbVisibility,
        isTrue,
      );
      expect(model.node.position, position);
      expect(model.node.markdown, source);
      expect(model.node.style, same(style));

      await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(tester.getSize(block).height, textNodeMinimumHeight);
      expect(model.scrollController.position.maxScrollExtent, greaterThan(0));
      expect(model.editing, isFalse);
      expect(scrollbars, findsOneWidget);

      final canvas = canvasController(tester);
      final canvasOffset = canvas.offset;
      final scroll = model.scrollController;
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
          (model.node.width - handleSize.width / 2) * canvas.scale,
          (blockSize.height - handleSize.height / 2) * canvas.scale,
        );
    await tester.dragFrom(handlePosition, const Offset(80, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(canvas.scale, 2);
    expect(model.node.width, originalSize.width + 40);
    expect(model.node.height, originalSize.height + 20);
  });

  testWidgets('text source survives preview edit cycles', (tester) async {
    await _addTextBlock(tester, const Offset(120, 200));
    const source = '**exact** _source_\n\n- [x] task';

    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      source,
    );
    final model = textBlock(tester);
    expect(model.node.markdown, source);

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
    expect(model.focusNode.hasFocus, isTrue);
    expect(model.editing, isTrue);
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsOneWidget);
    expect(find.byKey(const ValueKey('text-block-handle')), findsOneWidget);
    expect(find.byType(ElementTransformControls), findsOneWidget);
    expect(model.controller.text, source);
    expect(model.node.markdown, source);

    const editedSource = '$source\n\nedited';
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      editedSource,
    );
    await tester.pump();
    expect(model.node.markdown, editedSource);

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
    expect(find.byIcon(Icons.check_box), findsOneWidget);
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
    const custom = Color(0xffABCDEF);
    for (final theme in [starlessLightThemeData, starlessDarkThemeData]) {
      final colors = theme.extension<BTheme>()!.colors;
      for (final (color, heading, body) in [
        (null, colors.textHeading, colors.textPrimary),
        (custom, custom, custom),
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
      final color = starlessLightThemeData.extension<BTheme>()!.syntaxTheme[scope]!.color;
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
  });

  testWidgets('task checkboxes align with the first line of wrapped tasks', (tester) async {
    const checked = 'Checked task';
    const unchecked = 'Unchecked task with enough words to wrap onto several lines';
    await _pumpPreview(tester, '- [x] $checked\n- [ ] $unchecked', width: 220);
    for (final (icon, task) in [(Icons.check_box, checked), (Icons.check_box_outline_blank, unchecked)]) {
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

  testWidgets('rendered link gestures do not enter text editing', (
    tester,
  ) async {
    final launcher = installUrlLauncher();
    await _addTextBlock(tester, const Offset(120, 200));
    await tester.enterText(
      find.byKey(const ValueKey('text-markdown-editor')),
      '[safe](https://example.com) [unsafe](javascript:alert(1))',
    );
    await tester.tapAt(const Offset(700, 500), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final model = textBlock(tester);
    final links = find.byWidgetPredicate(
      (widget) => widget is Text && widget.textSpan?.toPlainText() == 'safe unsafe',
    );
    expect(links, findsOneWidget);
    final linksTopLeft = tester.getTopLeft(links);
    final renderedLinks = tester.renderObject<RenderParagraph>(links);
    Offset linkPoint(int start, int end) =>
        linksTopLeft +
        renderedLinks
            .getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: end),
            )
            .single
            .toRect()
            .center;

    await tester.tapAt(linkPoint(0, 4), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(launcher.launched, ['https://example.com']);
    expect(launcher.options.single.mode, PreferredLaunchMode.externalApplication);
    expect(model.focusNode.hasFocus, isFalse);
    expect(find.byType(TextField), findsNothing);

    await tester.tapAt(linkPoint(5, 11), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(launcher.launched, ['https://example.com']);
    expect(model.focusNode.hasFocus, isFalse);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Could not open link'), findsOneWidget);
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
    expect(model.focusNode.hasFocus, isFalse);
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

      model.setStyle(model.style.copyWith(fontFamily: 'ABeeZee'));
      await tester.pump();
      await tester.tap(_selectTrigger('text-font-select'));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('searchable-select-search')), defaultFontFamily);
      await tester.pumpAndSettle();
      await tester.tap(find.text(defaultFontFamily).last);
      await tester.pumpAndSettle();

      expect(model.style.fontFamily, defaultFontFamily);
      expect(model.node.markdown, source);
      expect(model.active, isTrue);
      expect(model.editing, isFalse);
      expect(model.focusNode.hasFocus, isFalse);
      expect(
        find.byKey(const ValueKey('text-markdown-editor')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('text-markdown-preview')),
        findsOneWidget,
      );
      expect(find.byType(ElementTransformControls), findsOneWidget);

      final orangeSwatch = _labelled('Use Orange');
      await tester.tap(orangeSwatch);
      await tester.pumpAndSettle();

      final orange = presetColors.singleWhere(
        (swatch) => swatch.label == 'Orange',
      );
      expect(model.style.color, orange.color);
      expect(model.node.markdown, source);
      expect(model.editing, isFalse);

      expect(model.style.background, BlockBackgroundKind.glass);
      for (final background in BlockBackgroundKind.values) {
        await tester.tap(
          find.byKey(const ValueKey('text-markdown-preview-surface')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(model.editing, isTrue);
        await _chooseBackground(tester, background);
        expect(model.style.background, background);
        expect(model.style.fontFamily, defaultFontFamily);
        expect(model.style.color, orange.color);
        expect(model.node.markdown, source);
        expect(model.active, isTrue);
        expect(model.editing, isFalse);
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

    final controlFinder = find.byType(ColorControl);
    final pickerFinder = find.byKey(const ValueKey('color-picker-custom'));
    final control = tester.widget<ColorControl>(controlFinder);
    expect(control.enableAlpha, isFalse);

    control.onChanged(const Color(0xff123456));
    await tester.pump();
    expect(first.style.color, const Color(0xff123456));

    final second = await _placeTextBlock(tester, const Offset(480, 360));
    await tester.pumpAndSettle();
    expect(second.style.color, presetColors.first.color);
    expect(pickerFinder, findsOneWidget);
    expect(
      tester.widget<ColorControl>(controlFinder).color,
      presetColors.first.color,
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

    expect(model.style.background, BlockBackgroundKind.glass);
    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    expect(model.style.background, BlockBackgroundKind.transparent);
    expect(model.active, isTrue);
    expect(model.editing, isFalse);
    expect(model.focusNode.hasFocus, isFalse);
    expect(border(), BorderSide.none);

    await tester.tap(
      find.byKey(const ValueKey('text-markdown-preview-surface')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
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
      strokeColor: const Color(0xffffffff),
      fillColor: null,
      strokeWidth: 2,
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(document.copyWith(elements: [behind, ...document.elements])),
      surfaceStyle: SurfaceStyle.glass,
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
    expect(model.active, isTrue);
    expect(model.editing, isFalse);
    expectGlass();

    await tester.tapAt(const Offset(30, 540), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.active, isFalse);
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

    for (final background in [BlockBackgroundKind.card, BlockBackgroundKind.transparent]) {
      await _chooseBackground(tester, background);
      expect(filter, findsNothing);
    }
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
    testWidgets('$picker owns Escape before the active canvas block', (tester) async {
      await pumpCanvas(tester, TestLibraryStore(_rendererDocument()));
      await tester.tap(
        find.byKey(const ValueKey('text-markdown-preview-surface')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final model = textBlock(tester);
      expect(model.active, isTrue);
      await tester.tap(_selectTrigger(picker));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(model.active, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(model.active, isFalse);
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
    first.setStyle(first.style.copyWith(fontFamily: 'Inter'));
    second.setStyle(second.style.copyWith(fontFamily: 'ABeeZee'));
    await tester.pump();

    tester
        .widget<SearchableSelect<String>>(find.byKey(const ValueKey('text-font-select')))
        .onChanged!
        .call(defaultFontFamily);
    await tester.pump();
    expect(second.style.fontFamily, defaultFontFamily);
    expect(first.style.fontFamily, 'Inter');
    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    expect(second.style.background, BlockBackgroundKind.transparent);
    expect(first.style.background, BlockBackgroundKind.glass);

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
    expect(first.style.fontFamily, defaultFontFamily);
    expect(second.style.fontFamily, defaultFontFamily);
    expect(
      tester.widget<Select<BlockBackgroundKind>>(find.byKey(const ValueKey('text-background-select'))).value,
      BlockBackgroundKind.glass,
    );
    await _chooseBackground(tester, BlockBackgroundKind.transparent);
    await _chooseBackground(tester, BlockBackgroundKind.card);
    expect(first.style.background, BlockBackgroundKind.card);
    expect(second.style.background, BlockBackgroundKind.transparent);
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
      theme: theme ?? starlessLightThemeData,
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: TextMarkdownPreview(
              source: source,
              style: style,
              scrollController: null,
              onEdit: () {},
              onMove: (_) {},
              images: testMarkdownImages(source),
            ),
          ),
        ),
      ),
    ),
  ),
);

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

CanvasDocument _rendererDocument({double rotation = 0, bool autoHeight = false}) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    TextElementData(
      id: 'renderer-text',
      position: const Offset(200, 250),
      width: 240,
      height: autoHeight ? null : 80,
      rotation: rotation,
      markdown: autoHeight ? List.filled(8, 'Measured paragraph.').join('\n\n') : 'rotated text',
      style: const TextNodeStyle(fontFamily: defaultFontFamily, color: Color(0xff201C1A)),
    ),
  ],
);
