import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../canvas/test_helpers.dart';

const _a = 'workspace-viewport-test-a';
const _b = 'workspace-viewport-test-b';
const _debounce = Duration(milliseconds: 300);

void main() {
  testWidgets('restores separate views on switch and on workspace reopen', (tester) async {
    final store = _savedLibrary(
      first: (offset: const Offset(40, -20), scale: 1.5),
      second: (offset: const Offset(-80, 60), scale: 0.5),
    );

    await pumpCanvas(tester, store);
    _expectView(tester, const Offset(40, -20), 1.5);

    await _openPicker(tester);
    await _select(tester, _b);
    _expectView(tester, const Offset(-80, 60), 0.5);
    await tester.pumpAndSettle();

    await _openPicker(tester);
    await _select(tester, _a);
    _expectView(tester, const Offset(40, -20), 1.5);
    await tester.pumpAndSettle();
    await tester.pump(_debounce);
    expect(store.library.file(_a).document!.viewport, (offset: const Offset(40, -20), scale: 1.5));
    expect(store.library.file(_b).document!.viewport, (offset: const Offset(-80, 60), scale: 0.5));

    await tester.pumpWidget(const SizedBox());
    await pumpCanvas(tester, store);
    _expectView(tester, const Offset(40, -20), 1.5);
  });

  for (final zoomIn in [false, true]) {
    testWidgets('clamps saved zoom at the ${zoomIn ? 'upper' : 'lower'} limit without changing pan', (tester) async {
      await pumpCanvas(tester, _savedLibrary(first: (offset: const Offset(40, -20), scale: zoomIn ? 10 : 0.01)));
      final grid = canvasController(tester);
      _expectView(tester, const Offset(40, -20), (zoomIn ? grid.maxScale : grid.minScale)!);
    });
  }

  testWidgets('checkpoints the settled viewport in the document and restores it on reload', (tester) async {
    final store = _savedLibrary();
    await pumpCanvas(tester, store);
    final grid = canvasController(tester)..scrollBy(const Offset(40, -20));
    await tester.pump(const Duration(milliseconds: 200));
    expect(store.persisted, isNull);

    grid
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero)
      ..scrollBy(const Offset(30, 15));
    await tester.pump(const Duration(milliseconds: 299));
    expect(store.persisted, isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(store.library.file(_a).document!.viewport, (offset: const Offset(60, -10), scale: 1.5));
    expect(store.library.file(_b).document!.viewport, defaultCanvasViewport);

    await tester.pumpWidget(const SizedBox());
    await pumpCanvas(tester, store);
    _expectView(tester, const Offset(60, -10), 1.5);
  });

  testWidgets('a switch before debounce flushes only the outgoing canvas', (tester) async {
    final store = _savedLibrary();
    await pumpCanvas(tester, store);
    canvasController(tester).scrollBy(const Offset(40, -20));
    await _openPicker(tester);
    expect(store.library.file(_a).document!.viewport, (offset: const Offset(40, -20), scale: 1.0));

    await _select(tester, _b);
    expect(store.library.currentId, _b);
    _expectView(tester, Offset.zero, 1);
    await tester.pump(_debounce);
    expect(store.library.file(_b).document!.viewport, defaultCanvasViewport);
  });

  testWidgets('restores a small offset independently of the outgoing canvas position', (tester) async {
    await pumpCanvas(
      tester,
      _savedLibrary(
        first: (offset: const Offset(1_000_000_000_000_000, 0), scale: 1),
        second: (offset: const Offset(0.25, -0.5), scale: 1.5),
      ),
    );
    _expectView(tester, const Offset(1_000_000_000_000_000, 0), 1);

    await _openPicker(tester);
    await _select(tester, _b);
    _expectView(tester, const Offset(0.25, -0.5), 1.5);
  });

  testWidgets('navigation does not save the temporary first-launch canvas or its viewport', (tester) async {
    final store = TestLibraryStore.empty();
    await pumpCanvas(tester, store);
    canvasController(tester)
      ..scrollBy(const Offset(40, -20))
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero);
    _expectView(tester, const Offset(40, -20), 1.5);
    await tester.pump(_debounce * 2);
    await _hideAndShow(tester);
    expect(store.persisted, isNull);
  });

  testWidgets('hiding the page saves pending edits and the view at once, and nothing when there are none', (
    tester,
  ) async {
    final store = _savedLibrary();
    await pumpCanvas(tester, store);

    await _hideAndShow(tester);
    expect(store.writes, isEmpty);

    canvasSession(tester).setBackground(CanvasBackgroundKind.plain);
    await _hideAndShow(tester);
    expect(store.library.file(_a).document!.background, CanvasBackgroundKind.plain);

    canvasController(tester).scrollBy(const Offset(40, -20));
    await _hideAndShow(tester);
    expect(store.library.file(_a).document!.viewport, (offset: const Offset(40, -20), scale: 1.0));

    final saves = store.writes.length;
    await _hideAndShow(tester);
    await tester.pump(_debounce);
    expect(store.writes, hasLength(saves));
  });

  testWidgets('deleting the temporary blank does not save its pending view', (tester) async {
    final store = TestLibraryStore.empty();
    await pumpCanvas(tester, store);
    canvasController(tester).scrollBy(const Offset(40, -20));
    await tester.pump(_debounce);
    await _openPicker(tester);
    final picker = tester.widget<CanvasFilePicker>(find.byType(CanvasFilePicker));
    final id = picker.controller.library.currentId;

    await tester.tap(find.byKey(ValueKey('file-tree-node-$id')), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(store.library.currentId, isNot(id));
    _expectView(tester, Offset.zero, 1);
    await tester.pump(_debounce);
    expect(store.library.current.document!.viewport, defaultCanvasViewport);
  });
}

TestLibraryStore _savedLibrary({
  CanvasViewport first = defaultCanvasViewport,
  CanvasViewport second = defaultCanvasViewport,
}) => TestLibraryStore.withLibrary(
  CanvasLibrary(
    currentId: _a,
    files: [
      CanvasFile(
        id: _a,
        name: 'First',
        document: CanvasLibrary.emptyDocument.copyWith(viewport: first),
      ),
      CanvasFile(
        id: _b,
        name: 'Second',
        document: CanvasLibrary.emptyDocument.copyWith(viewport: second),
      ),
    ],
  ),
);

void _expectView(WidgetTester tester, Offset offset, double scale) {
  final grid = canvasController(tester);
  expect(grid.offset.dx, closeTo(offset.dx, 1e-9));
  expect(grid.offset.dy, closeTo(offset.dy, 1e-9));
  expect(grid.scale, closeTo(scale, 1e-9));
}

/// Lets the saves that hiding starts finish, without reaching the autosave delay.
Future<void> _hideAndShow(WidgetTester tester) async {
  [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
  await tester.pump();
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.byType(CanvasTitle));
  await tester.pumpAndSettle(const Duration(milliseconds: 10));
}

Future<void> _select(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('file-tree-node-$id')));
  await tester.pump();
  await tester.pump();
}
