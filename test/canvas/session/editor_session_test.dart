// Checks editor ownership and typed history.
// Exercises session operations without widgets, storage, or browser APIs.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/document/media_source.dart';
import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Fixtures ----------

ShapeElementData _shape(String id, {bool auto = false}) => ShapeElementData(
  id: id,
  position: Offset.zero,
  size: const Size(100, 100),
  kind: ShapeKind.rectangle,
  strokeColor: const ExactColor(0xff000000),
  fillColor: null,
  strokeWidth: 2,
  autoArrange: auto,
);

TextElementData _text(String id) => TextElementData(
  id: id,
  position: Offset.zero,
  size: const Size(200, 120),
  markdown: 'Body',
  style: const TextNodeStyle(fontFamily: 'Inter'),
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
  color: const ExactColor(0xff000000),
  strokeStyle: ArrowStrokeStyle.solid,
  strokeWidth: 2,
  startAttachment: _startAttachment,
  endAttachment: _endAttachment,
);

EditorSession _session(List<CanvasElementData> elements) {
  final session = EditorSession(_document(elements));
  addTearDown(session.dispose);
  return session;
}

// ---------- Operations and history ----------

void main() {
  const f = FrameElementData(id: 'f', position: Offset.zero, size: Size(300, 250), color: ExactColor(0xff000000));
  test('a new block joins the frame that was pressed, wherever its center is', () {
    final session = _session([f])..addText(const Offset(250, 200), fontFamily: 'Inter');
    expect(session.members('f').single.id, session.editing!.id);
    session.addText(const Offset(-50, -50), fontFamily: 'Inter');
    expect(session.members('f'), hasLength(1));
  });

  test('a new code block fits the view, between its minimum and default size', () {
    for (final (view, scale, size) in const [
      (Size(800, 600), 0.5, Size(600, 400)),
      (Size(800, 600), 1.5, Size(512, 568 / 1.5)),
      (Size(400, 300), 2.0, codeBlockMinimumSize),
    ]) {
      final session = _session([])..addCode(Offset.zero, viewSize: view, scale: scale);
      expect((session.document.elements.single as CodeElementData).size, size);
    }
  });

  test('frontmost unlocked frame wins placement, drop and enabling Auto', () {
    final session = _session([f, f.copyWith(id: 'front'), f.copyWith(id: 'locked', locked: true)]);
    expect(session.frameAt(const Offset(50, 50)), 'front');
    session.placeMember(_shape('a'), result: Selection());
    expect(session.members('front').single.id, 'a');
    session.transfer({'a'}, 'f');
    expect(session.dropMembers({'a'}), isEmpty);
    session.setAutoFrame({'a'}, enabled: true);
    expect(session.members('front').single.id, 'a');
    session
      ..insert([_shape('b')])
      ..drop({'b'});
    expect(session.members('front').map((v) => v.id), ['a', 'b']);
    expect(session.members('locked'), isEmpty);
    expect(session.members('f'), isEmpty);
  });

  test('lockChange and toggleLock follow lockable items and locked frame ownership', () {
    final lockedFrame = f.copyWith(locked: true);
    final cases = <(String, Set<String>, ({bool lock, Set<String> ids}), Map<String, bool>)>[
      ('mixed unlocked and locked', {'a', 'b'}, (lock: true, ids: {'a'}), {'a': true, 'b': true}),
      ('all locked', {'b'}, (lock: false, ids: {'b'}), {'b': false}),
      ('unlocked member of locked frame', {'inFrame'}, (lock: true, ids: {}), {'inFrame': false}),
      (
        'locked member of locked frame',
        {'lockedInFrame'},
        (lock: false, ids: {'lockedInFrame'}),
        {'lockedInFrame': false},
      ),
      (
        'mixed members of locked frame',
        {'inFrame', 'lockedInFrame'},
        (lock: false, ids: {'lockedInFrame'}),
        {'inFrame': false, 'lockedInFrame': false},
      ),
      ('unknown id', {'missing'}, (lock: true, ids: {}), {}),
    ];
    for (final (name, ids, expectedChange, expectedOwnLocks) in cases) {
      final session = _session([
        lockedFrame,
        _shape('a'),
        _shape('b').copyWith(locked: true),
        _shape('inFrame').copyWith(frameId: 'f'),
        _shape('lockedInFrame').copyWith(frameId: 'f', locked: true),
      ]);
      final change = session.lockChange(ids);
      expect(change.lock, expectedChange.lock, reason: name);
      expect(change.ids, expectedChange.ids, reason: name);
      session.toggleLock(ids);
      for (final entry in expectedOwnLocks.entries) {
        expect(session.element(entry.key)!.locked, entry.value, reason: '$name: ${entry.key}');
      }
    }
  });

  test('mixed ungroup publishes once and undoes in one step', () {
    final session = _session([
      f,
      f.copyWith(id: 'other'),
      f.copyWith(id: 'locked', locked: true),
      _shape('a').copyWith(frameId: 'f', autoFrame: false),
      _shape('b').copyWith(frameId: 'other'),
      _shape('c').copyWith(frameId: 'locked'),
    ]);
    final before = session.document;
    var changes = 0;
    session.documentChanges.addListener(() => changes++);
    session.ungroup({'f', 'a', 'b', 'c'});
    expect(changes, 1);
    expect(session.element('f'), isNull);
    expect(session.element('a'), _shape('a'));
    expect(session.element('b'), _shape('b').copyWith(autoFrame: false));
    expect(session.element('c'), before.elements.last);
    session.undo();
    expect(session.document, before);
  });

  test('frames reject enabling Arrange Auto', () {
    expect(() => f.copyWith(autoArrange: true), throwsArgumentError);
    expect(f.copyWith(autoArrange: false), f);
  });

  test('overlapping frames respect attached owners and the free endpoint', () {
    final front = f.copyWith(id: 'front', position: const Offset(75, 0));
    final arrow = _attachedArrow.copyWith(clearEndAttachment: true);
    for (final locked in [false, true]) {
      final session = _session([f.copyWith(locked: locked), front, _shape('a').copyWith(frameId: 'f'), arrow]);
      expect(session.resolveFrames([arrow]), {'arrow': locked ? null : 'f'});
      final outside = arrow.copyWith(end: const Offset(350, 50));
      expect(session.resolveFrames([outside]), {'arrow': null});
    }
  });

  test('without unlocked frames nothing has an owner, which omits members of locked frames', () {
    final a = _shape('a');
    final b = _shape('b').copyWith(frameId: 'f');
    for (final session in [
      _session([a]),
      _session([f.copyWith(locked: true), a, b, _attachedArrow]),
    ]) {
      final values = session.document.elements.whereType<FrameMemberData>();
      expect(session.resolveFrames(values), {
        'a': null,
        if (session.element('arrow') != null) 'arrow': null,
      });
    }
    final session = _session([f, f.copyWith(id: 'front'), f.copyWith(id: 'locked', locked: true), a]);
    expect(session.resolveFrames([a]), {'a': 'front'});
  });

  test('frame motion deduplicates members, respects pins and never adopts by movement or resize', () {
    final session = _session([
      _shape('a'),
      _shape('b').copyWith(locked: true),
      _shape('c').copyWith(autoFrame: false),
      _attachedArrow,
    ])..createFrame(f.position & f.size);
    final id = session.selectedIds.single;
    expect(session.members(id).map((v) => v.id), ['a', 'b', 'arrow']);
    final before = session.document;
    session
      ..move([id, 'a'], const Offset(20, 30))
      ..finishOperation();
    expect((session.element('a')! as ShapeElementData).position, const Offset(20, 30));
    expect((session.element('b')! as ShapeElementData).position, Offset.zero);
    expect((session.element('arrow')! as ArrowElementData).controls.single, const Offset(170, 105));
    session.undo();
    expect(session.document, before);
    session
      ..toggleLock({id})
      ..move(['a', id, 'c'], const Offset(5, 5))
      ..resize(id, f.position & f.size, const Offset(70, 70))
      ..resize('a', Offset.zero & const Size(100, 100), const Offset(20, 20))
      ..transfer({'a'}, null);
    expect(session.element('a'), before.elements[1]);
    expect((session.element(id)! as FrameElementData).size, f.size);
    expect((session.element('c')! as ShapeElementData).position, const Offset(5, 5));
    session.setMarkdown('a', 'editable');
    expect((session.element('a')! as ShapeElementData).text, 'editable');
  });
  test('manual membership, immediate Auto, bridges and removal compose with endpoint detachment', () {
    final other = f.copyWith(id: 'other');
    final session =
        _session([
            f,
            other,
            _shape('a').copyWith(position: const Offset(10, 5)),
            _shape('b'),
            _attachedArrow,
          ])
          ..transfer({'a'}, 'f')
          ..transfer({'b'}, 'other')
          ..setAutoFrame({'arrow'}, enabled: true);
    expect((session.element('arrow')! as ArrowElementData).frameId, isNull);
    session.setAutoFrame({'a', 'arrow'}, enabled: true);
    expect(session.members('other').map((m) => m.id), ['a', 'b', 'arrow']);
    session
      ..transfer({'arrow'}, 'other')
      ..delete(['other', 'a'])
      ..finishOperation();
    final arrow = session.element('arrow')! as ArrowElementData;
    expect(arrow.frameId, isNull);
    expect(arrow.autoFrame, isTrue);
    expect(arrow.startAttachment, isNull);
    expect(arrow.start, const Offset(110, 55));
    expect(arrow.endAttachment, _endAttachment);
    session.undo();
    expect(session.members('other'), hasLength(3));
    session
      ..setAutoArrange(['f'], value: true)
      ..promoteAuto(['f']);
    expect(session.document.elements.first, f);
  });

  test('converting a block ends its typing and replaces it, and a closed session ignores it', () {
    final session = _session([_text('a')])..editField((id: 'a', field: EditorField.markdown));
    final lifetime = session.elementLifetime('a');
    session.convert({'a'}, fontFamily: 'Inter');
    final code = session.element('a');
    expect(code, isA<CodeElementData>());
    expect(session.elementLifetime('a'), isNot(same(lifetime)));
    expect(session.editing, isNull);
    expect(session.selectedIds, {'a'});
    session
      ..endLifetime()
      ..convert({'a'}, fontFamily: 'Inter');
    expect(session.element('a'), code);
  });

  test('a command is its own undo step between open edits, and an edit of a drag is not', () {
    final member = _shape('a').copyWith(frameId: 'f', autoFrame: false);
    for (final (name, steps, act) in <(String, int, void Function(EditorSession))>[
      ('delete', 1, (session) => session.delete(['a'])),
      ('arrange', 1, (session) => session.arrange({'a'}, ArrangeAction.front)),
      ('arrange Auto', 1, (session) => session.setAutoArrange(['a'], value: true)),
      ('lock', 1, (session) => session.toggleLock({'a'})),
      ('transfer', 1, (session) => session.transfer({'a'}, null)),
      ('frame Auto', 1, (session) => session.setAutoFrame({'a'}, enabled: true)),
      ('ungroup', 1, (session) => session.ungroup({'f'})),
      ('wrap', 1, (session) => session.wrapInFrame({'a'})),
      ('fit', 1, (session) => session.fitFrame('f')),
      ('convert', 1, (session) => session.convert({'text'}, fontFamily: 'Inter')),
      ('duplicate', 1, (session) => session.duplicate({'a'}, scale: 1)),
      ('background', 1, (session) => session.setBackground(CanvasBackgroundKind.dotGrid)),
      ('move', 0, (session) => session.move(['a'], const Offset(5, 5))),
      ('erase', 0, (session) => session.erase(['a'])),
    ]) {
      final session = _session([f, member, _text('text'), _shape('other')])..move(['other'], const Offset(10, 0));
      final before = session.document;
      act(session);
      final after = session.document;
      expect(after, isNot(before), reason: name);
      session
        ..move(['other'], const Offset(10, 0))
        ..undo();
      if (steps == 1) {
        expect(session.document, after, reason: '$name ends its step');
        session.undo();
        expect(session.document, before, reason: '$name starts its step');
        session.undo();
      }
      expect((session.element('other')! as ShapeElementData).position, Offset.zero, reason: name);
      expect(session.element('a'), member, reason: name);
    }
  });

  test('viewport checkpoints preserve redo and are not restored by history', () {
    final session = _session([_text('text')]);
    const first = (offset: Offset(12, -18), scale: 1.5);
    const second = (offset: Offset(8, 4), scale: 2.0);
    session
      ..setMarkdown('text', 'Changed')
      ..setViewport(first)
      ..undo();
    expect((session.element('text')! as TextElementData).markdown, 'Body');
    expect(session.document.viewport, first);
    session
      ..setViewport(second)
      ..redo();
    expect((session.element('text')! as TextElementData).markdown, 'Changed');
    expect(session.document.viewport, second);
  });

  test('Text outline membership rejects shapes and is undoable separately from typing', () {
    final session = _session([
      _text('text'),
      _shape('shape'),
    ]);
    final elements =
        (session
              ..editField((id: 'text', field: EditorField.markdown))
              ..setMarkdown('text', 'Changed'))
            .document
            .elements;
    session.setElementInOutline('text', included: true);
    expect(session.document.outline.map((node) => node.elementId), ['text']);
    expect(session.isElementInOutline('text'), isTrue);
    expect(session.document.elements, same(elements));
    expect(session.editing, (id: 'text', field: EditorField.markdown));

    session.undo();
    final undone = session.document;
    expect(session.isElementInOutline('text'), isFalse);
    expect(session.document.elements.whereType<TextElementData>().single.markdown, 'Changed');
    session
      ..setElementInOutline('text', included: false)
      ..setElementInOutline('shape', included: true)
      ..setElementInOutline('missing', included: true);
    expect(session.document, same(undone));
    session.undo();
    expect(session.document.elements.whereType<TextElementData>().single.markdown, 'Body');
    session
      ..redo()
      ..redo();
    expect(session.isElementInOutline('text'), isTrue);
    final outline = session.document.outline;
    session.setMarkdown('text', 'Changed again');
    expect(session.document.outline, same(outline));
  });

  test('outline moves preserve subtrees and reject cycles, no-ops, and depth overflow without clearing redo', () {
    final session = _session([
      for (final id in ['a', 'b', 'c', 'd']) _text(id),
    ]);
    for (final id in ['a', 'b', 'c', 'd']) {
      session.setElementInOutline(id, included: true);
    }
    const editing = (id: 'a', field: EditorField.markdown);
    session.editField(editing);
    final elements = session.document.elements;
    expect(session.moveOutlineNode('c', 'b', CanvasOutlineDropPosition.inside), isTrue);
    final subtree = session.document.outline[1];
    expect(session.moveOutlineNode('b', 'd', CanvasOutlineDropPosition.after), isTrue);
    expect(session.document.outline.map((node) => node.elementId), ['a', 'd', 'b']);
    expect(session.document.outline.last, same(subtree));
    expect(session.canMoveOutlineNode('d', 'c', CanvasOutlineDropPosition.before), isTrue);
    expect(session.moveOutlineNode('d', 'c', CanvasOutlineDropPosition.before), isTrue);
    expect(session.document.outline.last.children.map((node) => node.elementId), ['d', 'c']);
    expect(session.document.elements, same(elements));
    expect(session.editing, editing);
    final moved = session.document;
    session.undo();
    final restored = session.document;
    for (final (source, target, position) in [
      ('b', 'c', CanvasOutlineDropPosition.inside),
      ('b', 'c', CanvasOutlineDropPosition.before),
      ('b', 'b', CanvasOutlineDropPosition.after),
      ('d', 'b', CanvasOutlineDropPosition.before),
      ('c', 'b', CanvasOutlineDropPosition.inside),
      ('missing', 'a', CanvasOutlineDropPosition.after),
      ('a', 'missing', CanvasOutlineDropPosition.after),
    ]) {
      expect(session.canMoveOutlineNode(source, target, position), isFalse);
      expect(session.moveOutlineNode(source, target, position), isFalse);
    }
    session.setElementInOutline('b', included: true);
    expect(session.document, same(restored));
    session.redo();
    expect(session.document, same(moved));
    expect(session.moveOutlineNode('c', 'd', CanvasOutlineDropPosition.inside), isTrue);
    final nested = session.document;
    expect(nested.outline.last.children.single.children.single.elementId, 'c');
    expect(session.moveOutlineNode('a', 'b', CanvasOutlineDropPosition.after), isTrue);
    final reordered = session.document;
    session.undo();
    expect(session.canMoveOutlineNode('b', 'a', CanvasOutlineDropPosition.inside), isFalse);
    expect(session.moveOutlineNode('b', 'a', CanvasOutlineDropPosition.inside), isFalse);
    expect(session.document, same(nested));
    session.redo();
    expect(session.document, same(reordered));
    session
      ..endLifetime()
      ..setElementInOutline('a', included: false);
    expect(session.canMoveOutlineNode('a', 'b', CanvasOutlineDropPosition.before), isFalse);
    expect(session.moveOutlineNode('a', 'b', CanvasOutlineDropPosition.before), isFalse);
    expect(session.document, same(reordered));
  });

  test('rejects invalid programmatic outlines at session entry', () {
    final leaf = CanvasOutlineNode(elementId: 'd');
    final deep = CanvasOutlineNode(
      elementId: 'a',
      children: [
        CanvasOutlineNode(
          elementId: 'b',
          children: [
            CanvasOutlineNode(elementId: 'c', children: [leaf]),
          ],
        ),
      ],
    );
    final document = _document([
      for (final id in ['a', 'b', 'c', 'd']) _text(id),
      _shape('shape'),
    ]);
    for (final outline in [
      [deep],
      [leaf, leaf],
      [CanvasOutlineNode(elementId: 'shape')],
      [CanvasOutlineNode(elementId: 'missing')],
    ]) {
      expect(
        () => EditorSession(document.copyWith(outline: outline)),
        throwsArgumentError,
      );
    }
  });

  test('clearing and batch deletion splice surviving descendants in place, atomically with arrow detachment', () {
    final session = _session([
      for (final id in ['left', 'a', 'b', 'c', 'right']) _text(id),
      _attachedArrow,
    ]);
    for (final id in ['left', 'a', 'b', 'c', 'right']) {
      session.setElementInOutline(id, included: true);
    }
    session
      ..moveOutlineNode('c', 'b', CanvasOutlineDropPosition.inside)
      ..moveOutlineNode('b', 'a', CanvasOutlineDropPosition.inside);
    final original = session.document;
    session.setElementInOutline('b', included: false);
    expect(session.document.outline[1].children.single, same(original.outline[1].children.single.children.single));
    expect(session.element('b'), isNotNull);
    session.undo();
    expect(session.document, same(original));

    final publications = <CanvasDocument>[];
    session.documentChanges.addListener(() => publications.add(session.document));
    session
      ..delete(['b', 'a'])
      ..finishOperation();
    final removed = session.document;
    expect(publications, [removed]);
    expect(removed.outline.map((node) => node.elementId), ['left', 'c', 'right']);
    expect(removed.elements.map((element) => element.id), ['left', 'c', 'right', 'arrow']);
    final arrow = session.element('arrow')! as ArrowElementData;
    expect(arrow.startAttachment, isNull);
    expect(arrow.endAttachment, isNull);
    session.undo();
    expect(session.document, same(original));
    session.redo();
    expect(session.document, same(removed));
  });

  // ---------- Selecting and typing ----------

  for (final (action, prepare, act) in <(String, void Function(EditorSession), void Function(EditorSession))>[
    ('choosing a tool', (_) {}, (session) => session.chooseTool(CanvasTool.pen)),
    ('undoing a change', (session) => session.move(['a'], const Offset(10, 0)), (session) => session.undo()),
    (
      'redoing a change',
      (session) => session
        ..move(['a'], const Offset(10, 0))
        ..undo(),
      (session) => session.redo(),
    ),
    ('undo without a step', (_) {}, (session) => session.undo()),
    ('redo without a step', (_) {}, (session) => session.redo()),
  ]) {
    test('$action clears the selection and ends typing', () {
      for (final typing in [false, true]) {
        final session = _session([_shape('a'), _text('b')]);
        prepare(session);
        typing ? session.editField((id: 'b', field: EditorField.markdown)) : session.setSelection(['a', 'b']);
        act(session);
        expect(session.editing, isNull);
        expect(session.selectedIds, isEmpty);
      }
    });
  }

  test('selecting and typing replace each other, and only a single object shows controls', () {
    final session = _session([_shape('a'), _text('b')])..setSelection(['a', 'b']);
    expect(session.controlsId, isNull);
    session.editField((id: 'b', field: EditorField.markdown));
    expect(session.selectedIds, isEmpty);
    expect(session.controlsId, 'b');
    session.endTyping();
    expect(session.editing, isNull);
    expect(session.selectedIds, {'b'});
    expect(session.controlsId, 'b');
    session
      ..setSelection(['a', 'b'])
      ..endTyping();
    expect(session.selectedIds, {'a', 'b'});
  });

  test('removing an object removes only that object from the state', () {
    final session = _session([_shape('a'), _text('b'), _text('c')])
      ..setSelection(['a', 'b'])
      ..delete(['a']);
    expect(session.selectedIds, {'b'});
    const editing = (id: 'b', field: EditorField.markdown);
    session
      ..editField(editing)
      ..delete(['c']);
    expect(session.editing, editing);
    session.delete(['b']);
    expect(session.editing, isNull);
    expect(session.selectedIds, isEmpty);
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

  test('erasing frees only affected ends and keeps them where they were shown, in one undo', () {
    final session = _session([_attachedArrow, _shape('a').copyWith(position: const Offset(23, -5)), _shape('b')]);
    final original = session.document;
    final snapshots = <CanvasDocument>[];
    session.documentChanges.addListener(() => snapshots.add(session.document));
    session
      ..erase(['a'])
      ..erase(['b'])
      ..finishOperation();
    final detachedStart = _attachedArrow.copyWith(start: const Offset(123, 45), clearStartAttachment: true);
    expect(snapshots[0].elements, [detachedStart, _shape('b')]);
    expect(snapshots[1].elements, [
      detachedStart.copyWith(end: const Offset(0, 50), clearEndAttachment: true),
    ]);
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
    final session = _session([shape, other])..editField((id: 'shape', field: EditorField.markdown));
    expect(session.editing?.field, EditorField.markdown);
    expect(() => session.editField((id: 'other', field: EditorField.markdown)), returnsNormally);
    expect(() => session.editField((id: 'missing', field: EditorField.markdown)), throwsArgumentError);
    expect(() => session.editField((id: 'other', field: EditorField.source)), throwsArgumentError);
    session.editField((id: 'shape', field: EditorField.markdown));

    var publications = 0;
    session.documentChanges.addListener(() => publications++);
    const text = 'label — 世界 🌿';
    session.setMarkdown('shape', text);
    expect(session.document.elements.map((element) => element.id), ['other', 'shape']);
    expect((session.element('shape')! as ShapeElementData).text, text);
    session.setMarkdown('shape', text);
    expect(publications, 1);
    session
      ..endTyping()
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
      ..setMarkdown('shape', '')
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
        size: const Size(200, 120),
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
        color: const ExactColor(0xff000000),
        width: 3,
        points: const [PenPointData(Offset.zero, pressure: 0.5)],
      ),
      ArrowElementData(
        id: 'arrow',
        start: Offset.zero,
        controls: const [Offset(50, 40)],
        end: const Offset(100, 0),
        color: const ExactColor(0xff000000),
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
    session
      ..setMediaUrl('media', source)
      ..finishOperation();
    final changed = session.element('media')! as MediaElementData;
    expect(changed.url, source);
    expect(isLinkMediaSource(changed.url), isTrue);

    session.undo();
    expect(session.element('media'), original);
    session.redo();
    expect(session.element('media'), changed);
  });

  test('placement, its selection and the return to Select share one operation', () {
    final session = _session([])..chooseTool(CanvasTool.shape);
    final states = <(CanvasTool, String?)>[];
    session
      ..addListener(() => states.add((session.toolListenable.value, session.selectedIds.singleOrNull)))
      ..insert([_shape('new')], result: Selection(['new']));
    expect(states, [(CanvasTool.select, 'new')]);
    session.undo();
    expect(session.document.elements, isEmpty);
    expect(session.tool, CanvasTool.select);
    session.redo();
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
          ..endTyping()
          ..undo();
    final afterTitle = session.document.elements.single as CodeElementData;
    expect(afterTitle.source, 'two');
    expect(afterTitle.title, '');
    session.undo();
    expect((session.document.elements.single as CodeElementData).source, '');
  });

  test('invalid group edits fail atomically without consuming redo', () {
    final session = _session([_shape('a'), _shape('b')])
      ..move(['b'], const Offset(10, 0))
      ..finishOperation();
    final moved = session.document;
    session.undo();
    final original = session.document;
    expect(() => session.move(['a', 'b'], const Offset(double.infinity, 0)), throwsFormatException);
    expect(() => session.insert([_shape('a')]), throwsArgumentError);
    expect(() => session.move(['missing'], const Offset(1, 0)), throwsArgumentError);
    expect(() => session.editField((id: 'a', field: EditorField.source)), throwsArgumentError);
    expect(() => session.setAutoArrange(['missing'], value: true), throwsArgumentError);
    expect(session.editing, isNull);
    expect(session.document, same(original));
    session.redo();
    expect(session.document, moved);
  });

  for (final action in [ArrangeAction.front, ArrangeAction.forward]) {
    test('arranging to the ${action.name} without effect preserves Auto, publication, and redo', () {
      final session = _session([_shape('a', auto: true), _shape('b')])
        ..move(['b'], const Offset(10, 0))
        ..finishOperation();
      final moved = session.document;
      session.undo();
      final original = session.document;
      var publications = 0;
      session.documentChanges.addListener(() => publications++);
      session
        ..arrange({'a', 'b'}, action)
        ..finishOperation();
      expect(session.document, same(original));
      expect(session.document.elements.first.autoArrange, isTrue);
      expect(publications, 0);
      session.redo();
      expect(session.document, moved);
    });
  }

  test('history retains fifty operations, and choosing a tool keeps redo', () {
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
    expect((session.document.elements.single as ShapeElementData).position, const Offset(6, 0));
  });

  test('choosing the value an option already has keeps the typing in one step', () {
    const field = (id: 'text', field: EditorField.markdown);
    final member = _shape('a').copyWith(frameId: 'f');
    final session = _session([f, _text('text'), member])
      ..fitFrame('f')
      ..move(['a'], const Offset(10, 0))
      ..finishOperation()
      ..undo();
    final original = session.document;
    for (final (name, choose) in <(String, void Function())>[
      ('a style', () => session.editOption<TextElementData>('text', (text) => text.copyWith(style: text.style))),
      ('Outline item', () => session.setElementInOutline('text', included: false)),
      ('Fit to contents', () => session.fitFrame('f')),
    ]) {
      choose();
      session.redo();
      expect(session.document, isNot(original), reason: '$name keeps Redo');
      session
        ..undo()
        ..editField(field)
        ..setMarkdown('text', 'one');
      choose();
      expect(session.editing, field, reason: name);
      session
        ..setMarkdown('text', 'one two')
        ..undo();
      expect(session.document, original, reason: '$name keeps the typing together');
      // Leaves a step to redo for the next option.
      session
        ..move(['a'], const Offset(10, 0))
        ..undo();
    }
  });

  group('something that finishes loading', () {
    const imported = 'attachments/22222222-2222-4222-8222-222222222222.png';
    const reading = (page: 2, offset: 0.5, zoom: 1.0);
    final pdf = MediaElementData(
      id: 'media',
      position: Offset.zero,
      width: 300,
      url: 'attachments/11111111-1111-4111-8111-111111111111.pdf',
      pdf: (title: 'Notes', height: 200, position: initialPdfPosition),
    );
    void load(EditorSession session) =>
        session.applyLoaded<MediaElementData>('media', (media) => media.copyWith(url: imported), promote: true);
    String url(EditorSession session) => (session.element('media')! as MediaElementData).url;

    test('is one step beneath the open typing', () {
      const field = (id: 'text', field: EditorField.markdown);
      final session = _session([pdf, _text('text')])
        ..editField(field)
        ..setMarkdown('text', 'one')
        ..setPdfPosition('media', reading);
      load(session);
      expect(session.editing, field);
      expect(session.document.elements.map((value) => value.id), ['text', 'media'], reason: 'Auto raises it');
      session
        ..setMarkdown('text', 'one two')
        ..endTyping();
      final last = session.document;

      String text() => (session.element('text')! as TextElementData).markdown;
      session.undo();
      expect((text(), url(session)), ('Body', imported));
      expect(session.document.elements.map((value) => value.id), ['text', 'media']);
      session.undo();
      expect(session.document.elements, [pdf.withPdfPosition(reading), _text('text')]);
      session.redo();
      expect((text(), url(session)), ('Body', imported));
      session.redo();
      expect(session.document, last);
    });

    test('stays when a drag it landed in is canceled', () {
      final session = _session([pdf, _shape('a')])..move(['a'], const Offset(10, 0));
      load(session);
      session
        ..move(['a'], const Offset(10, 0))
        ..cancelOperation(Selection());
      expect((session.element('a')! as ShapeElementData).position, Offset.zero);
      expect(url(session), imported);
      session.undo();
      expect(session.element('media'), pdf);
    });

    test('joins the open operation that added its object', () {
      final session = _session([pdf]);
      final copy = session.insertDragCopies(['media'], const Offset(10, 0))['media']!;
      session.applyLoaded<MediaElementData>(copy, (media) => media.copyWith(url: imported));
      expect((session.element(copy)! as MediaElementData).url, imported);
      session.undo();
      expect(session.document.elements, [pdf]);
    });
  });

  test('pen movement preserves normalized local geometry', () {
    final session = _session([
      PenElementData(
        id: 'pen',
        position: const Offset(10, 20),
        color: const ExactColor(0xff000000),
        width: 2.5,
        points: const [
          PenPointData(Offset(5.5, 5.5), pressure: 0.5),
        ],
      ),
    ])..move(['pen'], const Offset(8, -4));
    final pen = session.element('pen')! as PenElementData;

    expect(pen.position, const Offset(18, 16));
    expect(pen.points.single.position.dx, 5.5);
  });
}
