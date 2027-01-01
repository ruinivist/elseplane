// Follows a dragged end of a saved arrow, which snaps to objects and changes the document only on release.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input_viewport.dart';
import 'package:elseplane/canvas/session/editor_session.dart';

/// Keeps the end at the same place on screen while the canvas pans or zooms below it.
class ArrowEndDrag {
  /// Starts from a press at [pointer] on screen, which rarely hits the exact end.
  ArrowEndDrag(this.id, {required this.start, required Offset pointer, required this.session, required this.viewport})
    : _pointer = pointer {
    final line = session.layout.arrow(id);
    _grabOffset = (start ? line.start : line.end) - viewport.screenToCanvas(pointer);
    update();
  }

  final String id;

  /// Whether this is the start of the arrow instead of its tip.
  final bool start;
  final EditorSession session;
  final CanvasInputViewport viewport;
  Offset _pointer;
  late final Offset _grabOffset;

  /// The arrow as a release here would save it.
  late ArrowElementData arrow;
  Offset? snapPoint;

  void moveTo(Offset pointer) {
    _pointer = pointer;
    update();
  }

  /// Follows the current document and viewport.
  void update() {
    final layout = session.layout;
    final saved = session.element(id)! as ArrowElementData;
    final line = layout.arrow(id);
    final pointer = viewport.screenToCanvas(_pointer);
    final snap = layout.snapArrow(pointer, scale: viewport.scale);
    final position =
        snap?.position ??
        minimumLengthArrowPoint(
          pointer + _grabOffset,
          start ? line.end : line.start,
          start ? line.start : line.end,
        );
    arrow = start
        ? saved.copyWith(start: position, startAttachment: snap?.attachment, clearStartAttachment: snap == null)
        : saved.copyWith(end: position, endAttachment: snap?.attachment, clearEndAttachment: snap == null);
    snapPoint = snap?.position;
  }

  void commit() {
    final line = session.layout.resolveArrow(arrow);
    session
      ..setArrowEndpoint(
        id,
        start: start,
        position: start ? line.start : line.end,
        opposite: start ? line.end : line.start,
        attachment: start ? arrow.startAttachment : arrow.endAttachment,
      )
      ..drop({id});
  }
}
