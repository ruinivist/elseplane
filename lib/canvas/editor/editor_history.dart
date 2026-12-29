// Owns completed documents and undo operation grouping.
// Used by EditorSession independently of persistence and Flutter resources.

import 'package:elseplane/canvas/document/canvas_document.dart';

// ---------- History ----------

/// Retains the latest fifty completed operations as immutable values.
/// Used by the session without serialization or save timing.
class EditorHistory {
  EditorHistory(this.current);

  static const limit = 50;
  CanvasDocument current;
  final _undo = <CanvasDocument>[];
  final _redo = <CanvasDocument>[];

  // Reading and image measurement are not edits: they survive unrelated undo,
  // while deleted blocks keep their last saved state.
  CanvasDocument _withLiveMedia(CanvasDocument document, CanvasDocument live) {
    final media = {
      for (final element in live.elements.whereType<MediaElementData>())
        if (element.pdf != null || element.aspectRatio != null) (element.id, element.url): element,
    };
    if (media.isEmpty) return document;
    List<CanvasElementData>? updated;
    final elements = document.elements;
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
    return updated == null ? document : document.copyWith(elements: updated);
  }

  void finish(CanvasDocument next) {
    if (next == current) return;
    current = _withLiveMedia(current, next);
    if (next == current) return;
    _undo.add(current);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
    current = next;
  }

  /// Records [change] as a completed operation beneath the unfinished one that led to [live].
  void insert(CanvasDocument live, CanvasDocument Function(CanvasDocument) change) {
    current = _withLiveMedia(current, live);
    finish(change(current));
  }

  /// Drops what followed the last completed operation, except for live media.
  CanvasDocument cancel(CanvasDocument next) => current = _withLiveMedia(current, next);

  CanvasDocument? undo(CanvasDocument next) {
    finish(next);
    if (_undo.isEmpty) return null;
    _redo.add(current);
    return current = _withLiveMedia(_undo.removeLast(), next);
  }

  CanvasDocument? redo(CanvasDocument next) {
    finish(next);
    if (_redo.isEmpty) return null;
    _undo.add(current);
    return current = _withLiveMedia(_redo.removeLast(), next);
  }
}
