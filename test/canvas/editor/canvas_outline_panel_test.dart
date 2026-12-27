import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_chrome.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_outline_panel.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  final trigger = find.byTooltip('Open outline');
  final dismiss = find.byTooltip('Close outline');

  testWidgets('frame rows use live names and jump to body center without activation', (tester) async {
    _setViewport(tester);
    const frame = FrameElementData(
      id: 'frame',
      position: Offset(8000, 3500),
      size: Size(1500, 900),
      color: Color(0xff000000),
    );
    final session = testSession(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [frame],
        outline: [CanvasOutlineNode(elementId: 'frame')],
      ),
    );
    await _show(tester, session);
    expect(_row('Untitled frame'), findsOneWidget);
    session.setFrameName('frame', 'Overview');
    final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller..updateScalebyDelta(-0.25);
    await tester.pumpAndSettle();
    await tester.tap(_row('Overview'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_row('Overview'), findsOneWidget);
    expect(grid.scale, 0.75);
    expect(
      (grid.offset + grid.canvasSize.center(Offset.zero) / grid.scale - (frame.position & frame.size).center).distance,
      lessThan(0.01),
    );
    expect(session.activeId, isNull);
    expect(session.selectedIds, isEmpty);
  });

  test('labels use only the first nonblank line and strip hashes only from headings', () {
    for (final (source, label) in [
      ('# C#', 'C#'),
      ('# Issue #42', 'Issue #42'),
      ('# ###\nNext line', 'Untitled'),
      ('Topic ###', 'Topic ###'),
      (' \r\n\t\r   ### **Topic**\t### ', 'Topic'),
      ('# _Features?_', 'Features?'),
      ('_Features?_', 'Features?'),
      ('Intro with _emphasis_\n\n# Later heading', 'Intro with emphasis'),
      ('- _Features?_\n# Later heading', '- Features?'),
      ('---\n# Later heading', '---'),
      (r'# build_id \_draft\_ _unfinished', 'build_id _draft_ _unfinished'),
      ('# `build_id` [Guide](guide.md)', 'build_id Guide'),
      ('# **![Diagram](diagram.png)**', 'Diagram'),
      ('####### Too many hashes ###', '####### Too many hashes ###'),
      ('    # Indented ###', '# Indented ###'),
      ('\r\n \r', 'Untitled'),
    ]) {
      expect(canvasOutlineLabel(source), label, reason: source);
    }
  });

  testWidgets('gates the panel by width and input, and resets on canvas change', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(899, 200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _session();
    await _show(tester, session);
    expect(trigger, findsNothing);
    expect(dismiss, findsNothing);

    tester.view.physicalSize = const Size(900, 200);
    await tester.pumpAndSettle();
    expect(trigger, findsNothing);
    expect(dismiss.hitTestable(), findsOneWidget);
    final collapse = find.byTooltip('Collapse First');
    final expand = find.byTooltip('Expand First');
    expect(_row('Second'), findsOneWidget);
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(_row('Second'), findsNothing);
    expect(expand, findsOneWidget);

    await _show(tester, session, blocked: true);
    await tester.tap(expand, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(_row('Second'), findsNothing);

    await _show(tester, session);
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    expect(trigger, findsOneWidget);
    session.setMarkdown('a', '# Updated first');
    await tester.pumpAndSettle();
    expect(trigger, findsOneWidget);
    expect(dismiss, findsNothing);

    final next = _session();
    await _show(tester, next);
    expect(trigger, findsNothing);
    expect(dismiss, findsOneWidget);
    expect(_row('Second'), findsOneWidget);

    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    next
      ..setElementInOutline('a', included: false)
      ..setElementInOutline('b', included: false);
    await tester.pumpAndSettle();
    expect(trigger, findsNothing);
    expect(dismiss, findsNothing);
    final previousFocus = FocusManager.instance.primaryFocus;
    next.setElementInOutline('a', included: true);
    await tester.pumpAndSettle();
    expect(trigger, findsNothing);
    expect(dismiss, findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(previousFocus));
    expect(tester.takeException(), isNull);
  });

  testWidgets('root labels align with the title and only descendants indent', (tester) async {
    _setViewport(tester);
    await _show(tester, _session(withThird: true));

    final titleX = tester.getTopLeft(_row('Outline')).dx;
    expect(tester.getTopLeft(_row('First')).dx, titleX);
    expect(tester.getTopLeft(_row('Third')).dx, titleX);
    expect(tester.getTopLeft(_row('Second')).dx, greaterThan(titleX));
    final jump = find.ancestor(of: _row('Third'), matching: find.byType(InkWell)).first;
    expect(tester.getTopLeft(jump).dx, lessThan(titleX));
    expect(tester.getTopLeft(find.byTooltip('Collapse First')).dx, greaterThan(tester.getTopRight(_row('First')).dx));
  });

  testWidgets('keyboard activation hands off focus; Escape preserves the panel and selection', (tester) async {
    _setViewport(tester);
    final session = _session()..setSelection(['a']);
    await _show(tester, session);
    final closeFocus = _buttonFocus(tester, dismiss);
    expect(closeFocus.hasFocus, isFalse);
    closeFocus.requestFocus();
    await tester.pump();
    expect(closeFocus.hasPrimaryFocus, isTrue);

    session.setMarkdown('a', '## _Live heading_ ###');
    await tester.pump();
    expect(_row('Live heading'), findsOneWidget);
    expect(_row('First'), findsNothing);
    expect(_row('Second'), findsOneWidget);

    const intro = 'An introductory line long enough to overflow the outline panel width';
    session.setMarkdown('a', '$intro\n\n# Later heading');
    await tester.pump();
    final label = tester.widget<Text>(_row(intro));
    expect(label.maxLines, 1);
    expect(label.overflow, TextOverflow.ellipsis);
    expect(_row('Later heading'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dismiss, findsOneWidget);
    expect(session.selectedIds, {'a'});
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(dismiss, findsNothing);
    expect(_buttonFocus(tester, trigger).hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(session.selectedIds, isEmpty);

    _buttonFocus(tester, trigger).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_buttonFocus(tester, dismiss).hasPrimaryFocus, isTrue);
    session
      ..setElementInOutline('a', included: false)
      ..setElementInOutline('b', included: false);
    await tester.pumpAndSettle();
    expect(dismiss, findsNothing);
    expect(trigger, findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Canvas');
    expect(session.editing, isNull);
  });

  testWidgets('fixed header stays below notifications and wheel input stays inside Outline', (tester) async {
    _setViewport(tester, height: 180);
    final session = _session(withThird: true);
    const notification = SizedBox(key: ValueKey('notification'), width: 200, height: 12);
    await _show(tester, session, notification: notification);
    expect(dismiss.hitTestable(), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(CanvasOutlinePanel)).dy,
      greaterThan(tester.getBottomLeft(find.byWidget(notification)).dy),
    );
    final rows = find.descendant(of: find.byType(CanvasOutlinePanel), matching: find.byType(Scrollable));
    final position = tester.state<ScrollableState>(rows).position;
    expect(position.maxScrollExtent, greaterThan(0));
    final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    final offset = grid.offset;
    final zoom = grid.scale;
    for (final delta in [-100.0, 1000.0, 100.0]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: tester.getCenter(rows), scrollDelta: Offset(0, delta)),
      );
      await tester.pumpAndSettle();
      expect(grid.offset, offset);
      expect(grid.scale, zoom);
      expect(dismiss.hitTestable(), findsOneWidget);
    }
    expect(position.pixels, position.maxScrollExtent);
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    expect(trigger, findsOneWidget);
    tester.view.physicalSize = const Size(1000, 105);
    await tester.pumpAndSettle();
    expect(trigger, findsNothing);
    expect(dismiss, findsNothing);
    tester.view.physicalSize = const Size(1000, 180);
    await tester.pumpAndSettle();
    expect(trigger, findsOneWidget);
    expect(dismiss, findsNothing);
  });

  testWidgets('a drop blocked in flight cannot move or expand its target; an accepted inside drop can', (tester) async {
    _setViewport(tester);
    final session = _session(withThird: true);
    await _show(tester, session);
    await tester.tap(find.byTooltip('Collapse First'));
    await tester.pumpAndSettle();
    final before = session.document;

    Future<TestGesture> dragThirdIntoFirst() async {
      final drag = await tester.startGesture(tester.getCenter(_row('Third')), kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(18, 0));
      await tester.pump();
      await drag.moveTo(tester.getCenter(_row('First')));
      await tester.pump();
      return drag;
    }

    final interrupted = await dragThirdIntoFirst();
    await _show(tester, session, blocked: true);
    await interrupted.up();
    await tester.pumpAndSettle();
    expect(session.document, same(before));
    expect(find.byTooltip('Expand First'), findsOneWidget);

    await _show(tester, session);
    final reopened = await dragThirdIntoFirst();
    await _show(tester, session, blocked: true);
    await _show(tester, session);
    await reopened.moveBy(const Offset(0, 1));
    await reopened.up();
    await tester.pumpAndSettle();
    expect(session.document, same(before));
    expect(find.byTooltip('Expand First'), findsOneWidget);

    final accepted = await dragThirdIntoFirst();
    await accepted.up();
    await tester.pumpAndSettle();
    expect(session.document.outline.single.children.map((node) => node.elementId), ['b', 'c']);
    expect(find.byTooltip('Collapse First'), findsOneWidget);
    expect(_row('Second'), findsOneWidget);

    await tester.tap(find.byTooltip('Collapse First'));
    await tester.pumpAndSettle();
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    session
      ..setElementInOutline('b', included: false)
      ..setElementInOutline('c', included: false);
    await tester.pump();
    session
      ..setElementInOutline('b', included: true)
      ..moveOutlineNode('b', 'a', CanvasOutlineDropPosition.inside);
    await tester.pump();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(_row('Second'), findsOneWidget);
  });

  for (final media in [false, true]) {
    testWidgets('pointer use preserves the focused ${media ? 'media URL' : 'Markdown'} editor', (tester) async {
      _setViewport(tester);
      const id = 'editor';
      const position = Offset(480, 180);
      final session = _session(
        secondPosition: const Offset(300, 140),
        editor: media
            ? MediaElementData(id: id, position: position, width: 180, url: '')
            : TextElementData(
                id: id,
                position: position,
                width: 180,
                height: 100,
                markdown: 'Editing',
                style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
              ),
      )..setActive(id);
      if (!media) session.editField((id: id, field: EditorField.markdown));
      await _show(tester, session);
      await tester.tap(dismiss, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final editor = find.byKey(ValueKey(media ? 'media-url-field' : 'text-markdown-editor'));
      final field = tester.widget<TextField>(editor);
      field.focusNode!.requestFocus();
      await tester.pump();
      const draft = 'Editing draft';
      await tester.enterText(editor, draft);
      await tester.tap(trigger, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(_row('Second'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(dismiss, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(field.focusNode!.hasPrimaryFocus, isTrue);
      expect(field.controller!.text, draft);
      expect(session.activeId, id);
      expect(session.editing, (id: id, field: media ? EditorField.mediaUrl : EditorField.markdown));
      if (media) expect((session.element(id)! as MediaElementData).url, isEmpty);
    });
  }

  testWidgets('moves a subtree by dragging and jumps without ending canvas editing or changing zoom', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 540);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _session()
      ..setActive('editor')
      ..editField((id: 'editor', field: EditorField.shapeText))
      ..setSelection(['editor']);
    await _show(tester, session);
    final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller..updateScalebyDelta(-0.25);
    await tester.pumpAndSettle();
    final oldOffset = grid.offset;
    final wheelPosition = tester.getCenter(_row('First'));
    await tester.sendEventToBinding(PointerScrollEvent(position: wheelPosition, scrollDelta: const Offset(0, 80)));
    await tester.pumpAndSettle();
    expect(grid.offset, oldOffset);

    final a = _row('First');
    final b = _row('Second');
    final drag = await tester.startGesture(tester.getCenter(b), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(18, 0));
    await tester.pump();
    await drag.moveTo(tester.getCenter(a) - const Offset(0, 12));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(session.document.outline.map((node) => node.elementId), ['b', 'a']);
    expect(grid.offset, oldOffset);

    final document = session.document;
    final zoom = grid.scale;
    await tester.tap(b, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final target = grid.getInfo('b');
    final center = target.gsPosition + target.childSize!.center(Offset.zero);
    expect((grid.offset + grid.canvasSize.center(Offset.zero) / zoom - center).distance, lessThan(0.01));
    expect(grid.scale, zoom);
    expect(session.activeId, 'editor');
    expect(session.editing, (id: 'editor', field: EditorField.shapeText));
    expect(session.selectedIds, {'editor'});
    expect(session.document.viewport, (offset: grid.offset, scale: zoom));
    expect(session.document.copyWith(viewport: document.viewport), document);
  });

  testWidgets('a pointer jump keeps the focused shape editor usable', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 540);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = _session(secondPosition: const Offset(300, 140))
      ..setActive('editor')
      ..editField((id: 'editor', field: EditorField.shapeText));
    await _show(tester, session);
    final editor = find.byKey(const ValueKey('shape-text-editor'));
    final focus = tester.widget<TextField>(editor).focusNode!..requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.tap(_row('Second'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    expect(session.activeId, 'editor');
    await tester.enterText(editor, 'Kept editing');
    expect((session.element('editor')! as ShapeElementData).text, 'Kept editing');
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
        outline: [CanvasOutlineNode(elementId: 'note')],
      ),
    );
    await _show(tester, session);
    final grid = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    final initial = grid.getInfo('note');
    final center = initial.gsPosition + initial.childSize!.center(Offset.zero);
    await tester.tap(_row('Short note'));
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
      await tester.tap(_row('Second'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final interrupted = grid.offset;
      expect(interrupted, isNot(origin));
      expect(interrupted.dx, lessThan(4500));
      if (replace) {
        const incoming = (offset: Offset(30, -20), scale: 1.5);
        await _show(tester, _session()..setViewport(incoming));
        expect((offset: grid.offset, scale: grid.scale), incoming);
      } else {
        session.remove(['b']);
        await tester.pumpAndSettle();
        expect(grid.offset, interrupted);
      }
    });
  }
}

Finder _row(String label) => find.descendant(of: find.byType(CanvasOutlinePanel), matching: find.text(label));

FocusNode _buttonFocus(WidgetTester tester, Finder tooltip) =>
    tester.widget<IconButton>(find.ancestor(of: tooltip, matching: find.byType(IconButton)).first).focusNode!;

void _setViewport(WidgetTester tester, {double height = 540}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(1000, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

EditorSession _session({
  Offset secondPosition = const Offset(5000, 3000),
  CanvasElementData? editor,
  bool withThird = false,
}) => testSession(
  CanvasDocument(
    background: CanvasBackgroundKind.plain,
    elements: [
      for (final (id, position, label) in [
        ('a', const Offset(260, 80), 'First'),
        ('b', secondPosition, 'Second'),
        if (withThird) ('c', const Offset(250, 260), 'Third'),
      ])
        TextElementData(
          id: id,
          position: position,
          width: textNodeMinimumWidth,
          height: 100,
          markdown: '# $label',
          style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
        ),
      editor ??
          ShapeElementData(
            id: 'editor',
            position: const Offset(480, 180),
            size: const Size(100, 100),
            kind: ShapeKind.rectangle,
            strokeColor: Colors.black,
            fillColor: Colors.white,
            strokeWidth: 2,
            text: 'Shape',
          ),
    ],
    outline: [
      CanvasOutlineNode(
        elementId: 'a',
        children: [CanvasOutlineNode(elementId: 'b')],
      ),
      if (withThird) CanvasOutlineNode(elementId: 'c'),
    ],
  ),
);

Future<void> _show(WidgetTester tester, EditorSession session, {bool blocked = false, Widget? notification}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: starlessLightThemeData,
      home: Scaffold(
        body: CanvasView(
          session: session,
          attachmentStore: TestAttachmentStore(),
          chromeBuilder: (_, _, _, outline) => CanvasChrome(
            title: const CanvasTitle(path: ['Canvas']),
            toolbar: const SizedBox(width: 160, height: 40),
            settingsButton: const SizedBox(width: 40, height: 40),
            toolOptions: null,
            outline: outline,
            notification: notification,
          ),
          onOpenLibrary: (_) async {},
          blocked: blocked,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
