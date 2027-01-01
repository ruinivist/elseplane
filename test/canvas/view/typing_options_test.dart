/// Using an element's options and editing keys while typing in it.
///
/// Fields select everything on focus only on desktop, and re_editor reads the platform once per isolate,
/// so these tests need their own file and must all use a desktop platform.
library;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irondash_message_channel/irondash_message_channel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';
// The plugin exposes its test context only from the native implementation.
import 'package:super_native_extensions/src/native/context.dart';

import '../test_helpers.dart';

void main() {
  for (final field in _fields) {
    testWidgets('${field.name} pastes, undoes and redoes with the keys of every field', (tester) async {
      _mockClipboards(tester);
      await _open(tester, field);
      final focus = FocusManager.instance.primaryFocus!;
      _selectSome(focus);
      await tester.pump(const Duration(seconds: 1));

      // Text and Media read images and rich data as well, so they replace the field's own paste.
      final read = field.field == EditorField.markdown || field.field == EditorField.mediaUrl ? 'RI\nCH' : 'PLA\nIN';
      final singleLine = switch (field.field) {
        EditorField.title || EditorField.frameName || EditorField.mediaUrl => true,
        EditorField.markdown || EditorField.source => false,
      };
      final pasted = singleLine ? read.replaceAll('\n', '') : read;
      final once = 'w${pasted}ds';
      final twice = 'w$pasted${pasted}ds';
      for (final expected in [once, twice]) {
        await pressCommand(tester, LogicalKeyboardKey.keyV);
        await tester.pump(const Duration(seconds: 1));
        expect(_textOf(focus), expected);
      }

      await pressCommand(tester, LogicalKeyboardKey.keyZ, repeat: true);
      expect(_textOf(focus), 'words');
      await pressCommand(tester, LogicalKeyboardKey.keyY);
      expect(_textOf(focus), once, reason: 'Ctrl+Y');
      await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
      expect(_textOf(focus), twice, reason: 'Ctrl+Shift+Z');
      await _leave(tester);
    }, variant: _desktop);
  }

  for (final field in _fields.where((field) => field.options.isNotEmpty)) {
    testWidgets('every option returns to typing in ${field.name} with the selection kept', (tester) async {
      final session = await _open(tester, field);
      final focus = FocusManager.instance.primaryFocus;
      final selection = _selectSome(focus!);
      await tester.pump();

      for (final MapEntry(key: option, value: use) in field.options.entries) {
        final before = session.document;
        await use(tester);
        await tester.pumpAndSettle();
        expect(session.document, isNot(before), reason: '$option applies');
        expect(session.editing, (id: 'element', field: field.field), reason: option);
        expect(FocusManager.instance.primaryFocus, focus, reason: option);
        expect(selection(), _selected, reason: option);
      }
      await _leave(tester);
    }, variant: _desktop);
  }

  testWidgets('a slider drag while typing is one undo step, and Escape takes it back', (tester) async {
    final field = _fields.singleWhere((field) => field.name == 'a shape label');
    final session = await _open(tester, field);
    final focus = FocusManager.instance.primaryFocus;
    final selection = _selectSome(focus!);
    double width() => (session.element('element')! as ShapeElementData).strokeWidth;
    final original = width();
    final slider = tester.getCenter(find.byKey(const ValueKey('discrete-slider')));

    for (final escape in [true, false]) {
      final drag = await tester.startGesture(slider, kind: PointerDeviceKind.mouse);
      final seen = <double>{};
      for (var i = 0; i < 3; i++) {
        await drag.moveBy(const Offset(20, 0));
        await tester.pump();
        seen.add(width());
      }
      expect(seen, hasLength(greaterThan(1)));
      expect(seen, isNot(contains(original)));
      if (escape) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await drag.moveBy(const Offset(-20, 0));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(width(), escape ? original : seen.last);
      expect(session.editing, (id: 'element', field: field.field));
      expect(FocusManager.instance.primaryFocus, focus);
      expect(selection(), _selected);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(width(), original);
    await pumpPastSave(tester);
    await _leave(tester);
  }, variant: _desktop);

  testWidgets('a color field drag shows the restored color after Escape', (tester) async {
    final field = _fields.first;
    final session = await _open(tester, field);
    final original = session.document;
    final panel = find.byKey(const ValueKey('text-settings-panel'));
    await _tap(tester, find.descendant(of: panel, matching: find.byKey(const ValueKey('color-picker-toggle'))));
    final hex = find.descendant(of: panel, matching: find.byType(TextField));
    String shown() => tester.widget<TextField>(hex).controller!.text;
    final before = shown();
    final colors = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Saturation and brightness',
    );
    await tester.ensureVisible(colors);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(tester.getCenter(colors), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(20, 20));
    await tester.pump();
    expect(shown(), isNot(before));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await drag.moveBy(const Offset(20, 20));
    await drag.up();
    await tester.pumpAndSettle();
    expect(shown(), before);
    expect(session.document, original);
    await _leave(tester);
  }, variant: _desktop);

  testWidgets('a color picker opened while typing keeps focus in use and Delete from the element', (tester) async {
    final field = _fields.first;
    final session = await _open(tester, field);
    final picker = find.byKey(const ValueKey('text-settings-panel'));
    await _tap(tester, find.descendant(of: picker, matching: find.byKey(const ValueKey('color-picker-toggle'))));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(session.element('element'), isNotNull);
    expect(session.editing, (id: 'element', field: field.field));

    final hex = find.descendant(of: picker, matching: find.byType(TextField));
    await _tap(tester, hex);
    final before = session.document;
    tester.testTextInput.enterText('#112233');
    await tester.pumpAndSettle();
    expect(session.document, isNot(before));
    expect(tester.widget<TextField>(hex).focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(session.element('element'), isNotNull);
    expect(session.editing, (id: 'element', field: field.field));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(session.selectedIds, {'element'});
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(session.document, before);
    await _leave(tester);
  }, variant: _desktop);
}

// ---------- Fields and their options ----------

typedef _Use = Future<void> Function(WidgetTester tester);

typedef _Field = ({
  String name,
  CanvasElementData element,
  EditorField field,
  _Use open,
  Map<String, _Use> options,
});

const _center = Offset(600, 300);

final _code = CodeElementData(
  id: 'element',
  position: const Offset(400, 200),
  size: const Size(400, 240),
  language: CodeLanguage.dart,
  source: 'words',
  title: 'words',
  showLineNumbers: false,
);

final List<_Field> _fields = [
  (
    name: 'a Text',
    element: TextElementData(
      id: 'element',
      position: const Offset(500, 270),
      size: const Size(200, 60),
      markdown: 'words',
      style: const TextNodeStyle(fontFamily: 'Saved font'),
    ),
    field: EditorField.markdown,
    open: (tester) => clickAt(tester, _center),
    options: {
      'font': _chooseFont('text-font-select'),
      'size': _choose('text-font-size-select', '24'),
      'color': _press('color-preset-Red'),
      'background': _choose('text-background-select', 'Glass'),
      'Outline item': (tester) => _tap(tester, find.text('Outline item')),
    },
  ),
  (
    name: 'Code source',
    element: _code,
    field: EditorField.source,
    open: (tester) => clickAt(tester, _center),
    options: {
      'language': (tester) async {
        await _tap(tester, find.byKey(const ValueKey('code-language-picker')));
        await _tap(tester, find.widgetWithText(MenuItemButton, 'Python'));
      },
      'line numbers': _press('code-show-line-numbers'),
      'background': _choose('code-background-select', 'Glass'),
    },
  ),
  (
    name: 'a Code title',
    element: _code,
    field: EditorField.title,
    open: (tester) => doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('code-title-text')))),
    options: {'background': _choose('code-background-select', 'Glass')},
  ),
  (
    name: 'a shape label',
    element: ShapeElementData(
      id: 'element',
      position: const Offset(500, 200),
      size: const Size(200, 200),
      kind: ShapeKind.rectangle,
      strokeColor: const ExactColor(0xff000000),
      strokeWidth: 2,
      text: 'words',
      labelFontFamily: 'Saved font',
      fillColor: null,
    ),
    field: EditorField.markdown,
    open: (tester) => doubleClickAt(tester, _center),
    options: {
      'kind': _press('shape-option-ellipse'),
      'outline': _press('color-preset-Red', within: 'shape-outline-color'),
      'fill': _press('color-preset-Red', within: 'shape-fill-color'),
      'no fill': _press('shape-fill-none'),
      'width': _press('discrete-slider'),
      'font': _chooseFont('shape-label-font-select'),
      'size': _choose('shape-label-size-select', '24'),
      'text color': _press('color-preset-Blue', within: 'shape-label-color'),
      'outline color': (tester) => _tap(tester, find.text('Use outline color')),
    },
  ),
  (
    name: 'a frame name',
    element: const FrameElementData(
      id: 'element',
      position: Offset(400, 200),
      size: Size(400, 200),
      name: 'words',
      color: ExactColor(0xff000000),
    ),
    field: EditorField.frameName,
    open: (tester) => doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('frame-name-preview')))),
    options: {
      'color': _press('color-preset-Red'),
      'Outline item': (tester) => _tap(tester, find.text('Outline item')),
      'Fit to contents': (tester) => _tap(tester, find.text('Fit to contents')),
    },
  ),
  (
    name: 'a PDF title',
    element: MediaElementData(
      id: 'element',
      position: const Offset(400, 100),
      width: 400,
      url: 'attachments/00000000-0000-4000-8000-000000000000.pdf',
      pdf: newPdfView('words'),
    ),
    field: EditorField.title,
    open: (tester) => doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('pdf-title-text')))),
    options: const {},
  ),
  (
    name: 'a media URL',
    element: MediaElementData(id: 'element', position: const Offset(400, 300), width: 400, url: ''),
    field: EditorField.mediaUrl,
    open: (tester) async {
      await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('media-url-field'))));
      tester.testTextInput.enterText('words');
    },
    options: const {},
  ),
];

