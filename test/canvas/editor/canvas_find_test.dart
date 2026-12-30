import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_search_client.dart';
import 'package:elseplane/canvas/editor/canvas_search_service.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_find_dialog.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squadron/squadron.dart' show Channel, TaskTerminatedException;

import '../test_helpers.dart';

void main() {
  testWidgets('outside dismissal in a short Solid dialog does not press the underlying control', (tester) async {
    setViewSize(tester, const Size(600, 240));
    final session = _session([]);
    final worker = _Worker();
    final search = CanvasSearchClient(session, worker: worker)..start();
    addTearDown(search.dispose);
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight, SurfaceStyle.solid),
        home: Scaffold(
          body: Builder(
            builder: (context) => Align(
              alignment: Alignment.topLeft,
              child: TextButton(
                onPressed: () {
                  presses++;
                  unawaited(
                    showScaleDialog<CanvasFindChoice>(
                      context: context,
                      dimmed: false,
                      builder: (_) => CanvasFindDialog(search: search, rank: (_) => []),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFindDialog), findsNothing);
    expect(presses, 1);
  });

  testWidgets('Find owns arrow keys and Escape, and composition does not choose a result', (tester) async {
    final session = _session([_shape('shape', const Offset(10, 10))]);
    final startup = Completer<Channel>();
    final worker = _Worker(startup: startup.future);
    final search = CanvasSearchClient(session, worker: worker)..start();
    addTearDown(search.dispose);
    CanvasFindChoice? choice;
    var rows = [
      for (var i = 0; i < 200; i++)
        (element: _shape('$i', Offset.zero), lifetime: Object(), type: 'Shape', title: '', excerpt: 'Label $i'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight, SurfaceStyle.solid),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              choice = await showScaleDialog<CanvasFindChoice>(
                context: context,
                dimmed: false,
                builder: (_) => CanvasFindDialog(search: search, rank: (result) => result.hits.isEmpty ? [] : rows),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pump();
    expect(find.text('Preparing search…'), findsOneWidget);
    startup.complete(_Channel());
    await tester.pumpAndSettle();
    expect(find.text('Preparing search…'), findsNothing);
    expect(find.text('No matches'), findsNothing);
    worker.pending.complete({});
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(choice, isNull);
    search.setQuery('');

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // Narrowing a long list must not leave the arrows working with its old length.
    for (final query in ['l', 'label']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pump();
      if (query == 'label') rows = rows.sublist(0, 14);
      worker.pending.complete({
        'shape': ['shapeLabel', '', 'Label 0'],
      });
      await tester.pumpAndSettle();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Label 1').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('Label 0').hitTestable(), findsOneWidget);
    for (var i = 0; i < 15; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(find.text('Label 13').hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'label ');
    await tester.pump();
    expect(find.text('Label 13').hitTestable(), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    final value = field.controller!.value;
    tester.testTextInput.updateEditingValue(value.copyWith(composing: const TextRange(start: 0, end: 2)));
    await tester.pump();
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(CanvasFindDialog), findsOneWidget);
    tester.testTextInput.updateEditingValue(value);
    await tester.pump();
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.value.composing.isCollapsed, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(choice?.row.excerpt, 'Label 13');
  });

  for (final failure in ['cannot start', 'fails during a search']) {
    testWidgets('a worker that $failure reports Search unavailable, never No matches', (tester) async {
      final startup = Completer<Channel>();
      final worker = _Worker(startup: startup.future);
      final search = CanvasSearchClient(_session([_shape('shape', Offset.zero)]), worker: worker)..start();
      addTearDown(search.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildThemeData(starlessLight, SurfaceStyle.solid),
          home: Scaffold(
            body: CanvasFindDialog(search: search, rank: (_) => []),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.pump();
      expect(find.text('Search unavailable'), findsNothing);

      if (failure == 'cannot start') {
        startup.completeError(StateError('Worker did not start'));
      } else {
        startup.complete(_Channel());
        await tester.pumpAndSettle();
        worker.pending.completeError(StateError('Worker failed'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Search unavailable'), findsOneWidget);
      expect(find.text('No matches'), findsNothing);

      await tester.enterText(find.byType(TextField), 'another phrase');
      await tester.pumpAndSettle();
      expect(find.text('Search unavailable'), findsOneWidget);
      expect(find.text('No matches'), findsNothing);
    });
  }

  testWidgets('keeps pending rows visible but inactive and removes results when the canvas retires', (tester) async {
    final session = _session([_shape('shape', Offset.zero)]);
    final worker = _Worker();
    final search = CanvasSearchClient(session, worker: worker)..start();
    final lifetime = Object();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight, SurfaceStyle.solid),
        home: Scaffold(
          body: CanvasFindDialog(
            search: search,
            rank: (result) => [
              (
                element: session.element('shape')!,
                lifetime: lifetime,
                type: 'Shape',
                title: '',
                excerpt: result.hits['shape']!.last,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'old');
    await tester.pump();
    worker.pending.complete({
      'shape': ['shapeLabel', '', 'old'],
    });
    await tester.pumpAndSettle();
    final row = find.byKey(ObjectKey(lifetime));
    final oldButton = tester.widget<TextButton>(row);
    await tester.enterText(find.byType(TextField), 'new');
    await tester.pump();
    expect(find.text('Preparing search…'), findsNothing);
    expect(find.text('No matches'), findsNothing);
    expect(find.text('old').hitTestable(), findsOneWidget);
    expect(tester.widget<TextButton>(row).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    oldButton.onPressed!();
    await tester.pump();
    expect(find.byType(CanvasFindDialog), findsOneWidget);
    worker.pending.complete({
      'shape': ['shapeLabel', '', 'new'],
    });
    await tester.pumpAndSettle();
    oldButton.onPressed!();
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFindDialog), findsOneWidget);
    expect(find.text('new'), findsWidgets);
    expect(tester.widget<TextButton>(row).onPressed, isNotNull);

    session.endLifetime();
    search.dispose();
    await tester.pumpAndSettle();
    expect(find.byKey(ObjectKey(lifetime)), findsNothing);
    expect(find.text('Canvas changed. Reopen Find to search the current canvas.'), findsOneWidget);
  });

  testWidgets('Find omits excerpts for title matches and lists frames and PDFs in the empty prompt', (tester) async {
    final session = _session([_shape('shape', Offset.zero)]);
    final worker = _Worker();
    final search = CanvasSearchClient(session, worker: worker)..start();
    addTearDown(search.dispose);
    final rows = [
      (element: _shape('frame', Offset.zero), lifetime: Object(), type: 'Frame', title: 'Needle', excerpt: ''),
      (element: _shape('pdf', Offset.zero), lifetime: Object(), type: 'PDF', title: 'Needle', excerpt: ''),
      (element: _shape('code', Offset.zero), lifetime: Object(), type: 'Code', title: 'Needle', excerpt: ''),
      (element: _shape('shape', Offset.zero), lifetime: Object(), type: 'Shape', title: '', excerpt: 'Needle'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight, SurfaceStyle.solid),
        home: Scaffold(
          body: CanvasFindDialog(search: search, rank: (_) => rows),
        ),
      ),
    );
    expect(find.text('Search text, code, shape labels, frames, and PDFs'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Needle');
    await tester.pump();
    worker.pending.complete({});
    await tester.pumpAndSettle();

    final list = find.byType(ListView);
    expect(find.descendant(of: list, matching: find.text('Frame · Needle')), findsOneWidget);
    expect(find.descendant(of: list, matching: find.text('PDF · Needle')), findsOneWidget);
    expect(find.descendant(of: list, matching: find.text('Code · Needle')), findsOneWidget);
    expect(find.descendant(of: list, matching: find.text('Needle')), findsOneWidget);
    final heights = [for (final row in rows) tester.getSize(find.byKey(ObjectKey(row.lifetime))).height];
    expect(heights.toSet(), hasLength(1));
  });

  testWidgets('Control+F ranks offscreen hits and centers a rotated block without changing zoom or selection', (
    tester,
  ) async {
    final code = CodeElementData(
      id: 'far',
      position: const Offset(14000, 15000),
      size: const Size(480, 320),
      rotation: 0.5,
      title: 'Needle',
      source: '',
      language: CodeLanguage.plainText,
      showLineNumbers: false,
    );
    const frame = FrameElementData(
      id: 'frame',
      position: Offset(600, 400),
      size: Size(500, 300),
      color: ExactColor(0xff000000),
      name: 'Needle',
    );
    final pdf = MediaElementData(
      id: 'pdf',
      position: const Offset(2000, 1500),
      width: 480,
      url: 'attachments/11111111-1111-4111-8111-111111111111.pdf',
      pdf: newPdfView('Needle.pdf'),
    );
    final session = _session([code, frame, pdf, _shape('near', const Offset(40, 40))])..setSelection(['near']);
    final document = session.document;
    List<String>? ids;
    List<String>? types;
    var pickId = 'far';
    final grid = await _pumpCanvas(
      tester,
      session,
      onOpenFind: (_, rank) async {
        final rows = rank((
          document: document,
          hits: {
            'far': ['title', 'Needle', ''],
            'frame': ['title', 'Needle', ''],
            'pdf': ['title', 'Needle', ''],
            'near': ['shapeLabel', '', 'Needle'],
          },
        ));
        ids = rows.map((row) => row.element.id).toList();
        types = rows.map((row) => row.type).toList();
        return (row: rows.firstWhere((row) => row.element.id == pickId), query: 'Needle');
      },
    );
    grid.updateScalebyDelta(-0.9);
    await tester.pump();
    final zoom = grid.scale;
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(ids, ['near', 'frame', 'pdf', 'far']);
    expect(types, ['Shape', 'Frame', 'PDF', 'Code']);
    final layout = grid.getInfo('far');
    final codeCenter = layout.gsPosition + layout.childSize!.center(Offset.zero);
    expect((grid.offset + grid.canvasSize.center(Offset.zero) / zoom - codeCenter).distance, lessThan(0.01));
    expect(grid.scale, zoom);
    expect(session.selectedIds, {'near'});
    expect(session.document.viewport, (offset: grid.offset, scale: zoom));
    expect(session.document.copyWith(viewport: document.viewport), document);

    pickId = 'frame';
    await pressCommand(tester, LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    final frameCenter = (frame.position & frame.size).center;
    expect((grid.offset + grid.canvasSize.center(Offset.zero) / zoom - frameCenter).distance, lessThan(0.01));
    expect(grid.scale, zoom);
    expect(session.selectedIds, {'near'});
  });

  for (final reuseId in [false, true]) {
    testWidgets('Find handles a never-rendered Markdown target (reused ID: $reuseId)', (tester) async {
      const id = 'far';
      final note = TextElementData(
        id: id,
        position: const Offset(14000, 15000),
        size: const Size(220, 120),
        markdown: 'Needle\n\n${'One paragraph.\n\n' * 5}',
        style: const TextNodeStyle(fontFamily: 'JetBrains Mono', background: BlockBackgroundKind.transparent),
      );
      final session = _session([note]);
      final grid = await _pumpCanvas(
        tester,
        session,
        disableAnimations: true,
        onOpenFind: (_, rank) async {
          final row = rank((
            document: session.document,
            hits: {
              id: ['markdown', '', 'Needle'],
            },
          )).single;
          if (reuseId) {
            session
              ..remove([id])
              ..insert([note]);
          }
          return (row: row, query: 'Needle');
        },
      );
      final before = grid.offset;
      await pressCommand(tester, LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      if (reuseId) {
        expect(grid.offset, before);
      } else {
        final center = note.size.center(note.position);
        expect((grid.offset + grid.canvasSize.center(Offset.zero) / grid.scale - center).distance, lessThan(0.01));
      }
      expect(grid.scale, 1);
    });
  }
}

Future<LazyCanvasController> _pumpCanvas(
  WidgetTester tester,
  EditorSession session, {
  required Future<CanvasFindChoice?> Function(CanvasSearchClient, List<CanvasFindRow> Function(CanvasSearchResults))
  onOpenFind,
  bool disableAnimations = false,
}) async {
  await tester.pumpWidget(
    provideEditor(
      session: session,
      child: MaterialApp(
        theme: buildThemeData(starlessLight, SurfaceStyle.solid).copyWith(platform: TargetPlatform.linux),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(
          body: CanvasView(
            session: session,
            chrome: const SizedBox.shrink(),
            onOpenLibrary: (_) async {},
            onOpenFind: onOpenFind,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;
}

EditorSession _session(List<CanvasElementData> elements) {
  final session = EditorSession(CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements));
  addTearDown(session.dispose);
  return session;
}

ShapeElementData _shape(String id, Offset position) => ShapeElementData(
  id: id,
  position: position,
  size: const Size(100, 100),
  kind: ShapeKind.rectangle,
  strokeColor: const ExactColor(0xff000000),
  fillColor: null,
  strokeWidth: 2,
  text: 'Needle',
);

class _Channel extends Fake implements Channel;

final class _Worker extends CanvasSearchServiceWorker {
  _Worker({this.startup});

  final Future<Channel>? startup;
  late Completer<Map<String, List<String>>> pending;

  @override
  Future<Channel> start() => startup ?? Future.value(_Channel());

  @override
  Future<void> update({
    required List<String> removed,
    required Map<String, String> markdown,
    required Map<String, String> titles,
    required Map<String, String> codeSources,
    required Map<String, String> shapeLabels,
  }) async {}

  @override
  Future<String> search(String phrase) async {
    final hits = await (pending = Completer()).future;
    return jsonEncode([
      for (final entry in hits.entries) ...[entry.key, ...entry.value],
    ]);
  }

  @override
  void terminate([TaskTerminatedException? ex]) {}
}
