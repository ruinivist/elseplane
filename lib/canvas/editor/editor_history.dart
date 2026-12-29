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

  // Reading and image measurement are not edits: they survive unrelated undo,
  // while deleted blocks keep their last saved state.
  EditorSnapshot _withLiveMedia(EditorSnapshot snapshot, EditorSnapshot live) {
    final media = {
      for (final element in live.document.elements.whereType<MediaElementData>())
        if (element.pdf != null || element.aspectRatio != null) (element.id, element.url): element,
    };
    if (media.isEmpty) return snapshot;
    List<CanvasElementData>? updated;
    final elements = snapshot.document.elements;
    for (final (index, value) in elements.indexed) {
      if (value is! MediaElementData) continue;
      final current = media[(value.id, value.url)];
      if (current == null || identical(current, value)) continue;
      var next = value;
      if (current.pdf case final pdf? when pdf.position != value.pdf!.position) {
        next = next.withPdfPosition(pdf.position);
      }
      if (current.aspectRatio case final ratio? when ratio != value.aspectRatio) {
        next = next.copyWith(aspectRatio: ratio);
      }
      if (!identical(next, value)) (updated ??= elements.toList())[index] = next;
    }
    return updated == null ? snapshot : (document: snapshot.document.copyWith(elements: updated), tool: snapshot.tool);
  }

  void finish(EditorSnapshot next) {
    if (next == current) return;
    current = _withLiveMedia(current, next);
    if (next == current) return;
    _undo.add(current);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
    current = next;
  }

  /// Drops what followed the last completed operation, except for live media.
  EditorSnapshot cancel(EditorSnapshot next) => current = _withLiveMedia(current, next);

  EditorSnapshot? undo(EditorSnapshot next) {
    finish(next);
    if (_undo.isEmpty) return null;
    _redo.add(current);
    return current = _withLiveMedia(_undo.removeLast(), next);
  }

  EditorSnapshot? redo(EditorSnapshot next) {
    finish(next);
    if (_redo.isEmpty) return null;
    _undo.add(current);
    return current = _withLiveMedia(_redo.removeLast(), next);
  }
}
