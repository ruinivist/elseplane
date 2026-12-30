import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/editor/widgets/selection_popup.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/context_menu.dart';
import 'package:elseplane/ui/common/glass_surface.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../test_helpers.dart';

const frame = FrameElementData(id: 'f', position: Offset(260, 200), size: Size(300, 250), color: defaultCanvasColor);
final shape = ShapeElementData(
  id: 's',
  position: const Offset(80, 250),
  size: const Size(70, 70),
  kind: ShapeKind.rectangle,
  strokeColor: defaultCanvasColor,
  fillColor: defaultCanvasColor,
  strokeWidth: 2,
);
Future<EditorSession> mount(WidgetTester tester, List<CanvasElementData> elements) async {
  await pumpCanvas(
    tester,
    TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements)),
  );
  await tester.pumpAndSettle();
  return canvasSession(tester);
}

bool highlighted(WidgetTester tester) => tester.widget<FrameElementView>(find.byType(FrameElementView)).highlight;

void main() {
  testWidgets('frame settings toggle Outline and gate Fit', (tester) async {
    final session = await mount(tester, [frame])
      ..setSelection(['f']);
    await tester.pumpAndSettle();
    TextButton fit() => tester.widget(find.widgetWithText(TextButton, 'Fit to contents'));
    expect(fit().onPressed, isNull);
    expect(find.text('Name'), findsNothing);
    expect(find.text('Ungroup'), findsNothing);
    for (final included in [true, false]) {
      await tester.tap(find.text('Outline item'));
      await tester.pumpAndSettle();
      expect(session.isElementInOutline('f'), included);
    }
    session
      ..insert([shape.copyWith(frameId: 'f')])
      ..setSelection(['f']);
    await tester.pumpAndSettle();
    expect(fit().onPressed, isNotNull);
    session.toggleLock({'f'});
    await tester.pumpAndSettle();
    expect(fit().onPressed, isNull);
  });

  testWidgets('picking a frame color previews on the border and is one undo step', (tester) async {
    final session = await mount(tester, [frame])
      ..setSelection(['f']);
    await tester.pumpAndSettle();
    CanvasColor saved() => (session.element('f')! as FrameElementData).color;
    void expectBorder(CanvasColor color) => expect(
      find.descendant(of: find.byType(FrameElementView), matching: find.byType(CustomPaint)).first,
      paints
        ..path(style: PaintingStyle.fill)
        ..path(
          style: PaintingStyle.stroke,
          color: color.resolve(BTheme.of(tester.element(find.byType(FrameElementView))).colors),
        ),
    );

    await tester.tap(find.byKey(const ValueKey('color-picker-toggle')));
    await tester.pumpAndSettle();
    final field = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Saturation and brightness',
    );
    final drag = await tester.startGesture(tester.getCenter(field), kind: PointerDeviceKind.mouse);
    final seen = <CanvasColor>{frame.color};
    for (var i = 0; i < 3; i++) {
      await drag.moveBy(const Offset(20, 20));
      await tester.pump();
      expect(seen.add(saved()), isTrue);
      expectBorder(saved());
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(saved(), seen.last);

    session.undo();
    await tester.pumpAndSettle();
    expect(session.element('f'), frame);
    expectBorder(frame.color);
  });

  testWidgets('frame title fits its full name until capped by the frame width', (tester) async {
    final session = await mount(tester, [frame]);
    final tab = find.byType(BlockTitleTab);
    final field = find.descendant(of: tab, matching: find.byType(EditableText));
    FrameGeometry currentGeometry() {
      final view = tester.widget<FrameElementView>(find.byType(FrameElementView));
      return frameLayout(tester.element(tab), view.frame, view.resources);
    }

    for (final name in ['', '   ']) {
      session.setFrameName('f', name);
      await tester.pumpAndSettle();
      expect(tester.getSize(tab), currentGeometry().tab.size, reason: 'name="$name"');
      expect(find.descendant(of: tab, matching: find.text('Untitled')), findsOneWidget);
      expect(find.descendant(of: tab, matching: find.byType(TextFormField)), findsNothing);
    }
    session.setFrameName('f', 'A');
    await tester.pumpAndSettle();
    expect(tester.getSize(tab), currentGeometry().tab.size);
    expect(find.descendant(of: tab, matching: find.byType(TextFormField)), findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, 'A');
    expect(find.descendant(of: find.byType(FrameElementView), matching: find.byType(GlassSurface)), findsNothing);
    expect(find.descendant(of: find.byType(FrameElementView), matching: find.byType(BackdropFilter)), findsNothing);

    const name = 'fsdffsdfsdfsdf';
    session.setFrameName('f', name);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field).controller.text, name);
    final unlocked = currentGeometry();
    expect(tester.getSize(tab), unlocked.tab.size);
    expect(tester.getSize(tab).width, lessThan(frame.size.width));
    expect(tester.state<EditableTextState>(field).renderEditable.maxScrollExtent, 0);

    await doubleClickAt(tester, const Offset(285, 180));
    await tester.pumpAndSettle();
    expect(session.editing, (id: 'f', field: EditorField.frameName));
    expect(tester.getSize(tab), currentGeometry().tab.size);
    expect(tester.state<EditableTextState>(field).renderEditable.maxScrollExtent, 0);
    session.endTyping();
    await tester.pumpAndSettle();

    session.toggleLock({'f'});
    await tester.pumpAndSettle();
    final locked = currentGeometry();
    expect(find.descendant(of: tab, matching: find.byIcon(LucideIcons.lock)), findsOneWidget);
    expect(locked.tab.width, greaterThan(unlocked.tab.width));
    expect(tester.getSize(tab), locked.tab.size);
    expect(tester.state<EditableTextState>(field).renderEditable.maxScrollExtent, 0);

    session
      ..toggleLock({'f'})
      ..setFrameName('f', 'a' * 100);
    await tester.pumpAndSettle();
    expect(tester.getSize(tab), currentGeometry().tab.size);
    expect(tester.getSize(tab).width, frame.size.width);
    expect(tester.state<EditableTextState>(field).renderEditable.maxScrollExtent, greaterThan(0));
  });

  testWidgets('frame name Enter waits for IME composition to finish', (tester) async {
    final session = await mount(tester, [frame])
      ..setSelection(['f']);
    await tester.pumpAndSettle();
    await doubleClickAt(tester, const Offset(285, 180));
    await tester.pumpAndSettle();
    const value = TextEditingValue(text: '地図', selection: TextSelection.collapsed(offset: 2));
    tester.testTextInput.updateEditingValue(value.copyWith(composing: const TextRange(start: 0, end: 2)));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(session.editing, (id: 'f', field: EditorField.frameName));
    tester.testTextInput.updateEditingValue(value);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(session.editing, isNull);
    expect((session.element('f')! as FrameElementData).name, value.text);
  });

  testWidgets('header Enter, Space and semantics activate without editing', (tester) async {
    final session = await mount(tester, [frame.copyWith(name: 'Section')]);
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space, null]) {
      session.setSelection(const []);
      await tester.pumpAndSettle();
      expect(session.controlsId, isNull);
      if (key == null) {
        tester.semantics.tap(find.semantics.byLabel('Section'));
      } else {
        Focus.of(tester.element(find.byType(BlockTitleTab))).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      expect(session.controlsId, 'f');
      expect(session.editing, isNull);
    }
  });

  testWidgets('Fit pads painted arrow and pen bounds once', (tester) async {
    final arrow = ArrowElementData(
      id: 'arrow',
      frameId: 'f',
      start: const Offset(180, 150),
      end: const Offset(400, 150),
      controls: const [Offset(290, 150)],
      color: defaultCanvasColor,
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 4,
    );
    final pen = PenElementData(
      id: 'pen',
      frameId: 'f',
      position: const Offset(300, 350),
      points: const [PenPointData(Offset.zero, pressure: 0.5), PenPointData(Offset(180, 0), pressure: 0.5)],
      color: defaultCanvasColor,
      width: 8,
    );
    final session = await mount(tester, [frame, arrow, pen])
      ..setSelection(['f']);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fit to contents'));
    await tester.pumpAndSettle();
    // The stroke's box leaves room for full pressure: 6 around its line.
    final expected = const Rect.fromLTRB(
      178,
      143,
      402,
      157,
    ).expandToInclude(const Rect.fromLTRB(294, 344, 486, 356)).inflate(32);
    expect(session.element('f'), frame.copyWith(position: expected.topLeft, size: expected.size));
    session.undo();
    expect(session.element('f'), frame);
  });

  testWidgets('Frame submenu moves, removes and shows disabled Auto under a locked owner', (tester) async {
    final member = shape.copyWith(position: const Offset(310, 260));
    final session = await mount(tester, [frame.copyWith(name: 'Section'), member]);
    Future<void> submenu(String label) async {
      Focus.of(tester.element(find.text(label))).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }

    Future<void> open() async {
      await tester.tapAt(const Offset(340, 290), kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await submenu('Frame');
    }

    Future<void> choose(String label) async {
      await tester.tap(find.widgetWithText(MenuItemButton, label));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('Remove from frame'), findsNothing);
    await submenu('Move to');
    await choose('Section');
    expect(session.element('s'), member.copyWith(frameId: 'f', autoFrame: false));
    await open();
    await choose('Remove from frame');
    expect(session.element('s'), member.copyWith(autoFrame: false));
    await open();
    await choose('Auto');
    expect(session.element('s'), member.copyWith(frameId: 'f'));
    session.toggleLock({'f'});
    await tester.pumpAndSettle();
    await open();
    final toggle = tester.widget<LabeledSwitch>(find.widgetWithText(LabeledSwitch, 'Auto'));
    expect(toggle.value, isTrue);
    expect(toggle.onChanged, isNull);
    expect(tester.widget<MenuItemButton>(find.widgetWithText(MenuItemButton, 'Remove from frame')).onPressed, isNull);
    await choose('Auto');
    expect(session.element('s'), member.copyWith(frameId: 'f'));
  });

  for (final zoom in [0.5, 2.0]) {
    testWidgets('frame and member move by one canvas delta at zoom $zoom', (tester) async {
      final member = shape.copyWith(frameId: 'f', position: const Offset(310, 260));
      final session = await mount(tester, [frame, member]);
      final grid = canvasController(tester)..updateScalebyDelta(zoom - 1, focalPoint: const Offset(260, 300));
      await tester.pumpAndSettle();
      expect(grid.scale, zoom);
      const delta = Offset(40, 20);
      final drag = await tester.startGesture(const Offset(260, 300), kind: PointerDeviceKind.mouse);
      await drag.moveBy(delta / 2);
      await tester.pump();
      await drag.moveBy(delta / 2);
      await drag.up();
      await tester.pumpAndSettle();
      expect(session.element('f'), frame.copyWith(position: frame.position + delta / zoom));
      expect(session.element('s'), member.copyWith(position: member.position + delta / zoom));
    });
  }

  testWidgets('frame resize requires an unmodified handle press', (tester) async {
    final session = await mount(tester, [frame])
      ..setSelection(['f']);
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('frame-resize-handle'));
    Future<void> drag() async {
      await tester.dragFrom(tester.getCenter(handle), const Offset(60, 60), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await drag();
    expect(session.selectedIds, {'f'});
    expect(session.element('f'), frame);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await drag();
    final resized = session.element('f')! as FrameElementData;
    expect(resized.size, const Size(360, 310));
  });

  testWidgets('a Control-click on a frame toggles on release, even if Control is released first', (tester) async {
    final session = await mount(tester, [frame]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final press = await tester.startGesture(const Offset(260, 300), kind: PointerDeviceKind.mouse);
    expect(session.selectedIds, isEmpty);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await press.up();
    await tester.pumpAndSettle();
    expect(session.selectedIds, {'f'});
  });

  testWidgets('large frame keeps its far border after pan, zoom and culling', (tester) async {
    final large = frame.copyWith(position: Offset.zero, size: const Size(1600, 1200));
    final session = await mount(tester, [large]);
    final grid = canvasController(tester)..scrollBy(const Offset(3000, 3000));
    await tester.pumpAndSettle();
    grid
      ..scrollBy(const Offset(-1800, -2100))
      ..updateScalebyDelta(-0.25, focalPoint: Offset.zero);
    await tester.pumpAndSettle();
    final corner = (large.size.bottomRight(Offset.zero) - grid.offset) * grid.scale;
    await tester.tapAt(corner - const Offset(2, 2), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(session.controlsId, 'f');
    await tester.tapAt(corner - const Offset(50, 50), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(session.controlsId, isNull);
  });

  testWidgets('eraser ignores interior and pinned members, then releases survivors on edge hit', (tester) async {
    final member = shape.copyWith(frameId: 'f', position: const Offset(310, 260), autoFrame: false);
    final session = await mount(tester, [frame.copyWith(locked: true), member]);
    session.chooseTool(CanvasTool.eraser);
    await tester.pumpAndSettle();
    for (final point in [const Offset(340, 290), const Offset(260, 300)]) {
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump();
    }
    expect(session.document.elements, hasLength(2));
    session.toggleLock({'f'});
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(465, 320), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(session.document.elements, hasLength(2));
    await tester.tapAt(const Offset(260, 300), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(session.document.elements.single, member.copyWith(clearFrameId: true, autoFrame: true));
  });

  testWidgets('canceling a Move handle drag discards the pending drop', (tester) async {
    final session = await mount(tester, [frame, shape])
      ..setSelection(['s']);
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('shape-block-handle'));
    final drag = await tester.startGesture(tester.getCenter(handle), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(230, 0));
    await tester.pump();
    expect(highlighted(tester), isTrue);
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(highlighted(tester), isFalse);
    expect(session.element('s'), shape.copyWith(position: const Offset(310, 250)));
    session.undo();
    expect(session.element('s'), shape);
  });

  testWidgets('canceling a translation discards its preview without committing ownership', (tester) async {
    final session = await mount(tester, [frame, shape]);
    final drag = await tester.startGesture(const Offset(110, 280), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(230, 0));
    await tester.pump();
    await drag.cancel();
    await tester.pumpAndSettle();
    expect((session.element('s')! as ShapeElementData).frameId, isNull);
    expect(highlighted(tester), isFalse);
    session.undo();
    expect(session.element('s'), shape);
  });

  testWidgets('secondary click distinguishes an empty body from its named border', (tester) async {
    final member = shape.copyWith(position: const Offset(300, 260), frameId: 'f');
    String? cut;
    await pumpCanvas(
      tester,
      TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [frame, member])),
      writeClipboardText: (text) async => cut = text,
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    Future<void> menu(Offset point) async {
      await tester.tapAt(point, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
    }

    await menu(const Offset(410, 310));
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Lock'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await menu(const Offset(260, 310));
    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Cut'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Cut')).dy, greaterThan(tester.getTopLeft(find.text('Rename')).dy));
    final rename = tester.widget<MenuItemButton>(
      find.ancestor(of: find.text('Rename'), matching: find.byType(MenuItemButton)),
    );
    expect(rename.focusNode!.hasPrimaryFocus, isTrue);
    Focus.of(tester.element(find.text('Arrange'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Auto'), findsNothing);
    expect(find.text('Bring Forward'), findsOneWidget);
    await tester.tap(find.text('Cut'));
    await tester.pumpAndSettle();
    expect(cut, isNotNull);
    expect(session.document.elements, isEmpty);
    session.undo();
    expect(session.document.elements, [frame, member]);
  });

  testWidgets('draw, rename, pin and delete only the wrapper', (tester) async {
    final session = await mount(tester, [shape]);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    await tester.dragFrom(const Offset(50, 200), const Offset(450, 250), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final f = session.document.elements.first as FrameElementData;
    expect(session.controlsId, f.id);
    expect(session.tool, CanvasTool.select);
    expect(session.document.outline.single.elementId, f.id);
    expect((session.element('s')! as ShapeElementData).frameId, f.id);
    expect(find.descendant(of: find.byType(FrameElementView), matching: find.text('Untitled')), findsOneWidget);
    await doubleClickAt(tester, const Offset(80, 185));
    final field = find.byKey(const ValueKey('frame-name'));
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Section');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect((session.element(f.id)! as FrameElementData).name, 'Section');
    await pressCommand(tester, LogicalKeyboardKey.keyL, shift: true);
    await tester.pumpAndSettle();
    expect(session.isLocked('s'), isTrue);
    expect(find.byKey(const ValueKey('frame-resize-handle')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('frame-block-delete-control')));
    await tester.pumpAndSettle();
    expect(session.document.elements.single, shape);
  });

  testWidgets('only two clicks on the title rename a frame', (tester) async {
    final session = await mount(tester, [frame]);
    const title = Offset(285, 180);
    const border = Offset(260, 240);
    Future<void> click(Offset position, int time) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.down(position, timeStamp: Duration(milliseconds: time));
      await mouse.up(timeStamp: Duration(milliseconds: time + 20));
      await tester.pumpAndSettle();
    }

    for (final (first, second) in [(border, border), (title, border), (border, title)]) {
      await click(first, 100);
      await click(second, 200);
      expect(session.controlsId, 'f');
      expect(session.editing, isNull);
      // Ends the pair, so the next one starts clean.
      await click(const Offset(700, 500), 300);
    }
    await click(title, 100);
    expect(session.controlsId, 'f');
    expect(session.editing, isNull);
    await click(title, 200);
    expect(session.editing, (id: 'f', field: EditorField.frameName));
    expect(session.document.elements, [frame]);
  });

  testWidgets('a drawing tool can start on a frame title', (tester) async {
    final session = await mount(tester, [frame])
      ..chooseTool(CanvasTool.shape);
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(285, 180), const Offset(80, 150), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(session.document.elements.whereType<ShapeElementData>(), hasLength(1));
    expect(session.element('f'), frame);
  });

  testWidgets('empty body passes marquee and quick text while border moves the wrapper', (tester) async {
    final session = await mount(tester, [frame]);
    await tester.dragFrom(const Offset(300, 250), const Offset(80, 80), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(session.selectedIds, isEmpty);
    expect(session.element('f'), frame);
    await tester.dragFrom(const Offset(260, 300), const Offset(40, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect((session.element('f')! as FrameElementData).position, const Offset(300, 200));
    expect(session.selectedIds, {'f'});
    await doubleClickAt(tester, const Offset(370, 290));
    expect(session.document.elements.whereType<TextElementData>().single.frameId, 'f');
  });

  testWidgets('drop preview is transient, release joins with movement in one undo', (tester) async {
    final session = await mount(tester, [frame, shape]);
    final drag = await tester.startGesture(const Offset(110, 280), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(230, 0));
    await tester.pump();
    expect(highlighted(tester), isTrue);
    expect((session.element('s')! as ShapeElementData).frameId, isNull);
    await drag.up();
    await tester.pumpAndSettle();
    expect(session.element('s'), shape.copyWith(position: const Offset(310, 250), frameId: 'f'));
    session.undo();
    await tester.pumpAndSettle();
    expect(session.element('s'), shape);
    session.setSelection(['s']);
    await pressCommand(tester, LogicalKeyboardKey.keyG);
    await tester.pumpAndSettle();
    expect((session.element('s')! as ShapeElementData).autoFrame, isFalse);
    expect(session.document.elements.whereType<FrameElementData>(), hasLength(2));
    await pressCommand(tester, LogicalKeyboardKey.keyG, shift: true);
    await tester.pumpAndSettle();
    expect(session.element('s'), shape);
  });

  testWidgets('locking a frame notifies member resources of inherited lock change', (tester) async {
    final member = shape.copyWith(frameId: 'f', position: const Offset(310, 260));
    final session = await mount(tester, [frame, member]);
    final resources = tester.widget<ShapeElementView>(find.byType(ShapeElementView)).resources;
    var notifications = 0;
    resources.addListener(() => notifications++);
    session.toggleLock({'f'});
    expect(resources.locked, isTrue);
    expect(notifications, 1);
    session.toggleLock({'f'});
    expect(resources.locked, isFalse);
    expect(notifications, 2);
  });

  testWidgets('arrow endpoint no-op and canceled drags clear frame drop highlight', (tester) async {
    final member = shape.copyWith(frameId: 'f', position: const Offset(310, 260));
    final arrow = ArrowElementData(
      id: 'a',
      frameId: 'f',
      start: const Offset(380, 295),
      controls: const [Offset(430, 295)],
      end: const Offset(480, 295),
      color: defaultCanvasColor,
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
      startAttachment: const ArrowAttachment(targetId: 's', side: ArrowAnchorSide.right),
    );
    final session = await mount(tester, [frame, member, arrow]);
    session.setSelection(['a']);
    await tester.pumpAndSettle();
    final startCenter = tester.getCenter(find.byKey(const ValueKey('arrow-start-handle')));
    for (final cancel in [false, true]) {
      final drag = await tester.startGesture(startCenter, kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(2, 0));
      await tester.pump();
      expect(highlighted(tester), isTrue);
      if (cancel) {
        await drag.cancel();
      } else {
        await drag.up();
      }
      await tester.pumpAndSettle();
      expect(highlighted(tester), isFalse);
    }
  });

  testWidgets('modified arrow endpoint release skips endpoint edit and frame drop', (tester) async {
    final arrow = ArrowElementData(
      id: 'a',
      start: const Offset(320, 300),
      controls: const [Offset(370, 300)],
      end: const Offset(420, 300),
      color: defaultCanvasColor,
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
    );
    final session = await mount(tester, [frame, arrow])
      ..setSelection(['a']);
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('arrow-end-handle'));
    final endCenter = tester.getCenter(handle);

    final unmodified = await tester.startGesture(endCenter, kind: PointerDeviceKind.mouse);
    await unmodified.moveBy(const Offset(10, 0));
    await tester.pump();
    expect(highlighted(tester), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await unmodified.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(session.element('a'), arrow);
    expect(highlighted(tester), isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final modified = await tester.startGesture(endCenter, kind: PointerDeviceKind.mouse);
    await modified.moveBy(const Offset(10, 0));
    await tester.pump();
    expect(highlighted(tester), isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await modified.moveBy(const Offset(10, 0));
    await modified.up();
    await tester.pumpAndSettle();
    expect(session.element('a'), arrow);
    expect(highlighted(tester), isFalse);
  });

  testWidgets('Arrange Auto toggle reads live member state across back-to-back calls', (tester) async {
    final member = shape.copyWith(frameId: 'f', position: const Offset(310, 260));
    final session = await mount(tester, [frame, member]);
    session.setSelection({'f', 's'});
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(260, 310), kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    final menu = tester.widget<ContextMenu>(find.byType(ContextMenu));
    final arrange = menu.groups.expand((g) => g).singleWhere((a) => a.label == 'Arrange');
    final auto = arrange.groups.expand((g) => g).singleWhere((a) => a.label == 'Auto');
    auto.onPressed!();
    expect(session.element('s')!.autoArrange, isFalse);
    expect(session.element('f')!.autoArrange, isFalse);
    auto.onPressed!();
    expect(session.element('s')!.autoArrange, isTrue);
    expect(session.element('f')!.autoArrange, isFalse);
  });

  testWidgets('locked frame member gates Lock and Frame selection in button, popup, menu and keyboard', (
    tester,
  ) async {
    final member = shape.copyWith(frameId: 'f', position: const Offset(310, 260));
    final member2 = shape.copyWith(id: 's2', frameId: 'f', position: const Offset(410, 260));
    final session = await mount(tester, [frame.copyWith(locked: true), member, member2])
      ..setSelection(['s']);
    await tester.pumpAndSettle();
    IconButton lockButton() => tester.widget(
      find.descendant(
        of: find.byKey(const ValueKey('shape-block-lock-control')),
        matching: find.byType(IconButton),
      ),
    );
    MenuItemButton item(String label) => tester.widget(find.widgetWithText(MenuItemButton, label));
    Finder popupButton(String tooltip) => find.descendant(
      of: find.byType(SelectionPopup),
      matching: find.byWidgetPredicate((w) => w is IconButton && w.tooltip == tooltip),
    );
    IconButton popupIconButton(String tooltip) => tester.widget(popupButton(tooltip));
    // A lock button shows what it will do, and a disabled one a closed lock.
    IconData? buttonIcon() => (lockButton().icon as Icon).icon;
    IconData? popupIcon(String tooltip) => (popupIconButton(tooltip).icon as Icon).icon;

    expect(lockButton().onPressed, isNull);
    expect(lockButton().tooltip, 'Locked by frame');
    expect(buttonIcon(), LucideIcons.lock);
    await tester.tapAt(const Offset(340, 290), kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(item('Lock').onPressed, isNull);
    expect(item('Frame selection').onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pressCommand(tester, LogicalKeyboardKey.keyL, shift: true);
    await pressCommand(tester, LogicalKeyboardKey.keyG);
    expect(session.element('s')!.locked, isFalse);
    expect(session.document.elements.whereType<FrameElementData>(), hasLength(1));

    // S27 through the popup: neither member has its own lock.
    session.setSelection(['s', 's2']);
    await tester.pumpAndSettle();
    expect(popupIconButton('Locked by frame').onPressed, isNull);
    expect(popupIcon('Locked by frame'), LucideIcons.lock);
    expect(popupIconButton('Frame selection').onPressed, isNull);

    session
      ..toggleLock({'f'})
      ..toggleLock({'s'})
      ..toggleLock({'f'})
      ..setSelection(['s']);
    await tester.pumpAndSettle();
    expect(lockButton().onPressed, isNotNull);
    expect(lockButton().tooltip, 'Unlock');
    expect(buttonIcon(), LucideIcons.lockOpen);
    await tester.tapAt(const Offset(340, 290), kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(item('Unlock').onPressed, isNotNull);
    expect(item('Frame selection').onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pressCommand(tester, LogicalKeyboardKey.keyL, shift: true);
    await tester.pumpAndSettle();
    expect(session.element('s')!.locked, isFalse);
    expect(lockButton().onPressed, isNull);

    session
      ..toggleLock({'f'})
      ..setSelection(['s']);
    await tester.pumpAndSettle();
    expect(lockButton().tooltip, 'Lock');
    expect(buttonIcon(), LucideIcons.lock);

    // S27 through the popup: one member has its own lock.
    session
      ..toggleLock({'s'})
      ..toggleLock({'f'})
      ..setSelection(['s', 's2']);
    await tester.pumpAndSettle();
    expect(popupIconButton('Unlock').onPressed, isNotNull);
    expect(popupIcon('Unlock'), LucideIcons.lockOpen);
    expect(popupIconButton('Frame selection').onPressed, isNull);
    await tester.tap(popupButton('Unlock'));
    await tester.pumpAndSettle();
    expect(session.element('s')!.locked, isFalse);
    expect(session.element('s2')!.locked, isFalse);
    expect(popupIconButton('Locked by frame').onPressed, isNull);

    // S39 through the popup: mixed locked and unlocked objects lock all, then unlock all.
    session
      ..toggleLock({'f'})
      ..toggleLock({'s'});
    await tester.pumpAndSettle();
    expect(popupIcon('Lock'), LucideIcons.lock);
    await tester.tap(popupButton('Lock'));
    await tester.pumpAndSettle();
    expect(session.element('s')!.locked, isTrue);
    expect(session.element('s2')!.locked, isTrue);
    await tester.tap(popupButton('Unlock'));
    await tester.pumpAndSettle();
    expect(session.element('s')!.locked, isFalse);
    expect(session.element('s2')!.locked, isFalse);
  });

  testWidgets('frame resize handle receives presses when a member covers its corner', (tester) async {
    final cover = shape.copyWith(
      position: const Offset(520, 410),
      size: const Size(80, 80),
      frameId: 'f',
      autoArrange: false,
    );
    final session = await mount(tester, [frame, cover])
      ..setSelection(['f']);
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('frame-resize-handle'));
    await tester.dragFrom(tester.getCenter(handle), const Offset(40, 30), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect((session.element('f')! as FrameElementData).size, const Size(340, 280));
    expect(session.element('s'), cover);
  });
}
