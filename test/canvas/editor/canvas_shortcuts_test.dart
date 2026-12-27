// Verifies tool shortcuts and editing handoff.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/widgets/element_transform_controls.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers.dart';

void main() {
  for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
    testWidgets('canvas commands require exact modifiers on $platform', (tester) async {
      final document = CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [MediaElementData(id: 'a', position: Offset.zero, width: 200, url: '')],
      );
      var writes = 0;
      var reads = 0;
      await pumpCanvas(
        tester,
        TestLibraryStore(document),
        platform: platform,
        writeClipboardText: (_) async => writes++,
        readClipboard: () async {
          reads++;
          return (text: null, image: null);
        },
      );
      final session = tester.widget<CanvasView>(find.byType(CanvasView)).session;
      final mac = platform == TargetPlatform.macOS;
      final command = mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
      final opposite = mac ? LogicalKeyboardKey.controlLeft : LogicalKeyboardKey.metaLeft;
      const shift = LogicalKeyboardKey.shiftLeft;
      const alt = LogicalKeyboardKey.altLeft;

      Future<void> press(LogicalKeyboardKey key, [LogicalKeyboardKey? extra]) async {
        if (extra != null) await tester.sendKeyDownEvent(extra);
        await tester.sendKeyEvent(key);
        if (extra != null) await tester.sendKeyUpEvent(extra);
        await tester.pump();
      }

      await tester.sendKeyDownEvent(command);
      for (final extra in [shift, alt, opposite]) {
        await press(LogicalKeyboardKey.keyA, extra);
        expect(session.selectedIds, isEmpty, reason: extra.keyLabel);
      }
      await press(LogicalKeyboardKey.keyA);
      expect(session.selectedIds, {'a'});

      for (final extra in [shift, alt, opposite]) {
        await press(LogicalKeyboardKey.keyD, extra);
        expect(session.document, document, reason: extra.keyLabel);
        await press(LogicalKeyboardKey.keyC, extra);
        await press(LogicalKeyboardKey.keyX, extra);
        await press(LogicalKeyboardKey.keyV, extra);
        expect(writes, 0, reason: extra.keyLabel);
        expect(reads, 0, reason: extra.keyLabel);
      }
      await press(LogicalKeyboardKey.keyV);
      expect(reads, 1);
      await press(LogicalKeyboardKey.keyC);
      expect(writes, 1);
      expect(session.element('a'), isNotNull);
      await press(LogicalKeyboardKey.keyX);
      expect(writes, 2);
      expect(session.element('a'), isNull);

      for (final extra in [alt, opposite]) {
        await press(LogicalKeyboardKey.keyZ, extra);
        expect(session.element('a'), isNull, reason: extra.keyLabel);
      }
      await press(LogicalKeyboardKey.keyZ);
      expect(session.element('a'), isNotNull);
      await press(LogicalKeyboardKey.keyZ, shift);
      expect(session.element('a'), isNull);
      await tester.sendKeyUpEvent(command);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('keyboard shortcuts toggle tools and escape disables them', (
    tester,
  ) async {
    await tester.pumpWidget(testElseplaneApp());
    await tester.pump();
    await tester.pump();

    const shortcuts = [
      (LogicalKeyboardKey.keyT, 'text'),
      (LogicalKeyboardKey.keyC, 'code'),
      (LogicalKeyboardKey.keyS, 'shape'),
      (LogicalKeyboardKey.keyF, 'frame'),
      (LogicalKeyboardKey.keyP, 'draw'),
      (LogicalKeyboardKey.keyE, 'erase'),
      (LogicalKeyboardKey.keyA, 'arrow'),
    ];
    for (final (key, name) in shortcuts) {
      final button = find.byKey(ValueKey('toolbar-$name'));
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(tester.widget<ToolbarButton>(button).selected, isTrue);

      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(tester.widget<ToolbarButton>(button).selected, isFalse);
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      tester.widget<ToolbarButton>(find.byKey(const ValueKey('toolbar-draw'))).selected,
      isFalse,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ToolbarButton>(find.byKey(const ValueKey('toolbar-draw'))).selected,
      isFalse,
    );
    expect(find.byType(CanvasFilePicker), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.tapAt(const Offset(100, 160), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(
      tester.widget<ToolbarButton>(find.byKey(const ValueKey('toolbar-draw'))).selected,
      isFalse,
    );
    FocusManager.instance.primaryFocus?.unfocus();
  });

  testWidgets('enabling pen stops text editing', (tester) async {
    await tester.pumpWidget(testElseplaneApp());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('toolbar-text')));
    await tester.pump();
    await tester.tapAt(const Offset(120, 200), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();

    final model = tester.widget<TextElementView>(find.byType(TextElementView)).resources;
    expect(model.editing, isTrue);
    expect(find.byType(ElementTransformControls), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(model.editing, isFalse);
    expect(find.byType(ElementTransformControls), findsNothing);
  });
}
