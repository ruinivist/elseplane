@TestOn('browser')
library;

import 'dart:convert';

import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:shared_preferences_web/shared_preferences_web.dart';
import 'package:web/web.dart' as web;

import '../canvas/test_helpers.dart';

const _a = 'workspace-viewport-test-a';
const _b = 'workspace-viewport-test-b';
const _debounce = Duration(milliseconds: 300);

void main() {
  setUp(() {
    SharedPreferencesAsyncWeb.registerWith(null);
    _isolate(_a);
    _isolate(_b);
  });

  testWidgets('restores separate views on switch and on workspace reopen', (tester) async {
    const savedA = '{"x":40, "y":-20, "scale":1.5}';
    const savedB = '{"x":-80, "y":60, "scale":0.5}';
    _storage.setItem(_key(_a), savedA);
    _storage.setItem(_key(_b), savedB);
    final store = _savedLibrary();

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
    expect(_storage.getItem(_key(_a)), savedA);
    expect(_storage.getItem(_key(_b)), savedB);

    await tester.pumpWidget(const SizedBox());
    await pumpCanvas(tester, store);
    _expectView(tester, const Offset(40, -20), 1.5);
  });

  for (final (label, record) in [
    ('missing', null),
    ('malformed JSON', '{'),
    ('wrong shape', '[4, 5, 1]'),
    ('nonnumeric coordinate', '{"x":"4","y":5,"scale":1.5}'),
    ('nonfinite coordinate', '{"x":4,"y":1e999,"scale":1.5}'),
    ('out-of-range coordinate', '{"x":4,"y":1e30,"scale":1.5}'),
    ('missing scale', '{"x":4,"y":5}'),
    ('nonpositive scale', '{"x":4,"y":5,"scale":0}'),
    ('nonfinite scale', '{"x":4,"y":5,"scale":1e999}'),
  ]) {
    testWidgets('$label viewport record opens at the default', (tester) async {
      if (record != null) _storage.setItem(_key(_a), record);
      final store = _savedLibrary();
      await pumpCanvas(tester, store);
      _expectView(tester, Offset.zero, 1);
      await tester.pump(_debounce);
      expect(_storage.getItem(_key(_a)), record);
      expect(store.persisted, isNull);
    });
  }

  for (final zoomIn in [false, true]) {
    testWidgets('clamps saved zoom at the ${zoomIn ? 'upper' : 'lower'} limit without changing pan', (tester) async {
      _storage.setItem(_key(_a), '{"x":40,"y":-20,"scale":${zoomIn ? 10 : 0.01}}');
      await pumpCanvas(tester, _savedLibrary());
      final grid = _grid(tester);
      _expectView(tester, const Offset(40, -20), (zoomIn ? grid.maxScale : grid.minScale)!);
    });
  }

  testWidgets('debounces viewport changes without saving the document', (tester) async {
    final store = _savedLibrary();
    await pumpCanvas(tester, store);
    final grid = _grid(tester)..scrollBy(const Offset(40, -20));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_storage.getItem(_key(_a)), isNull);

    grid
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero)
      ..scrollBy(const Offset(30, 15));
    await tester.pump(const Duration(milliseconds: 299));
    expect(_storage.getItem(_key(_a)), isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(jsonDecode(_storage.getItem(_key(_a))!), {'x': 60, 'y': -10, 'scale': 1.5});
    expect(_storage.getItem(_key(_b)), isNull);
    expect(store.persisted, isNull);

    await tester.pumpWidget(const SizedBox());
    await pumpCanvas(tester, store);
    _expectView(tester, const Offset(60, -10), 1.5);
  });

  testWidgets('a switch before debounce flushes only the outgoing canvas', (tester) async {
    final store = _savedLibrary();
    await pumpCanvas(tester, store);
    _grid(tester).scrollBy(const Offset(40, -20));
    await _openPicker(tester);
    expect(_storage.getItem(_key(_a)), isNull);

    await _select(tester, _b);
    expect(store.library.currentId, _b);
    expect(jsonDecode(_storage.getItem(_key(_a))!), {'x': 40, 'y': -20, 'scale': 1});
    _expectView(tester, Offset.zero, 1);
    await tester.pump(_debounce);
    expect(_storage.getItem(_key(_b)), isNull);
  });

  testWidgets('restores a small offset independently of the outgoing canvas position', (tester) async {
    _storage.setItem(_key(_a), '{"x":1e15,"y":0,"scale":1}');
    _storage.setItem(_key(_b), '{"x":0.25,"y":-0.5,"scale":1.5}');
    await pumpCanvas(tester, _savedLibrary());
    _expectView(tester, const Offset(1_000_000_000_000_000, 0), 1);

    await _openPicker(tester);
    await _select(tester, _b);
    _expectView(tester, const Offset(0.25, -0.5), 1.5);
  });

  testWidgets('navigation does not save the temporary first-launch canvas or its viewport', (tester) async {
    final store = _EmptyLibraryStore();
    await pumpCanvas(tester, store);
    await _openPicker(tester);
    final picker = tester.widget<CanvasFilePicker>(find.byType(CanvasFilePicker));
    final key = _key(picker.controller.library.currentId);
    addTearDown(() => _storage.removeItem(key));
    expect(_storage.getItem(key), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    _grid(tester)
      ..scrollBy(const Offset(40, -20))
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero);
    _expectView(tester, const Offset(40, -20), 1.5);
    await tester.pump(_debounce);
    expect(_storage.getItem(key), isNull);
    expect(store.persisted, isNull);
  });

  testWidgets('deleting the temporary blank does not save its pending view', (tester) async {
    final store = _EmptyLibraryStore();
    await pumpCanvas(tester, store);
    _grid(tester).scrollBy(const Offset(40, -20));
    await tester.pump(_debounce);
    await _openPicker(tester);
    final picker = tester.widget<CanvasFilePicker>(find.byType(CanvasFilePicker));
    final id = picker.controller.library.currentId;
    addTearDown(() => _storage.removeItem(_key(id)));

    await tester.tap(find.byKey(ValueKey('file-tree-node-$id')), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(store.library.currentId, isNot(id));
    _expectView(tester, Offset.zero, 1);
    await tester.pump(_debounce);
    expect(_storage.getItem(_key(id)), isNull);
  });
}

web.Storage get _storage => web.window.localStorage;
String _key(String id) => 'elseplane.viewport.$id';

void _isolate(String id) {
  final key = _key(id);
  _storage.removeItem(key);
  addTearDown(() => _storage.removeItem(key));
}

TestLibraryStore _savedLibrary() => TestLibraryStore()
  ..library = CanvasLibrary(
    currentId: _a,
    files: [
      CanvasFile(id: _a, name: 'First', document: CanvasLibrary.emptyDocument),
      CanvasFile(id: _b, name: 'Second', document: CanvasLibrary.emptyDocument),
    ],
  );

LazyCanvasController _grid(WidgetTester tester) => tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;

void _expectView(WidgetTester tester, Offset offset, double scale) {
  final grid = _grid(tester);
  expect(grid.offset.dx, closeTo(offset.dx, 1e-9));
  expect(grid.offset.dy, closeTo(offset.dy, 1e-9));
  expect(grid.scale, closeTo(scale, 1e-9));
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

class _EmptyLibraryStore extends TestLibraryStore {
  @override
  Future<CanvasLibrary?> load() async => null;
}
