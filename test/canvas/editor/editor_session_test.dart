// Checks editor ownership and typed history.
// Exercises session operations without widgets, storage, or browser APIs.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Fixtures ----------

ShapeElementData _shape(String id, {bool auto = false}) => ShapeElementData(
  id: id,
  position: Offset.zero,
  size: const Size(100, 100),
  kind: ShapeKind.rectangle,
  strokeColor: const Color(0xff000000),
  fillColor: null,
  strokeWidth: 2,
  autoArrange: auto,
);

CanvasDocument _document(List<CanvasElementData> elements) =>
    CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements);

const _startAttachment = ArrowAttachment(targetId: 'a', side: ArrowAnchorSide.right);
const _endAttachment = ArrowAttachment(targetId: 'b', side: ArrowAnchorSide.left);

final _attachedArrow = ArrowElementData(
  id: 'arrow',
  start: const Offset(100, 50),
  controls: const [Offset(150, 75)],
  end: const Offset(200, 50),
  color: const Color(0xff000000),
  strokeStyle: ArrowStrokeStyle.solid,
  strokeWidth: 2,
  startAttachment: _startAttachment,
  endAttachment: _endAttachment,
);

EditorSession _session(List<CanvasElementData> elements) {
  final session = EditorSession(_document(elements), initialColor: const Color(0xff000000));
  addTearDown(session.dispose);
  return session;
}

// ---------- Operations and history ----------

