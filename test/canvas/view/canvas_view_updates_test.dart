// Verifies that gestures and edits update only the canvas parts that show them.

import 'package:elseplane/app/canvas_chrome.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/elements/frame/frame_preview.dart';
import 'package:elseplane/canvas/elements/pen/pen_preview.dart';
import 'package:elseplane/canvas/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/elements/shape/shape_preview.dart';
import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_view.dart';
import 'package:elseplane/canvas/view/element_transform_controls.dart';
import 'package:elseplane/canvas/view/zoom_control.dart';
import 'package:elseplane/canvas/widgets/canvas_colors.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/context_menu.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  testWidgets('dragging an object rebuilds neither the canvas view nor its menu and controls', (tester) async {
    final session = await _pump(tester);
    final drag = await _press(tester, _boxCenter);
    await drag.moveBy(const Offset(30, 0));
    await tester.pumpAndSettle();
    final before = session.element('box');

    expect(await _broadRebuilds(tester, () => drag.moveBy(const Offset(10, 5))), isEmpty);
    expect(session.element('box'), isNot(before));
    expect(tester.getCenter(_box), _boxCenter + const Offset(40, 5));
    await drag.up();
    await pumpPastSave(tester);
  });

  group('a drawing follows the pointer and the viewport on its own', () {
    const start = Offset(600, 500);
    const end = Offset(720, 580);

    Future<void> draw(
      WidgetTester tester, {
      required CanvasTool tool,
      required void Function(Offset start, Offset end, Offset scrolled) expectShown,
      required Finder preview,
    }) async {
      final session = await _pump(tester);
      session.chooseTool(tool);
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      final drag = await _press(tester, start);
      await drag.moveBy(const Offset(60, 40));
      await tester.pumpAndSettle();

      expect(await _broadRebuilds(tester, () => drag.moveTo(end)), isEmpty);
      expectShown(start, end, Offset.zero);
      const scrolled = Offset(25, 15);
      canvasController(tester).scrollBy(scrolled);
      await tester.pump();
      expectShown(start, end, scrolled);

      await drag.up();
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      await pumpPastSave(tester);
    }

    testWidgets('arrow', (tester) async {
      final preview = find.byKey(const ValueKey('arrow-preview'));
      await draw(
        tester,
        tool: CanvasTool.arrow,
        preview: preview,
        expectShown: (start, end, scrolled) {
          final painter = tester.widget<CustomPaint>(preview).painter! as ArrowPreviewPainter;
          expect(painter.preview.geometry.start, start);
          // Its end stays below the pointer.
          expect(painter.preview.geometry.end, end + scrolled);
          expect(painter.canvasOffset, scrolled);
        },
      );
    });

    testWidgets('shape', (tester) async {
      final preview = find.byKey(const ValueKey('shape-preview'));
      await draw(
        tester,
        tool: CanvasTool.shape,
        preview: preview,
        expectShown: (start, end, scrolled) {
          final painter = tester.widget<CustomPaint>(preview).painter! as ShapePreviewPainter;
          expect(painter.preview.rect, Rect.fromPoints(start, end));
          expect(painter.canvasOffset, scrolled);
        },
      );
    });

    testWidgets('frame', (tester) async {
      await draw(
        tester,
        tool: CanvasTool.frame,
        preview: find.byType(FramePreview),
        expectShown: (start, end, scrolled) =>
            expect(tester.getRect(_framePreviewBox), Rect.fromPoints(start, end).shift(-scrolled)),
      );
    });
  });

  testWidgets('a pen stroke repaints its layer without rebuilding any widget', (tester) async {
    final session = await _pump(tester);
    session.chooseTool(CanvasTool.pen);
    await tester.pumpAndSettle();
    final layer = find.byKey(const ValueKey('pen-preview'));
    final color = session.defaults.color.resolve(BTheme.of(tester.element(layer)).colors);
    final ink = paints..path(color: color);
    expect(layer, isNot(ink));

    final drag = await _press(tester, const Offset(600, 500));
    await tester.pump();
    expect(layer, ink);
    final rebuilt = <Type>[];
    final object = tester.renderObject(layer);
    await observeRebuilds(tester, () async {
      await drag.moveBy(const Offset(40, 30));
      expect(object.debugNeedsPaint, isTrue);
    }, (element) => rebuilt.add(element.widget.runtimeType));
    expect(rebuilt, isEmpty);
    expect(layer, paints..path(color: color, includes: const [Offset(620, 515)]));

    await drag.up();
    await tester.pumpAndSettle();
    expect(layer, isNot(ink));
    expect(session.document.elements.whereType<PenElementData>(), hasLength(1));
    await pumpPastSave(tester);
  });

  testWidgets('the drag selection follows the pointer on its own', (tester) async {
    final session = await _pump(tester);
    const start = Offset(200, 160);
    final drag = await _press(tester, start);
    await drag.moveBy(const Offset(20, 20));
    await tester.pumpAndSettle();

    const clear = Offset(230, 190);
    expect(await _broadRebuilds(tester, () => drag.moveTo(clear)), isEmpty);
    expect(tester.getRect(_marquee), Rect.fromPoints(start, clear));

    // The highlight follows without selecting anything or showing controls.
    for (final (end, highlighted) in [
      (_boxCenter, {'box'}),
      (const Offset(420, 340), {'box', 'other'}),
      (_boxCenter, {'box'}),
    ]) {
      expect(await _broadRebuilds(tester, () => drag.moveTo(end)), isEmpty);
      expect(_highlighted(tester), highlighted);
      expect(session.selectedIds, isEmpty);
      expect(find.byType(ElementTransformControls), findsNothing);
    }
    await drag.up();
    await tester.pump();
    expect(_marquee, findsNothing);
    expect(_highlighted(tester), {'box'});
    expect(session.selectedIds, {'box'});
    expect(find.byType(ElementTransformControls), findsOneWidget);
  });

  testWidgets('the eraser and pen cursors follow the pointer and yield to panning', (tester) async {
    final session = await _pump(tester);
    final eraser = find.byKey(const ValueKey('eraser-cursor'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 500));
    addTearDown(mouse.removePointer);

    session.chooseTool(CanvasTool.eraser);
    await tester.pumpAndSettle();
    await mouse.moveTo(const Offset(620, 520));
    await tester.pump();
    final before = tester.getTopLeft(eraser);
    expect(_canvasCursor(tester), SystemMouseCursors.none);
    expect(await _broadRebuilds(tester, () => mouse.moveBy(const Offset(15, 10))), isEmpty);
    expect(tester.getTopLeft(eraser), before + const Offset(15, 10));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(eraser, findsNothing);
    expect(_canvasCursor(tester), MouseCursor.defer);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(eraser, findsOneWidget);

    session.chooseTool(CanvasTool.pen);
    await tester.pumpAndSettle();
    expect(eraser, findsNothing);
    expect(await _broadRebuilds(tester, () => mouse.moveTo(const Offset(650, 540))), isEmpty);
    PenPreviewPainter pen() =>
        tester.widget<CustomPaint>(find.byKey(const ValueKey('pen-preview'))).painter! as PenPreviewPainter;
    expect(pen().pointer!.value, const Offset(650, 540));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(pen().pointer, isNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(pen().pointer!.value, const Offset(650, 540));
    session.chooseTool(CanvasTool.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pen-preview')), findsNothing);
    expect(_canvasCursor(tester), MouseCursor.defer);
  });

  testWidgets('an open object menu follows edits and a closed one builds no actions', (tester) async {
    final session = await _pump(tester);
    List<List<ContextMenuAction>> groups() => tester.widget<ContextMenu>(find.byType(ContextMenu)).groups;
    expect(groups(), isEmpty);

    await tester.tapAt(_boxCenter, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Lock'), findsOneWidget);
    session.toggleLock({'box'});
    await tester.pumpAndSettle();
    expect(find.text('Lock'), findsNothing);
    expect(find.text('Unlock'), findsOneWidget);
    session.toggleLock({'box'});
    await tester.pumpAndSettle();
    expect(find.text('Lock'), findsOneWidget);
    expect(find.text('Unlock'), findsNothing);
    session.undo();
    await tester.pumpAndSettle();
    expect(find.text('Lock'), findsNothing);
    expect(groups(), isEmpty);

    await tester.tapAt(_boxCenter, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Lock'), findsNothing);
    expect(groups(), isEmpty);
    expect(await _broadRebuilds(tester, () async => session.toggleLock({'box'})), isEmpty);
    await pumpPastSave(tester);
  });

  testWidgets('an open Arrange menu follows Auto and stacking changes', (tester) async {
    final session = await _pump(tester);
    await clickAt(tester, _boxCenter);
    await tester.tap(find.byTooltip('Arrange'));
    await tester.pumpAndSettle();
    bool auto() => tester.widget<LabeledSwitch>(find.byType(LabeledSwitch)).value;
    bool enabled(String label) => tester
        .widget<ContextMenu>(find.byType(ContextMenu))
        .groups
        .expand((group) => group)
        .any((action) => action.label == label && action.onPressed != null);
    final initial = auto();
    session.setAutoArrange(['box'], value: !initial);
    await tester.pumpAndSettle();
    expect(auto(), !initial);
    session.setAutoArrange(['box'], value: initial);
    await tester.pumpAndSettle();
    expect(auto(), initial);

    session.arrange({'box'}, ArrangeAction.back);
    await tester.pumpAndSettle();
    expect(enabled('Send to Back'), isFalse);
    expect(enabled('Bring to Front'), isTrue);
    session.arrange({'box'}, ArrangeAction.front);
    await tester.pumpAndSettle();
    expect(enabled('Send to Back'), isTrue);
    expect(enabled('Bring to Front'), isFalse);
    await pumpPastSave(tester);
  });

  testWidgets('a menu requested over an open one replaces it', (tester) async {
    await _pump(tester);
    await clickAt(tester, _boxCenter);
    final controls = tester.widget<ElementTransformControls>(find.byType(ElementTransformControls));
    void openArrange() => controls.onArrange(const Rect.fromLTWH(500, 300, 24, 24));
    openArrange();
    await tester.pumpAndSettle();
    expect(find.text('Bring to Front'), findsOneWidget);

    openArrange();
    await tester.pumpAndSettle();
    expect(find.text('Bring to Front'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Bring to Front'), findsNothing);
    await pumpPastSave(tester);
  });

  testWidgets('controls of the last object animate away while the next object shows its own', (tester) async {
    final session = await _pump(tester);
    final controls = find.byType(ElementTransformControls);
    session.setSelection(['box']);
    await tester.pumpAndSettle();
    expect(controls, findsOneWidget);

    session.setSelection(['other']);
    await tester.pump();
    expect(controls, findsNWidgets(2));
    await tester.pumpAndSettle();
    expect(controls, findsOneWidget);
    session.setSelection(const []);
    await tester.pump();
    expect(controls, findsOneWidget);
    await tester.pumpAndSettle();
    expect(controls, findsNothing);
  });

  testWidgets('arrow handles work after their arrow is restored within a frame', (tester) async {
    final session = await _pump(tester);
    session.setSelection(['arrow']);
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('arrow-end-handle'));
    expect(tester.getCenter(handle), _arrow.end);
    session
      ..delete(['arrow'])
      ..undo()
      ..setSelection(['arrow']);
    await tester.pumpAndSettle();
    expect(session.element('arrow'), _arrow);

    final drag = await _press(tester, tester.getCenter(handle));
    await drag.moveBy(const Offset(40, 60));
    await tester.pump();
    expect(tester.getCenter(handle), _arrow.end + const Offset(40, 60));
    await drag.up();
    await tester.pumpAndSettle();
    expect((session.element('arrow')! as ArrowElementData).end, _arrow.end + const Offset(40, 60));

    session.toggleLock({'arrow'});
    await tester.pumpAndSettle();
    expect(handle, findsNothing);
    await pumpPastSave(tester);
  });

  group('blocking the page', () {
    testWidgets('ends a drag selection and leaves the canvas working', (tester) async {
      final session = await _pumpPage(tester);
      final drag = await _press(tester, const Offset(200, 160));
      await drag.moveTo(_boxCenter);
      await tester.pump();
      expect(_highlighted(tester), {'box'});
      expect(_marquee, findsOneWidget);

      await _setBlocked(tester, session, blocked: true);
      expect(session.selectedIds, isEmpty);
      expect(_highlighted(tester), isEmpty);
      expect(_marquee, findsNothing);
      await _setBlocked(tester, session, blocked: false);
      await drag.moveBy(const Offset(20, 20));
      await tester.pump();
      expect(session.selectedIds, isEmpty);
      expect(_marquee, findsNothing);
      await drag.up();
      await tester.pump();

      final next = await _press(tester, const Offset(200, 160));
      await next.moveTo(_boxCenter);
      await next.up();
      await tester.pump();
      expect(session.selectedIds, {'box'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('ends an object drag as one undo step and leaves the canvas working', (tester) async {
      final session = await _pumpPage(tester);
      const delta = Offset(40, 20);
      final drag = await _press(tester, _boxCenter);
      await drag.moveBy(delta);
      await tester.pump();
      expect(tester.getCenter(_box), _boxCenter + delta);

      await _setBlocked(tester, session, blocked: true);
      await _setBlocked(tester, session, blocked: false);
      await drag.moveBy(delta);
      await drag.up();
      await tester.pump();
      expect(tester.getCenter(_box), _boxCenter + delta);

      final next = await _press(tester, _boxCenter + delta);
      await next.moveBy(delta);
      await next.up();
      await tester.pump();
      expect(tester.getCenter(_box), _boxCenter + delta * 2);
      session.undo();
      await tester.pump();
      expect(tester.getCenter(_box), _boxCenter + delta);
      session.undo();
      await tester.pump();
      expect(tester.getCenter(_box), _boxCenter);
      expect(tester.takeException(), isNull);
    });
  });
}

// ---------- Observation ----------

final Finder _box = find.byWidgetPredicate((widget) => widget is ShapeElementView && widget.data.id == 'box');
Set<String> _highlighted(WidgetTester tester) => {
  for (final view in tester.widgetList<ShapeElementView>(find.byType(ShapeElementView)))
    if (view.selected) view.data.id,
};
final Finder _marquee = find.byKey(const ValueKey('drag-selection-marquee'));
final Finder _framePreviewBox = find.descendant(of: find.byType(FramePreview), matching: find.byType(DecoratedBox));

MouseCursor _canvasCursor(WidgetTester tester) => tester
    .widget<MouseRegion>(find.ancestor(of: find.byType(LazyCanvas), matching: find.byType(MouseRegion)).first)
    .cursor;

/// Runs [act] and one frame, and returns rebuilt widgets that a pointer move must leave alone.
Future<List<Type>> _broadRebuilds(WidgetTester tester, Future<void> Function() act) async {
  bool broad(Widget widget) => switch (widget) {
    CanvasView() || LazyCanvas() || ContextMenu() || ZoomControl() || CanvasChrome() => true,
    _ => false,
  };
  final rebuilt = <Type>[];
  await observeRebuilds(tester, act, (element) {
    var affected = broad(element.widget);
    element.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      affected |= widget is ContextMenu || widget is ZoomControl || widget is CanvasChrome;
      return !affected;
    });
    if (affected) rebuilt.add(element.widget.runtimeType);
  });
  return rebuilt;
}

Future<TestGesture> _press(WidgetTester tester, Offset position) =>
    tester.startGesture(position, kind: PointerDeviceKind.mouse);

// ---------- Fixtures ----------

const _boxCenter = Offset(350, 290);
const _viewSize = Size(1400, 900);

Future<EditorSession> _pump(WidgetTester tester) async {
  setViewSize(tester, _viewSize);
  await pumpCanvas(tester, TestLibraryStore(_document));
  await tester.pumpAndSettle();
  return canvasSession(tester);
}

Future<EditorSession> _pumpPage(WidgetTester tester) async {
  setViewSize(tester, _viewSize);
  final session = testSession(_document);
  await _setBlocked(tester, session, blocked: false);
  return session;
}

Future<void> _setBlocked(WidgetTester tester, EditorSession session, {required bool blocked}) async {
  await tester.pumpWidget(
    provideEditor(
      session: session,
      child: MaterialApp(
        theme: buildThemeData(starlessLight),
        home: CanvasPage(
          libraryPath: const ['Canvas'],
          onOpenLibrary: () async {},
          onExportCanvas: () async => true,
          blocked: blocked,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

final _arrow = ArrowElementData(
  id: 'arrow',
  start: const Offset(700, 200),
  controls: const [Offset(750, 180)],
  end: const Offset(800, 200),
  color: const ExactColor(0xfff44336),
  strokeStyle: ArrowStrokeStyle.solid,
  strokeWidth: 3,
);

final _document = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    for (final (id, position) in [('box', const Offset(300, 250)), ('other', const Offset(380, 300))])
      ShapeElementData(
        id: id,
        kind: ShapeKind.rectangle,
        position: position,
        size: const Size(100, 80),
        strokeColor: const ExactColor(0xff000000),
        fillColor: null,
        strokeWidth: 2,
      ),
    _arrow,
  ],
);
