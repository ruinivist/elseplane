import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_search_client.dart';
import 'package:elseplane/canvas/editor/canvas_search_service.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:squadron/squadron.dart';

void main() {
  test('same-ID conversions replace indexed fields in both directions', () async {
    final session = _session('shape');
    final text = TextElementData(
      id: 'a',
      position: Offset.zero,
      width: 300,
      height: null,
      markdown: 'body',
      style: const TextNodeStyle(fontFamily: 'Inter'),
    );
    session.insert([text]);
    final worker = _Worker();
    final client = CanvasSearchClient(session, worker: worker)..start();
    addTearDown(client.dispose);
    worker.startup.complete(_Channel());
    await _flush();
    worker.updated.single.complete();
    await _flush();
    session.convertElements([
      CodeElementData(
        id: 'a',
        position: Offset.zero,
        size: codeBlockMinimumSize,
        language: CodeLanguage.plainText,
        source: 'body',
        title: '',
        showLineNumbers: true,
      ),
    ]);
    await _flush();
    expect(worker.removals.last, ['a']);
    expect(worker.fields.last.markdown, isEmpty);
    expect(worker.fields.last.code, {'a': 'body'});
    worker.updated.last.complete();
    await _flush();
    session.convertElements([text]);
    await _flush();
    expect(worker.removals.last, ['a']);
    expect(worker.fields.last.markdown, {'a': 'body'});
    expect(worker.fields.last.code, isEmpty);
    worker.updated.last.complete();
    await _flush();
    expect(client.ready, isTrue);
  });

  test('warms the latest snapshot, then sends only changed searchable fields', () async {
    final session = _session('first');
    final worker = _Worker();
    final client = CanvasSearchClient(session, worker: worker);
    addTearDown(client.dispose);

    client
      ..setQuery('initial')
      ..start();
    await _flush();
    session.setShapeText('shape', 'second');
    worker.startup.complete(_Channel());
    await _flush();
    expect(worker.updates, [
      {'shape': 'second'},
    ]);
    expect(client.ready, isFalse);
    session.setShapeText('shape', 'third');
    worker.updated.single.complete();
    await _flush();
    expect(worker.updates, [
      {'shape': 'second'},
      {'shape': 'third'},
    ]);
    expect(worker.queries, isEmpty);
    worker.updated.last.complete();
    await _flush();
    expect(worker.queries, ['initial']);
    worker.searched.single.complete({});
    await _flush();
    expect(client.results?.hits, isEmpty);

    session
      ..finishOperation()
      ..move(['shape'], const Offset(10, 0))
      ..finishOperation();
    await _flush();
    expect(client.ready, isTrue);
    expect(client.results?.document, same(session.document));
    expect(worker.updates, hasLength(2));
    expect(worker.queries, ['initial']);

    session
      ..undo()
      ..undo();
    await _flush();
    expect(worker.updates.last, {'shape': 'first'});
    worker.updated.last.complete();
    await _flush();
    worker.searched.last.complete({});
    await _flush();
    session.redo();
    await _flush();
    expect(worker.updates.last, {'shape': 'third'});
    worker.updated.last.complete();
    await _flush();
    worker.searched.last.complete({});
    await _flush();
    session.remove(['shape']);
    await _flush();
    expect(worker.removals.last, ['shape']);
    worker.updated.last.complete();
    await _flush();
    worker.searched.last.complete({});
    await _flush();
    expect(client.ready, isTrue);
  });

  test('ignores superseded replies and sends only the latest pending query', () async {
    final session = _session('label');
    final worker = _Worker()..startup.complete(_Channel());
    final client = CanvasSearchClient(session, worker: worker);
    addTearDown(client.dispose);

    client
      ..start()
      ..setQuery('l');
    await _flush();
    worker.updated.single.complete();
    await _flush();
    expect(worker.queries, ['l']);

    client
      ..setQuery('la')
      ..setQuery('label');
    session.setShapeText('shape', 'new label');
    worker.searched.single.complete({
      'shape': ['shapeLabel', '', 'old label'],
    });
    await _flush();
    expect(client.results, isNull);
    expect(worker.queries, ['l']);
    expect(worker.updates.last, {'shape': 'new label'});
    worker.updated.last.complete();
    await _flush();
    expect(worker.queries, ['l', 'label']);
    worker.searched.last.complete({
      'shape': ['shapeLabel', '', 'new label'],
    });
    await _flush();
    expect(client.results?.hits['shape']?.last, 'new label');
  });

  test('tool-only undo keeps Find ready when equal content used a different snapshot', () async {
    final session = _session('label');
    final original = session.document;
    session
      ..chooseTool(CanvasTool.pen)
      ..setShapeText('shape', 'temporary')
      ..setShapeText('shape', 'label')
      ..finishOperation();
    final live = session.document;
    expect(live, original);
    expect(live, isNot(same(original)));

    final worker = _Worker()..startup.complete(_Channel());
    final client = CanvasSearchClient(session, worker: worker)
      ..start()
      ..setQuery('label');
    addTearDown(client.dispose);
    await _flush();
    worker.updated.single.complete();
    await _flush();
    worker.searched.single.complete({
      'shape': ['shapeLabel', '', 'label'],
    });
    await _flush();

    session.undo();
    await _flush();
    expect(session.tool, CanvasTool.select);
    expect(session.document, same(live));
    expect(client.ready, isTrue);
    expect(client.results?.hits['shape']?.last, 'label');
    expect(worker.updates, hasLength(1));
    expect(worker.queries, ['label']);
  });

  test('viewport changes keep Find ready and do not repeat a running query', () async {
    final session = _session('label');
    final worker = _Worker()..startup.complete(_Channel());
    final client = CanvasSearchClient(session, worker: worker)
      ..start()
      ..setQuery('label');
    addTearDown(client.dispose);
    await _flush();
    worker.updated.single.complete();
    await _flush();
    expect(worker.queries, ['label']);

    session.setViewport((offset: const Offset(4, 8), scale: 1.5));
    expect(client.ready, isTrue);
    worker.searched.single.complete({
      'shape': ['shapeLabel', '', 'label'],
    });
    await _flush();
    session.setViewport(defaultCanvasViewport);
    expect(client.results?.hits['shape']?.last, 'label');
    expect(client.results?.document, same(session.document));
    expect(worker.queries, ['label']);
    expect(worker.updates, hasLength(1));
  });

  test('retires a replaced session even when its worker opens late', () async {
    final previous = _session('old');
    final worker = _Worker();
    final retired = CanvasSearchClient(previous, worker: worker)..start();
    await _flush();
    previous.endLifetime();
    retired.dispose();
    final replacement = _session('new');
    final replacementWorker = _Worker()..startup.complete(_Channel());
    final live = CanvasSearchClient(replacement, worker: replacementWorker)..start();
    addTearDown(live.dispose);

    worker.startup.complete(_Channel());
    await _flush();
    expect(worker.terminations, 1);
    expect(worker.updates, isEmpty);
    expect(replacementWorker.updates.single, {'shape': 'new'});
    expect(retired.results, isNull);
  });

  testWidgets('reports a timed out startup and closes a connection that opens afterward', (tester) async {
    final session = _session('label');
    final worker = _Worker();
    final client = CanvasSearchClient(session, worker: worker)..start();
    addTearDown(client.dispose);

    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(client.unavailable, isTrue);
    expect(client.ready, isFalse);
    expect(client.results, isNull);
    worker.startup.complete(_Channel());
    await tester.pump();
    expect(worker.terminations, 1);
    expect(worker.updates, isEmpty);
  });

  test('reports a worker error without publishing empty results', () async {
    final session = _session('label');
    final worker = _Worker()..startup.complete(_Channel());
    final client = CanvasSearchClient(session, worker: worker)..start();
    addTearDown(client.dispose);
    await _flush();
    worker.updated.single.completeError(StateError('worker unavailable'));
    await _flush();

    expect(client.unavailable, isTrue);
    expect(client.ready, isFalse);
    expect(client.results, isNull);
    expect(worker.terminations, 1);
  });
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

EditorSession _session(String text) {
  const color = Color(0xff000000);
  final session = EditorSession(
    CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        ShapeElementData(
          id: 'shape',
          position: Offset.zero,
          size: const Size.square(100),
          kind: ShapeKind.rectangle,
          strokeColor: color,
          fillColor: null,
          strokeWidth: 2,
          text: text,
          autoArrange: false,
        ),
      ],
    ),
    initialColor: color,
  );
  addTearDown(session.dispose);
  return session;
}

