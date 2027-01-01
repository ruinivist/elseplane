// Verifies how outline edits rearrange nodes and what they leave untouched.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/document/outline_edits.dart';
import 'package:flutter_test/flutter_test.dart';

CanvasOutlineNode _node(String id, [List<CanvasOutlineNode> children = const []]) =>
    CanvasOutlineNode(elementId: id, children: children);

void main() {
  test('moves place a node before, inside or after another and keep its subtree identical', () {
    final subtree = _node('b', [_node('c')]);
    final outline = [_node('a'), subtree, _node('d')];

    final after = moveInOutline(outline, 'b', 'd', CanvasOutlineDropPosition.after)!;
    expect(after, [_node('a'), _node('d'), subtree]);
    expect(after.first, same(outline.first));
    expect(after.last, same(subtree));

    expect(moveInOutline(after, 'd', 'c', CanvasOutlineDropPosition.before), [
      _node('a'),
      _node('b', [_node('d'), _node('c')]),
    ]);
    final inside = moveInOutline(outline, 'b', 'a', CanvasOutlineDropPosition.inside)!;
    expect(inside, [
      _node('a', [subtree]),
      _node('d'),
    ]);
    expect(inside.first.children.single, same(subtree));
  });

  for (final (reason, source, target, position) in [
    ('into its own child', 'b', 'c', CanvasOutlineDropPosition.inside),
    ('next to its own child', 'b', 'c', CanvasOutlineDropPosition.before),
    ('next to itself', 'b', 'b', CanvasOutlineDropPosition.after),
    ('to where it is among its siblings', 'd', 'b', CanvasOutlineDropPosition.after),
    ('to where it is inside its parent', 'c', 'b', CanvasOutlineDropPosition.inside),
    ('below the deepest level', 'b', 'f', CanvasOutlineDropPosition.inside),
    ('from outside the outline', 'missing', 'a', CanvasOutlineDropPosition.after),
    ('to a target outside the outline', 'a', 'missing', CanvasOutlineDropPosition.after),
  ]) {
    test('rejects moving a node $reason', () {
      final outline = [
        _node('a'),
        _node('b', [_node('c')]),
        _node('d'),
        _node('e', [_node('f')]),
      ];
      expect(moveInOutline(outline, source, target, position), isNull);
    });
  }

  test('removing nodes puts their remaining descendants in their place', () {
    final leaf = _node('c');
    final outline = [
      _node('left'),
      _node('a', [
        _node('b', [leaf]),
      ]),
      _node('right'),
    ];

    final withoutChild = removeFromOutline(outline, {'b'});
    expect(withoutChild, [
      _node('left'),
      _node('a', [leaf]),
      _node('right'),
    ]);
    expect(withoutChild[1].children.single, same(leaf));
    expect(removeFromOutline(outline, {'b', 'a'}), [_node('left'), leaf, _node('right')]);
    expect(removeFromOutline(outline, {'missing'}), same(outline));
  });
}
