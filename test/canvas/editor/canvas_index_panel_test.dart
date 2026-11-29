import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  final trigger = find.byTooltip('Open canvas index');
  final dismiss = find.byTooltip('Close canvas index');

  testWidgets('gates the panel by width and input, and resets on canvas change', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(899, 200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _session();
    await _show(tester, session);
    expect(trigger, findsNothing);

    tester.view.physicalSize = const Size(1000, 200);
    await tester.pumpAndSettle();
    expect(tester.getCenter(trigger).dx, lessThan(100));
    expect(tester.getCenter(trigger).dy, greaterThan(140));
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final collapse = find.byTooltip('Collapse First');
    final expand = find.byTooltip('Expand First');
    expect(find.text('Second'), findsOneWidget);
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
    expect(expand, findsOneWidget);

    await _show(tester, session, blocked: true);
    await tester.tap(expand, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);

    final next = _session();
    await _show(tester, next);
    expect(trigger, findsOneWidget);
    expect(dismiss, findsNothing);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);

    next
      ..setElementIndexLabel('a', '')
      ..setElementIndexLabel('b', '');
    await tester.pumpAndSettle();
    expect(trigger, findsNothing);
    expect(dismiss, findsNothing);
    next.setElementIndexLabel('a', 'Restored');
    await tester.pumpAndSettle();
    expect(trigger, findsOneWidget);
    expect(dismiss, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('moves a subtree by dragging and jumps without ending canvas editing or changing zoom', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 540);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _session()
      ..setActive('a')
      ..editField((id: 'a', field: EditorField.shapeText))
      ..setSelection(['a']);
    await _show(tester, session);
    final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller..updateScalebyDelta(-0.25);
    await tester.tap(trigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final oldOffset = grid.offset;
    final wheelPosition = tester.getCenter(find.text('First'));
    await tester.sendEventToBinding(PointerScrollEvent(position: wheelPosition, scrollDelta: const Offset(0, 80)));
    await tester.pumpAndSettle();
    expect(grid.offset, oldOffset);

    final a = find.text('First');
    final b = find.text('Second');
    final drag = await tester.startGesture(tester.getCenter(b), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(18, 0));
    await tester.pump();
    await drag.moveTo(tester.getCenter(a) - const Offset(0, 12));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(session.document.index.map((node) => node.elementId), ['b', 'a']);
    expect(grid.offset, oldOffset);

    final document = session.document;
    final zoom = grid.scale;
    await tester.tap(b, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final target = grid.getInfo('b');
    final center = target.gsPosition + target.childSize!.center(Offset.zero);
    expect((grid.offset + grid.canvasSize.center(Offset.zero) / zoom - center).distance, lessThan(0.01));
    expect(grid.scale, zoom);
    expect(session.activeId, 'a');
    expect(session.editing, (id: 'a', field: EditorField.shapeText));
    expect(session.selectedIds, {'a'});
    expect(session.document, same(document));
  });

  testWidgets('a pointer jump keeps the focused shape editor usable', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 540);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _session(secondPosition: const Offset(300, 140))
      ..setActive('a')
      ..editField((id: 'a', field: EditorField.shapeText));
    await _show(tester, session);
    final editor = find.byKey(const ValueKey('shape-text-editor'));
    final focus = tester.widget<TextField>(editor).focusNode!..requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.tap(trigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    expect(session.activeId, 'a');
    await tester.enterText(editor, 'Kept editing');
    expect((session.element('a')! as ShapeElementData).text, 'Kept editing');
  });

  testWidgets('does not recenter a Markdown target measured before the jump', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 540);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = testSession(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          TextElementData(
            id: 'note',
            position: const Offset(40, 40),
            width: 220,
            height: null,
            markdown: 'Short note',
            style: const TextNodeStyle(fontFamily: 'JetBrains Mono', background: BlockBackgroundKind.transparent),
          ),
        ],
        index: [CanvasIndexNode(elementId: 'note', label: 'Jump to note')],
      ),
    );
    await _show(tester, session);
    final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    final initial = grid.getInfo('note');
    final center = initial.gsPosition + initial.childSize!.center(Offset.zero);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jump to note'));
    await tester.pump();
    session.setMarkdown('note', 'Short note\n\n${'One paragraph.\n\n' * 6}');
    await tester.pumpAndSettle();
    expect(grid.getInfo('note').childSize!.height, greaterThan(initial.childSize!.height));
    expect((grid.offset + grid.canvasSize.center(Offset.zero) / grid.scale - center).distance, lessThan(0.01));
  });

  for (final replace in [false, true]) {
    testWidgets('stops an in-flight jump when ${replace ? 'the canvas switches' : 'the target is deleted'}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 540);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = _session();
      await _show(tester, session);
      final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
      final origin = grid.offset;
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final interrupted = grid.offset;
      expect(interrupted, isNot(origin));
      expect(interrupted.dx, lessThan(4500));
      if (replace) {
        await _show(tester, _session());
      } else {
        session.remove(['b']);
        await tester.pumpAndSettle();
      }
      expect(grid.offset, interrupted);
    });
  }
}

EditorSession _session({Offset secondPosition = const Offset(5000, 3000)}) => testSession(
  CanvasDocument(
    background: CanvasBackgroundKind.plain,
    elements: [
      for (final (id, position) in [('a', const Offset(80, 80)), ('b', secondPosition)])
        ShapeElementData(
          id: id,
          position: position,
          size: const Size(100, 100),
          kind: ShapeKind.rectangle,
          strokeColor: Colors.black,
          fillColor: Colors.white,
          strokeWidth: 2,
          text: 'Shape $id',
        ),
    ],
    index: [
      CanvasIndexNode(
        elementId: 'a',
        label: 'First',
        children: [CanvasIndexNode(elementId: 'b', label: 'Second')],
      ),
    ],
  ),
);

Future<void> _show(WidgetTester tester, EditorSession session, {bool blocked = false}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: starlessLightThemeData,
      home: Scaffold(
        body: CanvasView(
          session: session,
          attachmentStore: TestAttachmentStore(),
          chromeBuilder: (_, _, _) => const SizedBox.shrink(),
          onOpenLibrary: (_) async {},
          blocked: blocked,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
