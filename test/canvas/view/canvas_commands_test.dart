// Runs each canvas command from every menu, key, popup and button that offers it.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/view/selection_popup.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

typedef _Act = Future<void> Function(WidgetTester tester);

void main() {
  _Act menu(String label, {Offset at = const Offset(590, 290), List<String> path = const []}) => (tester) async {
    await tester.tapAt(at, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    for (final submenu in path) {
      Focus.of(tester.element(find.text(submenu))).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(MenuItemButton, label));
  };
  _Act keys(LogicalKeyboardKey key, {bool shift = false}) =>
      (tester) => pressCommand(tester, key, shift: shift);
  _Act popup(String tooltip) =>
      (tester) => tester.tap(find.descendant(of: find.byType(SelectionPopup), matching: find.byTooltip(tooltip)));
  _Act button(String key) =>
      (tester) => tester.tap(find.byKey(ValueKey(key)), kind: PointerDeviceKind.mouse);

  const border = Offset(112, 330);
  const inFrame = Offset(260, 290);
  const text = Offset(700, 560);
  testWidgets('every command is one undo step from every place that offers it', (tester) async {
    setViewSize(tester, const Size(1200, 800));
    await pumpCanvas(tester, TestLibraryStore(_document), writeClipboardText: (_) async {});
    final session = canvasSession(tester);
    for (final (name, ids, act) in <(String, Set<String>, _Act)>[
      ('Delete in the menu', {'b'}, menu('Delete')),
      ('Delete key', {'b'}, (tester) => tester.sendKeyEvent(LogicalKeyboardKey.delete)),
      ('Delete in the popup', {'b', 'c'}, popup('Delete')),
      ('Delete button', {'b'}, button('shape-block-delete-control')),
      ('Arrange in the menu', {'b'}, menu('Bring to Front', path: ['Arrange'])),
      ('Auto in the Arrange menu', {'b'}, menu('Auto', path: ['Arrange'])),
      ('Arrange keys', {'b'}, keys(LogicalKeyboardKey.bracketRight, shift: true)),
      ('Lock in the menu', {'b'}, menu('Lock')),
      ('Lock keys', {'b'}, keys(LogicalKeyboardKey.keyL, shift: true)),
      ('Lock in the popup', {'b', 'c'}, popup('Lock')),
      ('Lock button', {'b'}, button('shape-block-lock-control')),
      ('Frame selection in the menu', {'b'}, menu('Frame selection')),
      ('Frame selection keys', {'b'}, keys(LogicalKeyboardKey.keyG)),
      ('Frame selection in the popup', {'b', 'c'}, popup('Frame selection')),
      ('Ungroup in the menu', {'f'}, menu('Ungroup', at: border)),
      ('Ungroup keys', {'f'}, keys(LogicalKeyboardKey.keyG, shift: true)),
      ('Move to in the menu', {'b'}, menu('Section', path: ['Frame', 'Move to'])),
      ('Remove from frame in the menu', {'a'}, menu('Remove from frame', at: inFrame, path: ['Frame'])),
      ('Auto in the Frame menu', {'a'}, menu('Auto', at: inFrame, path: ['Frame'])),
      ('Fit in the menu', {'f'}, menu('Fit to contents', at: border)),
      ('Fit in the options', {'f'}, (tester) => tester.tap(find.text('Fit to contents'))),
      ('Convert in the menu', {'t'}, menu('Convert to code', at: text)),
      ('Duplicate keys', {'b'}, keys(LogicalKeyboardKey.keyD)),
      ('Duplicate in the popup', {'b', 'c'}, popup('Duplicate')),
      ('Cut in the menu', {'f'}, menu('Cut', at: border)),
      ('Cut keys', {'f'}, keys(LogicalKeyboardKey.keyX)),
    ]) {
      session.setSelection(ids);
      await tester.pumpAndSettle();
      await act(tester);
      await tester.pumpAndSettle();
      expect(session.document.elements, isNot(_document.elements), reason: name);
      session.undo();
      await tester.pumpAndSettle();
      expect(session.document.elements, _document.elements, reason: name);
      expect(session.document.outline, _document.outline, reason: name);
    }
    await pumpPastSave(tester);
  });

  testWidgets('commands wait until the button of a canceled drag is released', (tester) async {
    setViewSize(tester, const Size(1200, 800));
    await pumpCanvas(tester, TestLibraryStore(_document));
    final session = canvasSession(tester)..setSelection({'b'});
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(const Offset(590, 290), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(40, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(session.selectedIds, {'b'});
    Future<void> press() async {
      await pressCommand(tester, LogicalKeyboardKey.bracketRight, shift: true);
      await pressCommand(tester, LogicalKeyboardKey.keyD);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    }

    await press();
    expect(session.document.elements, _document.elements);
    await drag.up();
    await press();
    expect(
      session.document.elements.map((element) => element.id),
      ['f', 'a', 'c', 't', 'b'],
      reason: 'b came to the front, then its copy was added and deleted',
    );
    await pumpPastSave(tester);
  });
}

ShapeElementData _shape(String id, Offset position, {String? frameId}) => ShapeElementData(
  id: id,
  position: position,
  size: const Size(80, 80),
  kind: ShapeKind.rectangle,
  strokeColor: defaultCanvasColor,
  fillColor: defaultCanvasColor,
  strokeWidth: 2,
  autoArrange: false,
  frameId: frameId,
  autoFrame: false,
);

final _document = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    const FrameElementData(
      id: 'f',
      name: 'Section',
      position: Offset(110, 200),
      size: Size(300, 230),
      color: defaultCanvasColor,
    ),
    _shape('a', const Offset(220, 250), frameId: 'f'),
    _shape('b', const Offset(550, 250)),
    _shape('c', const Offset(750, 250)),
    TextElementData(
      id: 't',
      position: const Offset(600, 500),
      size: const Size(200, 120),
      markdown: 'Body',
      style: const TextNodeStyle(fontFamily: 'Inter'),
    ),
  ],
  outline: [
    CanvasOutlineNode(elementId: 'f'),
    CanvasOutlineNode(elementId: 't'),
  ],
);