_Use _press(String key, {String? within}) => (tester) {
  final control = find.byKey(ValueKey(key));
  return _tap(tester, within == null ? control : find.descendant(of: find.byKey(ValueKey(within)), matching: control));
};

_Use _choose(String select, String label) => (tester) async {
  await _press('select-trigger', within: select)(tester);
  await _tap(tester, find.widgetWithText(MenuItemButton, label));
};

_Use _chooseFont(String select) => (tester) async {
  await _press('searchable-select-trigger', within: select)(tester);
  tester.testTextInput.enterText(defaultFontFamily);
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
};

// ---------- Helpers ----------

final _desktop = TargetPlatformVariant.only(TargetPlatform.linux);

const _selected = (1, 3);

/// Selects part of the focused field and returns a reader of its selection.
(int, int) Function() _selectSome(FocusNode focus) {
  if (focus.context!.findAncestorWidgetOfExactType<CodeEditor>()?.controller case final code?) {
    code.selection = CodeLineSelection(
      baseIndex: 0,
      baseOffset: _selected.$1,
      extentIndex: 0,
      extentOffset: _selected.$2,
    );
    return () => (code.selection.baseOffset, code.selection.extentOffset);
  }
  final text = focus.context!.findAncestorWidgetOfExactType<EditableText>()!.controller
    ..selection = TextSelection(baseOffset: _selected.$1, extentOffset: _selected.$2);
  return () => (text.selection.baseOffset, text.selection.extentOffset);
}