class _Channel extends Fake implements Channel;

final class _Worker extends CanvasSearchServiceWorker {
  final startup = Completer<Channel>();
  final fields = <({Map<String, String> markdown, Map<String, String> code})>[];
  final updates = <Map<String, String>>[];
  final removals = <List<String>>[];
  final updated = <Completer<void>>[];
  final queries = <String>[];
  final searched = <Completer<Map<String, List<String>>>>[];
  int terminations = 0;

  @override
  Future<Channel> start() => startup.future;

  @override
  Future<void> update({
    required List<String> removed,
    required Map<String, String> markdown,
    required Map<String, String> codeTitles,
    required Map<String, String> codeSources,
    required Map<String, String> shapeLabels,
  }) {
    fields.add((markdown: markdown, code: codeSources));
    updates.add(shapeLabels);
    removals.add(removed);
    final completion = Completer<void>();
    updated.add(completion);
    return completion.future;
  }

  @override
  Future<String> search(String phrase) async {
    queries.add(phrase);
    final completion = Completer<Map<String, List<String>>>();
    searched.add(completion);
    final hits = await completion.future;
    return jsonEncode([
      for (final entry in hits.entries) ...[entry.key, ...entry.value],
    ]);
  }

  @override
  void terminate([TaskTerminatedException? ex]) => terminations++;
}