void main() {
  test('index labels accept text, code and unlabeled shapes without editing their contents', () {
    final session = _session([
      TextElementData(
        id: 'text',
        position: Offset.zero,
        width: 200,
        height: null,
        markdown: 'Body',
        style: const TextNodeStyle(fontFamily: 'Inter'),
      ),
      CodeElementData(
        id: 'code',
        position: Offset.zero,
        size: const Size(300, 300),
        language: CodeLanguage.dart,
        source: 'Source',
        title: 'Title',
        showLineNumbers: true,
      ),
      _shape('shape'),
      MediaElementData(id: 'media', position: Offset.zero, width: 200, url: ''),
    ]);
    final elements = session.document.elements;
    session
      ..setActive('shape')
      ..setSelection(['text', 'shape'])
      ..setElementIndexLabel('text', '  Start here  ')
      ..setElementIndexLabel('shape', 'Diagram')
      ..setElementIndexLabel('code', 'Example');
    expect(session.document.index.map((node) => node.elementId), ['text', 'shape', 'code']);
    expect(session.elementIndexLabel('text'), 'Start here');
    expect(session.document.elements, same(elements));
    expect(session.selectedIds, {'text', 'shape'});
    expect(session.activeId, 'shape');

    session.undo();
    final undone = session.document;
    session
      ..setElementIndexLabel('text', ' Start here ')
      ..setElementIndexLabel('code', ' ')
      ..setElementIndexLabel('media', 'Media')
      ..setElementIndexLabel('missing', 'Missing');
    expect(session.document, same(undone));
    session.redo();
    expect(session.elementIndexLabel('code'), 'Example');
    final index = session.document.index;
    session.setMarkdown('text', 'Changed');
    expect(session.document.elements.last.id, 'text');
    expect(session.document.index, same(index));
  });

  test('index moves preserve subtrees, reject cycles and no-ops, and leave redo intact', () {
    final session = _session([
      for (final id in ['a', 'b', 'c', 'd']) _shape(id),
    ]);
    for (final id in ['a', 'b', 'c', 'd']) {
      session.setElementIndexLabel(id, id);
    }
    final elements = session.document.elements;
    session.moveIndexNode('c', 'b', CanvasIndexDropPosition.inside);
    final subtree = session.document.index[1];
    session.moveIndexNode('b', 'd', CanvasIndexDropPosition.after);
    expect(session.document.index.map((node) => node.elementId), ['a', 'd', 'b']);
    expect(session.document.index.last, same(subtree));
    expect(session.canMoveIndexNode('d', 'c', CanvasIndexDropPosition.before), isTrue);
    session.moveIndexNode('d', 'c', CanvasIndexDropPosition.before);
    expect(session.document.index.last.children.map((node) => node.elementId), ['d', 'c']);
    expect(session.document.elements, same(elements));
    final moved = session.document;
    session.undo();
    final restored = session.document;
    for (final (source, target, position) in [
      ('b', 'c', CanvasIndexDropPosition.inside),
      ('b', 'c', CanvasIndexDropPosition.before),
      ('b', 'b', CanvasIndexDropPosition.after),
      ('d', 'b', CanvasIndexDropPosition.before),
      ('c', 'b', CanvasIndexDropPosition.inside),
      ('missing', 'a', CanvasIndexDropPosition.after),
      ('a', 'missing', CanvasIndexDropPosition.after),
    ]) {
      expect(session.canMoveIndexNode(source, target, position), isFalse);
      session.moveIndexNode(source, target, position);
    }
    expect(session.document, same(restored));
    session.redo();
    expect(session.document, same(moved));
    session.setElementIndexLabel('d', 'Renamed');
    expect(session.document.index.last.children.map((node) => node.label), ['Renamed', 'c']);
  });

  test('clearing and batch deletion splice surviving descendants in place, atomically with arrow detachment', () {
    final session = _session([
      for (final id in ['left', 'a', 'b', 'c', 'right']) _shape(id),
      _attachedArrow,
    ]);
    for (final id in ['left', 'a', 'b', 'c', 'right']) {
      session.setElementIndexLabel(id, id);
    }
    session
      ..moveIndexNode('c', 'b', CanvasIndexDropPosition.inside)
      ..moveIndexNode('b', 'a', CanvasIndexDropPosition.inside);
    final original = session.document;
    session.setElementIndexLabel('b', ' ');
    expect(session.document.index[1].children.single, same(original.index[1].children.single.children.single));
    expect(session.element('b'), isNotNull);
    session.undo();
    expect(session.document, same(original));

    final publications = <CanvasDocument>[];
    session.documentChanges.addListener(() => publications.add(session.document));
    session
      ..remove(['b', 'a'])
      ..finishOperation();
    final removed = session.document;
    expect(publications, [removed]);
    expect(removed.index.map((node) => node.elementId), ['left', 'c', 'right']);
    expect(removed.elements.map((element) => element.id), ['left', 'c', 'right', 'arrow']);
    final arrow = session.element('arrow')! as ArrowElementData;
    expect(arrow.startAttachment, isNull);
    expect(arrow.endAttachment, isNull);
    session.undo();
    expect(session.document, same(original));
    session.redo();
    expect(session.document, same(removed));
  });

  test('tool and active ID listeners ignore geometry and follow editor transitions', () {
    final session = _session([_shape('a')]);
    final tools = <CanvasTool>[];
    final activeIds = <String?>[];
    session.toolListenable.addListener(() => tools.add(session.toolListenable.value));
    session.activeIdListenable.addListener(() => activeIds.add(session.activeIdListenable.value));

    session
      ..setActive('a')
      ..setSelection(['a'])
      ..move(['a'], const Offset(10, 0));
    expect(activeIds, ['a']);
    expect(tools, isEmpty);

    session
      ..chooseTool(CanvasTool.shape)
      ..insert([_shape('b')], returnToSelect: true)
      ..setActive('b')
      ..undo()
      ..setActive('a')
      ..remove(['a']);
    expect(tools, [CanvasTool.shape, CanvasTool.select, CanvasTool.shape]);
    expect(activeIds, ['a', null, 'b', null, 'a', null]);
  });

  test('insertion validates relationships against the prospective document', () {
    final session = _session([_shape('a')]);
    final original = session.document;
    expect(() => _session([_attachedArrow]), throwsArgumentError);
    expect(() => session.insert([_attachedArrow]), throwsArgumentError);
    expect(session.document, same(original));
    session.insert([_attachedArrow, _shape('b')]);
    expect(session.document.elements.map((value) => value.id), ['a', 'arrow', 'b']);
  });

  test('endpoint edits validate before publishing and preserve the opposite binding and controls', () {
    final session = _session([_attachedArrow, _shape('a'), _shape('b')]);
    final original = session.document;
    var publications = 0;
    session.documentChanges.addListener(() => publications++);
    expect(
      () => session.setArrowEndpoint(
        'arrow',
        start: false,
        position: Offset.zero,
        opposite: Offset.zero,
        attachment: const ArrowAttachment(targetId: 'arrow', side: ArrowAnchorSide.left),
      ),
      throwsFormatException,
    );
    expect(session.document, same(original));
    expect(publications, 0);

    session.setArrowEndpoint(
      'arrow',
      start: false,
      position: const Offset(220, 50),
      opposite: const Offset(90, 50),
      attachment: _endAttachment,
    );
    expect(session.document, same(original));
    expect(publications, 0);

    const resolvedStart = Offset(190, 50);
    session.setArrowEndpoint(
      'arrow',
      start: false,
      position: resolvedStart,
      opposite: resolvedStart,
      attachment: _startAttachment,
    );
    final attached = session.element('arrow')! as ArrowElementData;
    expect(attached, _attachedArrow.copyWith(end: resolvedStart, endAttachment: _startAttachment));
    expect(session.document.elements.last, attached);
    session
      ..finishOperation()
      ..setArrowEndpoint('arrow', start: false, position: resolvedStart, opposite: resolvedStart);
    final detached = session.element('arrow')! as ArrowElementData;
    expect((detached.end - resolvedStart).distance, closeTo(arrowMinimumLength, 0.001));
    expect(detached, attached.copyWith(end: detached.end, clearEndAttachment: true));
    expect(publications, 2);
    session
      ..finishOperation()
      ..undo();
    expect(session.element('arrow'), attached);
    session.undo();
    expect(session.document, original);
  });

  test('removal frees only affected ends and groups resolved positions and fallbacks into one undo', () {
    final session = _session([_attachedArrow, _shape('a'), _shape('b')]);
    final original = session.document;
    final snapshots = <CanvasDocument>[];
    session.documentChanges.addListener(() => snapshots.add(session.document));
    const resolved = Offset(123, 45);
    session
      ..remove(['a'], resolvedEnds: {'arrow': (start: resolved, end: Offset.zero)})
      ..remove(['b'])
      ..finishOperation();
    final detachedStart = _attachedArrow.copyWith(start: resolved, clearStartAttachment: true);
    expect(snapshots[0].elements, [detachedStart, _shape('b')]);
    expect(snapshots[1].elements, [detachedStart.copyWith(clearEndAttachment: true)]);
    session.undo();
    expect(session.document, original);
    session.redo();
    expect(session.document, snapshots[1]);
  });

  test('moving a target leaves its arrow unchanged and explicit arrow moves keep bound fallbacks', () {
    final arrow = _attachedArrow.copyWith(clearEndAttachment: true);
    final session = _session([arrow, _shape('a')]);
    const delta = Offset(12, 7);
    session.move(['a'], delta);
    expect(session.document.elements.first, same(arrow));
    session.move(['a', 'arrow'], delta);
    expect(
      session.element('arrow'),
      arrow.copyWith(end: arrow.end + delta, controls: [arrow.controls.single + delta]),
    );
  });

  test('shape text edits validate fields, promote, and group history', () {
    final shape = _shape('shape', auto: true);
    final other = _shape('other');
    final session = _session([shape, other])..editField((id: 'shape', field: EditorField.shapeText));
    expect(session.editing?.field, EditorField.shapeText);
    expect(() => session.editField((id: 'other', field: EditorField.shapeText)), returnsNormally);
    expect(() => session.editField((id: 'missing', field: EditorField.shapeText)), throwsArgumentError);
    expect(() => session.editField((id: 'other', field: EditorField.markdown)), throwsArgumentError);
    session.editField((id: 'shape', field: EditorField.shapeText));

    var publications = 0;
    session.documentChanges.addListener(() => publications++);
    const text = 'label — 世界 🌿';
    session.setShapeText('shape', text);
    expect(session.document.elements.map((element) => element.id), ['other', 'shape']);
    expect((session.element('shape')! as ShapeElementData).text, text);
    session.setShapeText('shape', text);
    expect(publications, 1);
    session
      ..editField(null)
      ..undo();
    expect(session.editing, isNull);
    expect(session.document.elements.map((element) => element.id), ['shape', 'other']);
    expect((session.element('shape')! as ShapeElementData).text, '');
    session.redo();
    expect((session.element('shape')! as ShapeElementData).text, text);
  });

  test('unchanged shape text edits preserve redo history', () {
    final session = _session([_shape('shape')])
      ..move(['shape'], const Offset(10, 0))
      ..finishOperation()
      ..undo()
      ..setShapeText('shape', '')
      ..finishOperation()
      ..redo();
    expect((session.element('shape')! as ShapeElementData).position, const Offset(10, 0));
  });

  test('typed equality compares independently decoded nested values', () {
    final document = _document([
      _shape('shape'),
      TextElementData(
        id: 'text',
        position: Offset.zero,
        width: 200,
        height: null,
        markdown: 'text',
        style: const TextNodeStyle(fontFamily: 'unavailable font'),
      ),
      CodeElementData(
        id: 'code',
        position: Offset.zero,
        size: const Size(300, 300),
        language: CodeLanguage.dart,
        source: 'source',
        title: 'title',
        showLineNumbers: true,
      ),
      MediaElementData(id: 'media', position: Offset.zero, width: 200, url: ''),
      PenElementData(
        id: 'pen',
        position: Offset.zero,
        size: const Size(40, 20),
        hitSlop: 6,
        color: const Color(0xff000000),
        width: 3,
        points: const [PenPointData(Offset.zero, pressure: 0.5)],
      ),
      ArrowElementData(
        id: 'arrow',
        start: Offset.zero,
        controls: const [Offset(50, 40)],
        end: const Offset(100, 0),
        color: const Color(0xff000000),
        strokeStyle: ArrowStrokeStyle.solid,
        strokeWidth: 2,
      ),
    ]);
    final decoded = CanvasDocument.fromJson(document.toJson());
    expect(decoded, document);
    expect(decoded.hashCode, document.hashCode);
    expect(decoded.elements, isNot(same(document.elements)));
    expect(decoded.copyWith(elements: decoded.elements.reversed.toList()), isNot(document));
  });

  test('group moves publish complete immutable snapshots and undo once', () {
    final session = _session([_shape('a', auto: true), _shape('b', auto: true), _shape('c')]);
    final original = session.document;
    final snapshots = <CanvasDocument>[];
    session
      ..documentChanges.addListener(() => snapshots.add(session.document))
      ..move(['a', 'b'], const Offset(10, 5))
      ..move(['a', 'b'], const Offset(20, 10))
      ..finishOperation();
    expect(snapshots, hasLength(2));
    expect(snapshots.first.elements.map((a) => a.id), ['c', 'a', 'b']);
    expect((snapshots.first.elements.last as ShapeElementData).position, const Offset(10, 5));
    expect((original.elements.first as ShapeElementData).position, Offset.zero);
    session.undo();
    expect(session.document, original);
    session.redo();
    expect(session.document, snapshots[1]);
  });

  test('no-ops including net-zero operations preserve redo', () {
    final session = _session([_shape('a')])
      ..move(['a'], const Offset(10, 0))
      ..finishOperation()
      ..undo()
      ..move(['a'], Offset.zero)
      ..move(['a'], const Offset(4, 0))
      ..move(['a'], const Offset(-4, 0))
      ..finishOperation()
      ..redo();
    expect((session.document.elements.single as ShapeElementData).position, const Offset(10, 0));
  });

  test('media source edits preserve raw text through undo and redo', () {
    final original = MediaElementData(
      id: 'media',
      position: Offset.zero,
      width: 200,
      url: 'https://example.com/original.png',
    );
    final session = _session([original]);
    const source = '  example.com/articles/design?ref=canvas#section  ';
    expect(session.setMediaUrl('media', source), isTrue);
    session.finishOperation();
    final changed = session.element('media')! as MediaElementData;
    expect(changed.url, source);
    expect(isLinkMediaSource(changed.url), isTrue);

    session.undo();
    expect(session.element('media'), original);
    session.redo();
    expect(session.element('media'), changed);
  });

  test('tool-only history preserves selection without document publication', () {
    final session = _session([_shape('a')]);
    var writes = 0;
    session
      ..documentChanges.addListener(() => writes++)
      ..setSelection(['a'])
      ..chooseTool(CanvasTool.pen)
      ..undo();
    expect(session.tool, CanvasTool.select);
    expect(session.selectedIds, {'a'});
    session.redo();
    expect(session.tool, CanvasTool.pen);
    expect(writes, 0);
  });

  test('placement and automatic Select transition share one operation', () {
    final session = _session([])
      ..chooseTool(CanvasTool.shape)
      ..insert([_shape('new')], returnToSelect: true)
      ..undo();
    expect(session.document.elements, isEmpty);
    expect(session.tool, CanvasTool.shape);
    session.undo();
    expect(session.tool, CanvasTool.select);
    session
      ..redo()
      ..redo();
    expect(session.document.elements.single.id, 'new');
    expect(session.tool, CanvasTool.select);
  });

  test('source and title are separate content groups', () {
    final session =
        _session([
            CodeElementData(
              id: 'code',
              position: Offset.zero,
              size: const Size(300, 300),
              language: CodeLanguage.dart,
              source: '',
              title: '',
              showLineNumbers: true,
            ),
          ])
          ..editField((id: 'code', field: EditorField.source))
          ..setCodeSource('code', 'one')
          ..editField((id: 'code', field: EditorField.source))
          ..setCodeSource('code', 'two')
          ..editField((id: 'code', field: EditorField.title))
          ..setCodeTitle('code', 'title')
          ..editField(null)
          ..undo();
    final afterTitle = session.document.elements.single as CodeElementData;
    expect(afterTitle.source, 'two');
    expect(afterTitle.title, '');
    session.undo();
    expect((session.document.elements.single as CodeElementData).source, '');
  });

  test('invalid group edits and orders fail atomically without consuming redo', () {
    final session = _session([_shape('a'), _shape('b')]);
    final original = session.document;
    expect(() => session.move(['a', 'b'], const Offset(double.infinity, 0)), throwsFormatException);
    expect(() => session.arrange(['a'], ['a', 'a']), throwsArgumentError);
    expect(() => session.insert([_shape('a')]), throwsArgumentError);
    expect(session.document, same(original));
    expect(() => session.move(['missing'], const Offset(1, 0)), throwsArgumentError);
    expect(() => session.editField((id: 'a', field: EditorField.source)), throwsArgumentError);
    expect(() => session.setAutoArrange(['missing'], value: true), throwsArgumentError);
    expect(session.editing, isNull);
  });

  for (final order in <List<String>?>[
    null,
    ['a', 'b'],
  ]) {
    test('unchanged arrangement $order preserves Auto, publication, and redo', () {
      final session = _session([_shape('a', auto: true), _shape('b')])
        ..move(['b'], const Offset(10, 0))
        ..finishOperation();
      final moved = session.document;
      session.undo();
      final original = session.document;
      var publications = 0;
      session.documentChanges.addListener(() => publications++);
      session
        ..arrange(['a', 'b'], order)
        ..finishOperation();
      expect(session.document, same(original));
      expect(session.document.elements.first.autoArrange, isTrue);
      expect(publications, 0);
      session.redo();
      expect(session.document, moved);
    });
  }

  test('history retains fifty operations and new choices clear redo', () {
    final session = _session([_shape('a')]);
    for (var index = 0; index < 55; index++) {
      session
        ..move(['a'], const Offset(1, 0))
        ..finishOperation();
    }
    for (var index = 0; index < 55; index++) {
      session.undo();
    }
    expect((session.document.elements.single as ShapeElementData).position, const Offset(5, 0));
    session
      ..chooseTool(CanvasTool.pen)
      ..redo();
    expect(session.tool, CanvasTool.pen);
  });

  test('pen movement preserves normalized local geometry', () {
    final session = _session([
      PenElementData(
        id: 'pen',
        position: const Offset(10, 20),
        size: const Size(61, 61),
        hitSlop: 3,
        color: const Color(0xff000000),
        width: 2.5,
        points: const [
          PenPointData(Offset(5.5, 5.5), pressure: 0.5),
        ],
      ),
    ])..move(['pen'], const Offset(8, -4));
    final pen = session.element('pen')! as PenElementData;

    expect(pen.position, const Offset(18, 16));
    expect(pen.size, const Size(61, 61));
    expect(pen.points.single.position.dx, 5.5);
  });

  test('arrow movement shifts every durable point equally', () {
    final session = _session([
      ArrowElementData(
        id: 'arrow',
        start: Offset.zero,
        controls: const [Offset(20, -8)],
        end: const Offset(40, 10),
        color: const Color(0xff000000),
        strokeStyle: ArrowStrokeStyle.solid,
        strokeWidth: 2,
      ),
    ]);
    final before = (session.element('arrow')! as ArrowElementData).geometry;

    session.move(['arrow'], const Offset(12, 7));
    final arrow = session.element('arrow')! as ArrowElementData;

    expect(arrow.geometry.start, before.start + const Offset(12, 7));
    expect(arrow.geometry.controls.single, before.controls.single + const Offset(12, 7));
    expect(arrow.geometry.end, before.end + const Offset(12, 7));
  });
}
