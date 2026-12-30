// Verifies how presets, custom colors and shape labels follow the theme on the canvas.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_color_control.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/transfer/canvas_transfer_zip.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

const _red = PresetColor(CanvasPreset.red);
final BColors _light = BTheme(starlessLight, SurfaceStyle.solid).colors;
final BColors _dark = BTheme(starlessDark, SurfaceStyle.solid).colors;

void main() {
  testWidgets('a preset and the same custom color stay apart through history, copies and theme changes', (
    tester,
  ) async {
    setViewSize(tester, const Size(1200, 1000));
    final store = TestLibraryStore(_document(_shape()));
    await pumpCanvas(tester, store);
    final session = canvasSession(tester)..setSelection(['shape']);
    await tester.pumpAndSettle();
    final outline = find.byKey(const ValueKey('shape-outline-color'));
    Finder within(String key) => find.descendant(of: outline, matching: find.byKey(ValueKey(key)));
    CanvasColor saved() => (session.element('shape')! as ShapeElementData).strokeColor;

    await tester.tap(within('color-preset-Red'));
    await tester.pumpAndSettle();
    expect(saved(), _red);
    final preset = session.document;
    await tester.tap(within('color-picker-toggle'));
    await tester.pumpAndSettle();
    final hex = find.descendant(of: outline, matching: find.byType(TextField));
    final code = tester.widget<TextField>(hex).controller!.text;
    await tester.enterText(hex, '#');
    await tester.enterText(hex, code);
    await tester.pumpAndSettle();
    final custom = ExactColor.of(_red.resolve(_light));
    expect(saved(), custom);
    final exact = session.document;

    session.undo();
    expect(session.document, preset);
    session.redo();
    expect(session.document, exact);

    for (final document in [preset, exact]) {
      final payload = encodeCanvasClipboard(document.elements, sourceDirectory: '');
      expect(decodeCanvasClipboard(payload)!.elements, document.elements);
      final exported = TestLibraryStore(document).library;
      final tree = await tester.runAsync(
        () => encodeTransfer(exported, TestAttachmentStore(), TransferScope.currentCanvas),
      );
      final imported = await tester.runAsync(() => decodeTransfer(ZipTransferSource(encodeTransferZip(tree!))));
      expect(imported!.canvases.values.single.elements, document.elements);
    }
    await pumpPastSave(tester);
    expect(store.persisted!.elements, exact.elements);
    final writes = store.writes.length;

    PaintPattern painted(Color color) => paints..path(color: color, style: PaintingStyle.stroke);
    final painter = find.descendant(of: find.byType(ShapeElementView), matching: find.byType(CustomPaint)).last;
    for (final (undo, light, dark) in [
      (false, custom.color, custom.color),
      (true, _red.resolve(_light), _red.resolve(_dark)),
    ]) {
      if (undo) {
        session.undo();
        await pumpPastSave(tester);
      }
      final document = session.document;
      final before = store.writes.length;
      expect(painter, painted(light));
      await pumpCanvas(tester, store, theme: starlessDark);
      await tester.pumpAndSettle();
      expect(painter, painted(dark));
      await pumpPastSave(tester);
      await pumpCanvas(tester, store);
      await tester.pumpAndSettle();
      expect(painter, painted(light));
      await pumpPastSave(tester);
      expect(session.document, same(document));
      expect(store.writes, hasLength(before));
    }
    expect(store.writes, hasLength(writes + 1), reason: 'only the undo was saved');
    session.redo();
    expect(session.document, exact, reason: 'a theme change keeps the redo step');
    await pumpPastSave(tester);
  });

  testWidgets('a label on a see-through fill stays readable until the user picks its color', (tester) async {
    setViewSize(tester, const Size(1200, 1400));
    // Dark over the light canvas, so the dark outline color cannot be read on it.
    final shape = _shape().copyWith(text: 'Label', fillColor: const ExactColor(0xc0000000));
    await pumpCanvas(tester, TestLibraryStore(_document(shape)));
    final session = canvasSession(tester)..setSelection(['shape']);
    await tester.pumpAndSettle();
    Color label() => tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!.p!.color!;
    final picker = find.byKey(const ValueKey('shape-label-color'));
    final reset = find.widgetWithText(TextButton, 'Use outline color');
    CanvasColor shown() => tester.widget<CanvasColorControl>(picker).color!;
    expect(label(), Colors.white);
    expect(shown(), const ExactColor(0xffffffff));
    expect(reset, findsNothing);

    // Hard to read, but it is the user's choice.
    final gray = find.descendant(of: picker, matching: find.byKey(const ValueKey('color-preset-Gray')));
    await tester.ensureVisible(gray);
    await tester.tap(gray);
    await tester.pumpAndSettle();
    expect(label(), CanvasPreset.gray.resolve(_light));
    expect(shown(), const PresetColor(CanvasPreset.gray));

    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect((session.element('shape')! as ShapeElementData).labelColor, isNull);
    expect(label(), Colors.white);

    session.editField((id: 'shape', field: EditorField.markdown));
    await tester.pumpAndSettle();
    final editor = find.byKey(const ValueKey('text-markdown-editor'));
    expect(tester.widget<TextField>(editor).style!.color, Colors.white);
    await pumpPastSave(tester);
  });

  test('a label keeps the outline color without a fill or while the fill leaves it readable', () {
    CanvasColor label(CanvasColor? fill) => shapeLabelColor(_dark, label: null, outline: _red, fill: fill);
    expect(label(null), _red);
    expect(label(const ExactColor(0x10ffffff)), _red);
    expect(label(const ExactColor(0xffffffff)), const ExactColor(0xff000000));

    const faint = ExactColor(0x40ff0000);
    expect(shapeLabelColor(_dark, label: null, outline: faint, fill: const ExactColor(0x00ffffff)), faint);
  });
}

CanvasDocument _document(ShapeElementData shape) =>
    CanvasDocument(background: CanvasBackgroundKind.plain, elements: [shape]);

ShapeElementData _shape() => ShapeElementData(
  id: 'shape',
  kind: ShapeKind.rectangle,
  position: const Offset(200, 200),
  size: const Size(200, 120),
  strokeColor: defaultCanvasColor,
  fillColor: null,
  strokeWidth: 2,
);