String _textOf(FocusNode focus) =>
    focus.context!.findAncestorWidgetOfExactType<CodeEditor>()?.controller?.text ??
    focus.context!.findAncestorWidgetOfExactType<EditableText>()!.controller.text;

/// Gives Flutter's plain clipboard and the rich one behind `SystemClipboard` different text.
void _mockClipboards(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? const {'text': 'PLA\nIN'} : null,
  );
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  (superNativeExtensionsContext as MockMessageChannelContext)
    ..registerMockMethodCallHandler(
      'ClipboardReader',
      (call) async => {'handle': 1, 'finalizableHandle': FinalizableHandle(1)},
    )
    ..registerMockMethodCallHandler(
      'DataReaderManager',
      (call) async => switch (call.method) {
        'getItems' => <int>[1],
        'getItemInfo' => {
          'items': [
            {
              'handle': 1,
              'formats': ['text/plain'],
              'synthesizedFormats': <String>[],
              'readVirtualFileFormats': <String>[],
              'copyVirtualFileFormats': <String>[],
            },
          ],
        },
        'getItemData' => 'RI\nCH',
        _ => null,
      },
    );
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await clickAt(tester, tester.getCenter(target));
}

Future<EditorSession> _open(WidgetTester tester, _Field field) async {
  setViewSize(tester, const Size(1400, 1100));
  await pumpCanvas(
    tester,
    TestLibraryStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          field.element,
          if (field.element is FrameElementData)
            ShapeElementData(
              id: 'member',
              position: const Offset(500, 270),
              size: const Size.square(60),
              kind: ShapeKind.rectangle,
              strokeColor: const ExactColor(0xff000000),
              strokeWidth: 2,
              fillColor: null,
              frameId: 'element',
            ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
  await field.open(tester);
  final session = canvasSession(tester);
  expect(session.editing, (id: 'element', field: field.field));
  return session;
}

/// Stops re_editor's caret timer.
Future<void> _leave(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump(const Duration(milliseconds: 100));
}
