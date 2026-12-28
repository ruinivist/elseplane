// Owns typed editor snapshots and undo operation grouping.
// Used by EditorSession independently of persistence and Flutter resources.

import 'package:elseplane/canvas/document/canvas_document.dart';

// ---------- Snapshots ----------

enum CanvasTool { select, text, code, media, shape, frame, pen, arrow, eraser }

typedef EditorSnapshot = ({CanvasDocument document, CanvasTool tool});

// ---------- History ----------

/// Retains the latest fifty completed operations as immutable values.
/// Used by the session without serialization or save timing.
class EditorHistory {
  EditorHistory(this.current);

  static const limit = 50;
  EditorSnapshot current;
  final _undo = <EditorSnapshot>[];
  final _redo = <EditorSnapshot>[];

  // Reading survives unrelated edits while deleted blocks keep their last saved passage.
  EditorSnapshot _withLivePositions(EditorSnapshot snapshot, EditorSnapshot live) {
    final positions = {
      for (final element in live.document.elements.whereType<MediaElementData>())
        if (element.pdf case final pdf?) (element.id, element.url): pdf.position,
    };
    if (positions.isEmpty) return snapshot;
    List<CanvasElementData>? updated;
    final elements = snapshot.document.elements;
    for (final (index, value) in elements.indexed) {
      if (value is! MediaElementData || value.pdf == null) continue;
      final position = positions[(value.id, value.url)];
      if (position == null || position == value.pdf!.position) continue;
      (updated ??= elements.toList())[index] = value.withPdfPosition(position);
    }
    return updated == null ? snapshot : (document: snapshot.document.copyWith(elements: updated), tool: snapshot.tool);
  }

  void finish(EditorSnapshot next) {
    if (next == current) return;
    current = _withLivePositions(current, next);
    if (next == current) return;
    _undo.add(current);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
    current = next;
  }

  EditorSnapshot? undo(EditorSnapshot next) {
    finish(next);
    if (_undo.isEmpty) return null;
    _redo.add(current);
    return current = _withLivePositions(_undo.removeLast(), next);
  }

  EditorSnapshot? redo(EditorSnapshot next) {
    finish(next);
    if (_redo.isEmpty) return null;
    _undo.add(current);
    return current = _withLivePositions(_redo.removeLast(), next);
  }
}
