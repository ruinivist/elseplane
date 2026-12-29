// Erases every unlocked element the pointer passes over, as one undo step.

import 'dart:ui';

import 'package:elseplane/canvas/editor/canvas_input_viewport.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';

class EraserGesture extends CanvasGesture {
  EraserGesture(super.pointer, {required this.session, required this.viewport, required this.removeElements});

  final EditorSession session;
  final CanvasInputViewport viewport;
  final void Function(Iterable<String>) removeElements;
  Offset? _last;

  @override
  void move(PointerSample sample) {
    final position = sample.event.position;
    // A release repeats the last move, which already erased here.
    if (position == _last) return;
    _last = position;
    removeElements(viewport.hitTest(position).where((id) => !session.isLocked(id)));
  }

  @override
  void end(PointerSample sample) {
    move(sample);
    session.finishOperation();
  }

  /// Keeps what was already erased.
  @override
  void cancel() => session.finishOperation();
}
