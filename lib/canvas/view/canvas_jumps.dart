// Moves the view to an element for Find and the outline.
// Used by CanvasView, one per open canvas.

import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/widgets.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';

/// Only the latest jump may move the view. A press or the removal of its target also ends it.
class CanvasJumps {
  CanvasJumps({
    required this.session,
    required this.grid,
    required this.currentRoute,
    required this.reducedMotion,
  });

  final EditorSession session;
  final LazyCanvasController grid;
  final bool Function() currentRoute;
  final bool Function() reducedMotion;

  int _latest = 0;

  /// What the latest jump is moving to, and its lifetime.
  (String, Object)? _target;

  /// Takes the place of any earlier jump. Pass the result to [canJump] and [jump].
  int begin() {
    _target = null;
    return ++_latest;
  }

  void interrupt() {
    final moving = _target != null;
    begin();
    if (moving) grid.stopAnimation();
  }

  /// Call after each edit, before the grid follows it.
  void interruptIfRemoved() {
    if (_target case (final id, final lifetime) when !identical(session.elementLifetime(id), lifetime)) interrupt();
  }

  bool canJump(int jump, String id, Object lifetime) =>
      jump == _latest &&
      session.isLive &&
      currentRoute() &&
      identical(session.elementLifetime(id), lifetime) &&
      grid.hasChild(id);

  /// Centers the element without changing the zoom.
  Future<void> jump(int jump, String id, Object lifetime) async {
    if (!canJump(jump, id, lifetime)) return;
    _target = (id, lifetime);
    final zoom = grid.scale;
    final middle = grid.canvasSize.center(Offset.zero) / zoom;
    final destination = session.layout.jumpCenter(session.element(id)!) - middle;
    try {
      if (reducedMotion()) {
        grid.scrollBy((destination - grid.offset) * zoom);
      } else {
        await grid.animateToOffsetAndScale(offset: destination, scale: zoom);
      }
    } finally {
      if (jump == _latest) _target = null;
    }
  }
}
