// Verifies placement and canvas lifecycle of the multi-object selection popup.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/view/selection_popup.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  test('S28 places popup beside the group and inside the safe area', () {
    const window = Size(800, 600);
    const popup = Size(40, 228);
    const cases = [
      (
        label: 'room on the left',
        group: Rect.fromLTWH(200, 100, 300, 200),
        safeArea: EdgeInsets.zero,
        expected: Offset(150, 100),
      ),
      (
        label: 'neither side fits',
        group: Rect.fromLTWH(20, 100, 760, 200),
        safeArea: EdgeInsets.zero,
        expected: Offset(0, 100),
      ),
      (
        label: 'left safe area pushes to right',
        group: Rect.fromLTWH(60, 100, 200, 200),
        safeArea: EdgeInsets.fromLTRB(24, 20, 16, 30),
        expected: Offset(270, 100),
      ),
      (
        label: 'right safe area clamps inside',
        group: Rect.fromLTWH(780, 100, 100, 200),
        safeArea: EdgeInsets.fromLTRB(24, 20, 40, 30),
        expected: Offset(720, 100),
      ),
      (
        label: 'top and bottom safe area clamp',
        group: Rect.fromLTWH(200, 5, 100, 100),
        safeArea: EdgeInsets.fromLTRB(24, 20, 16, 30),
        expected: Offset(150, 20),
      ),
      (
        label: 'bottom safe area clamps',
        group: Rect.fromLTWH(200, 500, 100, 100),
        safeArea: EdgeInsets.fromLTRB(24, 20, 16, 30),
        expected: Offset(150, 342),
      ),
    ];

    for (final c in cases) {
      final layout = SelectionPopupLayout(group: c.group, safeArea: c.safeArea);
      expect(layout.getPositionForChild(window, popup), c.expected, reason: c.label);
    }
  });

  testWidgets('popup shows for two objects, follows zoom, hides off screen, and keeps selection on press', (
    tester,
  ) async {
    await _pumpBoxes(tester);

    final session = canvasSession(tester);
    final controller = canvasController(tester);
    final popup = find.byType(SelectionPopup);

    session.setSelection(['a']);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);

    session.setSelection(['a', 'b']);
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);
    expect(find.bySemanticsLabel('2 selected'), findsOneWidget);
    final initialTopLeft = tester.getTopLeft(popup);
    // Stroke inflates the 200..400, 150..230 boxes by 1 px.
    expect(initialTopLeft, const Offset(199 - SelectionPopupLayout.gap - 40, 149));

    controller.updateScalebyDelta(1, focalPoint: Offset.zero);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(popup), const Offset(398 - SelectionPopupLayout.gap - 40, 298));

    controller.scrollBy(const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);

    controller.scrollBy(const Offset(2000, 0));
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);

    await tester.tap(
      find.descendant(of: popup, matching: find.text('2')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(session.selectedIds, {'a', 'b'});
  });

  testWidgets('popup buttons arrange, duplicate and delete the selection', (tester) async {
    await _pumpBoxes(tester);
    final session = canvasSession(tester);
    Set<String> ids() => {for (final element in session.document.elements) element.id};
    Future<void> press(String tooltip) async {
      await tester.tap(find.descendant(of: find.byType(SelectionPopup), matching: find.byTooltip(tooltip)));
      await tester.pumpAndSettle();
    }

    session.setSelection(['a', 'b']);
    await tester.pumpAndSettle();
    await press('Arrange');
    expect(find.text('Bring to Front'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Bring to Front'), findsNothing);
    expect(session.selectedIds, {'a', 'b'});

    await press('Duplicate');
    final copies = ids().difference({'a', 'b'});
    expect(copies, hasLength(2));
    expect(session.selectedIds, copies);

    session.setSelection(['a', copies.first]);
    await tester.pumpAndSettle();
    await press('Delete');
    expect(ids(), {'b', copies.last});
    await pumpPastSave(tester);
  });

  testWidgets('a press on Delete ends when the selection changes', (tester) async {
    await _pumpBoxes(tester);
    final session = canvasSession(tester);
    session.insert([(session.element('a')! as ShapeElementData).copyWith(id: 'c', position: const Offset(500, 500))]);
    session.setSelection(['a', 'b']);
    await tester.pumpAndSettle();
    final delete = find.descendant(of: find.byType(SelectionPopup), matching: find.byTooltip('Delete'));
    final press = await tester.startGesture(tester.getCenter(delete), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await press.up();
    await tester.pumpAndSettle();
    expect(session.selectedIds, {'a', 'b', 'c'});
    expect(session.document.elements, hasLength(3));
    await pumpPastSave(tester);
  });
}

Future<void> _pumpBoxes(WidgetTester tester) async {
  setViewSize(tester, const Size(800, 600));
  ShapeElementData box(String id, Offset position) => ShapeElementData(
    id: id,
    position: position,
    size: const Size(80, 80),
    kind: ShapeKind.rectangle,
    strokeColor: defaultCanvasColor,
    fillColor: defaultCanvasColor,
    strokeWidth: 2,
  );
  await pumpCanvas(
    tester,
    TestCanvasStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [box('a', const Offset(200, 150)), box('b', const Offset(320, 150))],
      ),
    ),
  );
  await tester.pumpAndSettle();
}
