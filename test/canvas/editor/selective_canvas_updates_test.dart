import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_web/shared_preferences_web.dart';

import '../test_helpers.dart';

void main() {
  setUp(() => SharedPreferencesAsyncWeb.registerWith(null));

  for (final attached in [false, true]) {
    final scenario = attached ? 'with an attached arrow' : 'without attachments';
    testWidgets('dragging $scenario does not rebuild mounted neighbors', (tester) async {
      final target = _box('target', const Offset(550, 350));
      final arrow = _arrow(
        start: const Offset(730, 510),
        end: const Offset(650, 390),
        attachment: const ArrowAttachment(targetId: 'target', side: ArrowAnchorSide.right),
      );
      final freeArrow = arrow.copyWith(
        id: 'free-arrow',
        start: const Offset(40, 460),
        end: const Offset(160, 460),
        controls: const [Offset(100, 460)],
        clearEndAttachment: true,
      );
      await pumpCanvas(
        tester,
        TestLibraryStore(
          _document([
            for (var row = 0; row < 3; row++)
              for (var column = 0; column < 4; column++)
                _box('neighbor-$row-$column', Offset(20 + 120.0 * column, 90 + 105.0 * row)),
            freeArrow,
            if (attached) arrow,
            target,
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final targetView = find.byWidgetPredicate((widget) => widget is ShapeElementView && widget.data.id == target.id);
      final neighbors = find.byWidgetPredicate(
        (widget) =>
            widget is ShapeElementView && widget.data.id != target.id ||
            widget is ArrowElementView && widget.data.id == freeArrow.id,
      );
      final mounted = tester.elementList(neighbors).toSet();
      expect(mounted, hasLength(13));
      final resources = mounted
          .map((element) => element.widget)
          .whereType<ShapeElementView>()
          .map((view) => view.resources)
          .toList();
      final originalPosition = tester.getTopLeft(targetView);
      ArrowElementView arrowView() =>
          tester.widget(find.byWidgetPredicate((widget) => widget is ArrowElementView && widget.data.id == arrow.id));
      if (attached) expect(arrowView().geometry.end, arrow.end);

      final drag = await tester.startGesture(tester.getCenter(targetView), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(tester.elementList(neighbors).toSet(), mounted);

      var builds = 0;
      var resourceNotifications = 0;
      void resourceChanged() => resourceNotifications++;
      for (final resource in resources) {
        resource.addListener(resourceChanged);
      }
      final previousHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previousHook?.call(element, builtOnce);
        if (mounted.contains(element)) builds++;
      };
      try {
        const delta = Offset(-40, 35);
        await drag.moveBy(delta);
        await tester.pump();
        expect(tester.getTopLeft(targetView), originalPosition + delta);
        if (attached) expect(arrowView().geometry.end, arrow.end + delta);
        expect(tester.elementList(neighbors).toSet(), mounted);
        debugPrint(
          'Mouse drag $scenario: $builds unrelated content builds across ${mounted.length} mounted neighbors.',
        );
        expect(builds, 0);
        expect(resourceNotifications, 0);
      } finally {
        for (final resource in resources) {
          resource.removeListener(resourceChanged);
        }
        debugOnRebuildDirtyWidget = previousHook;
        await drag.up();
        await pumpPastSave(tester);
      }
    });
  }

  testWidgets('a new drag works after cancellation without rebuilding the object', (tester) async {
    final target = _box('target', const Offset(300, 260));
    await pumpCanvas(tester, TestLibraryStore(_document([target])));
    await tester.pumpAndSettle();
    final view = find.byType(ShapeElementView);
    final origin = tester.getCenter(view);

    final canceled = await tester.startGesture(origin, kind: PointerDeviceKind.mouse);
    const firstDelta = Offset(35, 0);
    await canceled.moveBy(firstDelta);
    await tester.pump();
    final moved = origin + firstDelta;
    expect(tester.getCenter(view), moved);
    final movedView = tester.widget<ShapeElementView>(view);
    await canceled.cancel();
    await tester.pump();
    expect(tester.widget<ShapeElementView>(view), same(movedView));

    final drag = await tester.startGesture(moved, kind: PointerDeviceKind.mouse);
    final other = await tester.startGesture(moved, kind: PointerDeviceKind.stylus);
    await other.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(tester.getCenter(view), moved);

    await drag.moveBy(const Offset(45, 0));
    await tester.pump();
    expect(tester.getCenter(view), moved + const Offset(45, 0));
    await other.up();
    await tester.pump();
    expect(tester.getCenter(view), moved + const Offset(45, 0));
    await drag.moveBy(const Offset(45, 0));
    await drag.up();
    await tester.pump();
    expect(tester.getCenter(view), moved + const Offset(90, 0));

    movedView.resources.session.undo();
    await tester.pump();
    expect(tester.getCenter(view), moved);
    movedView.resources.session.undo();
    await tester.pump();
    expect(tester.getCenter(view), origin);
    await pumpPastSave(tester);
  });

  testWidgets('semantic activation works after a modifier click', (tester) async {
    final semantics = tester.ensureSemantics();
    final target = _box('target', const Offset(300, 260));
    await pumpCanvas(tester, TestLibraryStore(_document([target])));
    await tester.pumpAndSettle();
    final shape = find.byType(ShapeElementView);
    final resources = tester.widget<ShapeElementView>(shape).resources;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(shape, kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(resources.selected, isTrue);
    expect(resources.active, isFalse);

    tester.semantics.tap(find.semantics.byLabel('Rectangle'));
    await tester.pumpAndSettle();
    semantics.dispose();
    expect(resources.active, isTrue);
  });

  testWidgets('a second press on a resize handle does not join or stop the edit', (tester) async {
    final target = _box('target', const Offset(300, 260));
    await pumpCanvas(tester, TestLibraryStore(_document([target])));
    await tester.pumpAndSettle();
    final shape = find.byType(ShapeElementView);
    final resources = tester.widget<ShapeElementView>(shape).resources;
    await tester.tap(shape, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final handle = tester.getCenter(find.byKey(const ValueKey('shape-resize-handle')));
    final mouse = await tester.startGesture(handle, kind: PointerDeviceKind.mouse);
    final stylus = await tester.startGesture(handle, kind: PointerDeviceKind.stylus);
    await stylus.moveBy(const Offset(30, 0));
    await mouse.moveBy(const Offset(35, 0));
    await tester.pump();
    expect(resources.data.size.width, target.size.width + 35);
    await stylus.up();
    await mouse.moveBy(const Offset(35, 0));
    await mouse.up();
    await tester.pump();
    expect(resources.data.size.width, target.size.width + 70);
    resources.session.undo();
    await tester.pump();
    expect(resources.data.size, target.size);
    await pumpPastSave(tester);
  });

  testWidgets('late media geometry moves an attached arrow into a stationary glass backdrop', (tester) async {
    final attachments = _DelayedAttachment();
    final arrow = _arrow(
      start: const Offset(650, 220),
      end: const Offset(230, 240),
      attachment: const ArrowAttachment(targetId: 'image', side: ArrowAnchorSide.bottom),
    );
    final media = MediaElementData(
      id: 'image',
      position: const Offset(70, 150),
      width: 320,
      url: 'attachments/71884c52-f3bc-4cea-9289-0af9fdcb5262.png',
    );
    final note = TextElementData(
      id: 'note',
      position: const Offset(360, 375),
      width: 220,
      height: 90,
      markdown: 'Glass note',
      style: const TextNodeStyle(fontFamily: defaultFontFamily, background: BlockBackgroundKind.glass),
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(_document([arrow, note, media])),
      attachmentStore: attachments,
    );
    await tester.pumpAndSettle();

    final session = canvasElement(tester, arrow).session;
    final document = session.document;
    final noteView = find.byType(TextElementView);
    final noteBounds = tester.getRect(noteView);
    final filter = find.descendant(of: noteView, matching: find.byType(BackdropFilter));
    Offset endpoint() => tester.widget<ArrowElementView>(find.byType(ArrowElementView)).geometry.end;
    const measuredEnd = Offset(230, 470);
    expect(endpoint(), isNot(measuredEnd));
    expect(tester.widget<BackdropFilter>(filter).enabled, isFalse);

    attachments.bytes.complete(onePixelPngBytes);
    await pumpUntil(tester, () => endpoint() == measuredEnd);
    expect(endpoint(), measuredEnd);
    expect(session.document, same(document));
    expect(tester.getRect(noteView), noteBounds);
    expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
  });
}

CanvasDocument _document(List<CanvasElementData> elements) =>
    CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements);

ShapeElementData _box(String id, Offset position) => ShapeElementData(
  id: id,
  kind: ShapeKind.rectangle,
  position: position,
  size: const Size(100, 80),
  strokeColor: const Color(0xff000000),
  fillColor: null,
  strokeWidth: 2,
);

ArrowElementData _arrow({required Offset start, required Offset end, required ArrowAttachment attachment}) =>
    ArrowElementData(
      id: 'arrow',
      start: start,
      controls: [(start + end) / 2],
      end: end,
      endAttachment: attachment,
      color: const Color(0xff000000),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
    );

class _DelayedAttachment extends TestAttachmentStore {
  final bytes = Completer<Uint8List>();

  @override
  Future<Uint8List> read(String path) => bytes.future;
}
