// Verifies workspace reopening and unreadable library preservation.

import 'dart:convert';

import 'package:elseplane/app/app.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/library/canvas_store.dart';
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
    final store = TestCanvasStore(CanvasDocument.fromJson(jsonDecode(jsonEncode(saved.toJson()))));
    await pumpElseplaneApp(tester, libraryStore: store);
    await tester.pumpAndSettle();
    await pumpPastSave(tester);

    final session = canvasSession(tester);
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
    expect(session.controlsId, isNull);
    expect(session.editing, isNull);
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
    expect(tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.focusNode.hasFocus, isFalse);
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
    expect(store.writeCalls, 1, reason: 'Only the failed load may ask to write.');
  });

  testWidgets('a sync that cannot start says so, and the canvas still opens and saves', (tester) async {
    final store = TestCanvasStore();
    await tester.pumpWidget(
      ElseplaneApp(
        services: testServices(library: store, createSync: (_) => throw ArgumentError('Invalid setup')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not start Sync. Your canvases still open and save.'), findsOneWidget);
    expect(find.text('Could not load saved canvas'), findsNothing);
    canvasSession(tester).setBackground(CanvasBackgroundKind.plain);
    await pumpPastSave(tester);
    expect(store.persisted!.background, CanvasBackgroundKind.plain);
  });

  testWidgets('a continuing save failure shows one card until a save succeeds', (tester) async {
    final store = TestCanvasStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          TextElementData(
            id: 'text',
            position: Offset.zero,
            size: const Size(280, 100),
            markdown: 'saved',
            style: const TextNodeStyle(fontFamily: defaultFontFamily),
          ),
        ],
      ),
    );
    await pumpCanvas(tester, store);
    final card = find.descendant(of: find.byType(NotificationHost), matching: find.text('Could not save canvas'));
    Future<void> edit() async {
      tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' changed');
      await pumpPastSave(tester);
    }

    store.failSaves = true;
    await edit();
    expect(card, findsOneWidget);
    await edit();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(store.writes, hasLength(3));
    expect(card, findsOneWidget);

    store.failSaves = false;
    await edit();
    await tester.pumpAndSettle();
    expect(card, findsNothing);

    store.failSaves = true;
    await edit();
    expect(card, findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss notification'));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    await edit();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(card, findsNothing);

    store.failSaves = false;
    await edit();
    store.failSaves = true;
    await edit();
    expect(card, findsOneWidget);
    expect(tester.takeException(), isNull);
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
      color: ExactColor(0xffabcdef),
    ),
    TextElementData(
      id: 'text',
      position: const Offset(80, 180),
      size: const Size(280, 120),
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
      strokeColor: const ExactColor(0xffabcdef),
      fillColor: null,
      strokeWidth: 2,
      text: 'Shape label',
    ),
    PenElementData(
      id: 'pen',
      position: const Offset(600, 450),
      points: const [PenPointData(Offset.zero, pressure: 0.5), PenPointData(Offset(100, 40), pressure: 0.5)],
      color: const ExactColor(0xffabcdef),
      width: 4,
    ),
    ArrowElementData(
      id: 'arrow',
      start: const Offset(600, 560),
      controls: const [Offset(700, 600)],
      end: const Offset(800, 560),
      color: const ExactColor(0xffabcdef),
      strokeStyle: ArrowStrokeStyle.dashed,
      strokeWidth: 2,
    ),
    // An unresolvable URL keeps the test off the network.
    MediaElementData(id: 'media', position: const Offset(950, 450), width: 280, url: 'https:///missing-host'),
  ],
);

class _UnreadableWorkspaceStore extends TestCanvasStore {
  int writeCalls = 0;

  @override
  Future<T> transaction<T>(Future<T> Function(StoreRecords records) action, {required bool write}) async {
    if (write) writeCalls++;
    throw const FormatException('Invalid saved library');
  }
}
