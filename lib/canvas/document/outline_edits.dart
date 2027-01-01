// Works out the outline after an edit, without changing the document.
// Used by EditorSession, which commits the result.

import 'package:elseplane/canvas/document/canvas_document.dart';

enum CanvasOutlineDropPosition { before, inside, after }

CanvasOutlineNode? findOutlineNode(List<CanvasOutlineNode> outline, String id) {
  for (final node in outline) {
    if (node.elementId == id) return node;
    if (findOutlineNode(node.children, id) case final found?) return found;
  }
  return null;
}

List<CanvasOutlineNode> addToOutline(List<CanvasOutlineNode> outline, String id) => [
  ...outline,
  CanvasOutlineNode(elementId: id),
];

/// Puts the children of each removed node in its place. Returns [outline] itself if it lists none of [ids].
List<CanvasOutlineNode> removeFromOutline(List<CanvasOutlineNode> outline, Set<String> ids) =>
    _rewrite(outline, (node) => ids.contains(node.elementId) ? node.children : [node]);

/// Moves a node with its children. Returns null if that is not possible, goes too deep or changes nothing.
List<CanvasOutlineNode>? moveInOutline(
  List<CanvasOutlineNode> outline,
  String sourceId,
  String targetId,
  CanvasOutlineDropPosition position,
) {
  if (sourceId == targetId) return null;
  final source = findOutlineNode(outline, sourceId);
  if (source == null ||
      findOutlineNode(source.children, targetId) != null ||
      findOutlineNode(outline, targetId) == null) {
    return null;
  }
  final withoutSource = _rewrite(outline, (node) => node.elementId == sourceId ? [] : [node]);
  final next = _rewrite(withoutSource, (node) {
    if (node.elementId != targetId) return [node];
    return switch (position) {
      CanvasOutlineDropPosition.before => [source, node],
      CanvasOutlineDropPosition.inside => [
        CanvasOutlineNode(elementId: node.elementId, children: [...node.children, source]),
      ],
      CanvasOutlineDropPosition.after => [node, source],
    };
  });
  return valuesEqual(outline, next) || !_fits(next, 1) ? null : next;
}

bool _fits(List<CanvasOutlineNode> nodes, int depth) =>
    nodes.isEmpty || depth <= canvasOutlineMaxDepth && nodes.every((node) => _fits(node.children, depth + 1));

/// Replaces every node, children first. Unchanged nodes and lists stay identical.
List<CanvasOutlineNode> _rewrite(
  List<CanvasOutlineNode> nodes,
  Iterable<CanvasOutlineNode> Function(CanvasOutlineNode) replace,
) {
  if (nodes.isEmpty) return nodes;
  final next = <CanvasOutlineNode>[];
  for (final node in nodes) {
    final children = _rewrite(node.children, replace);
    next.addAll(
      replace(
        identical(children, node.children) ? node : CanvasOutlineNode(elementId: node.elementId, children: children),
      ),
    );
  }
  return valuesEqual(nodes, next) ? nodes : next;
}
