// Verifies workspace reopening and unreadable library preservation.

import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

void main() {
  testWidgets('a saved canvas reopens with every element type, in order and unselected', (tester) async {
    setViewSize(tester, const Size(1600, 1200));
    final saved = _everyElementType();
    final store = TestLibraryStore(CanvasDocument.fromJson(jsonDecode(jsonEncode(saved.toJson()))));
    await pumpElseplaneApp(tester, libraryStore: store);
    await tester.pumpAndSettle();
    await pumpPastSave(tester);

    final session = tester.widget<CanvasPage>(find.byType(CanvasPage)).session!;
    expect(session.document, saved);
    final canvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
    expect(canvas.widgetsWithScreenPositions().map((child) => child.id), saved.elements.map((element) => element.id));
    expect(find.text('Map area'), findsOneWidget);
    expect(find.text('Saved heading', findRichText: true), findsOneWidget);
    expect(tester.widget<CodeElementView>(find.byType(CodeElementView)).resources.controller.text, '{"saved": true}');
    expect(find.text('Shape label'), findsOneWidget);
    expect(find.byType(PenElementView), findsOneWidget);
    expect(find.byType(ArrowElementView), findsOneWidget);
    expect(find.byType(MediaElementView), findsOneWidget);

    expect(session.selectedIds, isEmpty);
    expect(session.activeId, isNull);
    expect(session.editing, isNull);
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
    expect(tester.widget<TextElementView>(find.byType(TextElementView)).resources.focusNode.hasFocus, isFalse);
    expect(tester.widget<CodeElementView>(find.byType(CodeElementView)).resources.focusNode.hasFocus, isFalse);
    expect(store.persisted, isNull, reason: 'Opening a canvas must not rewrite it.');
  });

  testWidgets('unreadable saved libraries are reported without replacement', (
    tester,
  ) async {
    final store = _UnreadableWorkspaceStore();

    await pumpElseplaneApp(tester, libraryStore: store);

    expect(find.byType(TextElementView), findsNothing);
    expect(find.text('Could not load saved canvas'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('toolbar-text')));
    await tester.pump();
    await tester.tapAt(const Offset(120, 200), kind: PointerDeviceKind.mouse);
    await pumpPastSave(tester);
    expect(find.byType(TextElementView), findsNothing);
    expect(store.saveCalls, 0);
  });

  testWidgets('workspace save failures appear as notification cards', (tester) async {
    final store = TestLibraryStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          TextElementData(
            id: 'text',
            position: Offset.zero,
            width: 280,
            height: 100,
            markdown: 'saved',
            style: const TextNodeStyle(fontFamily: defaultFontFamily),
          ),
        ],
      ),
    );
    await pumpCanvas(tester, store);
    final error = StateError('storage unavailable');
    store
      ..failSaves = true
      ..saveError = () => error;

    tester.widget<TextElementView>(find.byType(TextElementView)).resources.insertPastedText(' changed');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    final card = find.descendant(of: find.byType(NotificationHost), matching: find.text('Could not save canvas'));
    expect(card, findsOneWidget);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.insertPastedText(' again');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(card, findsOneWidget);
    expect(tester.takeException(), isNull);
    store.failSaves = false;
  });
}

CanvasDocument _everyElementType() => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    const FrameElementData(
      id: 'frame',
      name: 'Map area',
      position: Offset(40, 120),
      size: Size(500, 400),
      color: Color(0xffabcdef),
    ),
    TextElementData(
      id: 'text',
      position: const Offset(80, 180),
      width: 280,
      height: null,
      markdown: '# Saved heading',
      style: const TextNodeStyle(fontFamily: defaultFontFamily),
      frameId: 'frame',
    ),
    CodeElementData(
      id: 'code',
      position: const Offset(600, 120),
      size: const Size(280, 240),
      language: CodeLanguage.json,
      source: '{"saved": true}',
      title: 'saved.json',
      showLineNumbers: true,
    ),
    ShapeElementData(
      id: 'shape',
      kind: ShapeKind.rectangle,
      position: const Offset(950, 120),
      size: const Size(200, 120),
      strokeColor: const Color(0xffabcdef),
      fillColor: null,
      strokeWidth: 2,
      text: 'Shape label',
    ),
    PenElementData(
      id: 'pen',
      position: const Offset(600, 450),
      size: const Size(100, 40),
      hitSlop: 8,
      points: const [PenPointData(Offset.zero, pressure: 0.5), PenPointData(Offset(100, 40), pressure: 0.5)],
      color: const Color(0xffabcdef),
      width: 4,
    ),
    ArrowElementData(
      id: 'arrow',
      start: const Offset(600, 560),
      controls: const [Offset(700, 600)],
      end: const Offset(800, 560),
      color: const Color(0xffabcdef),
      strokeStyle: ArrowStrokeStyle.dashed,
      strokeWidth: 2,
    ),
    // An unresolvable URL keeps the test off the network.
    MediaElementData(id: 'media', position: const Offset(950, 450), width: 280, url: 'https:///missing-host'),
  ],
);

class _UnreadableWorkspaceStore implements LibraryStore {
  int saveCalls = 0;

  @override
  Future<CanvasLibrary?> load() async => throw const FormatException('Invalid saved library');

  @override
  Future<void> save(CanvasLibrary next, {required CanvasLibrary? previous}) async {
    saveCalls++;
  }
}
