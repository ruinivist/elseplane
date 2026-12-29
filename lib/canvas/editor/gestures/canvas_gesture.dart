// Defines what can own the pointer between a press and its end.
// CanvasInput holds at most one gesture and drops it when it ends.

import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:flutter/gestures.dart';

/// One raw pointer event with its position on screen and on the canvas.
class PointerSample {
  const PointerSample(this.event, this.canvas);

  final PointerEvent event;
  final Offset canvas;
  Offset get screen => event.localPosition;
}

/// Whatever owns the pointer now.
///
/// Both kinds start from a pointer press. Their names say who follows the
/// pointer after it: the canvas, or a widget. They are separate classes on
/// purpose, because they end differently.
sealed class ActiveGesture {
  const ActiveGesture(this.pointer);

  final int pointer;

  /// Undoes or closes what the gesture did so far, without committing a result.
  void cancel();
}

/// A gesture the canvas follows itself, from raw events.
/// A gesture with a preview also notifies its listeners after each sample.
abstract class CanvasGesture extends ActiveGesture {
  const CanvasGesture(super.pointer, {this.button = kPrimaryButton});

  /// The mouse button that holds the gesture. Releasing it ends the gesture.
  final int button;

  void move(PointerSample sample);

  /// Takes the last sample and commits the result.
  void end(PointerSample sample);
}

/// A press on an element or its handle, which that widget's recognizer follows.
///
/// The recognizer has to tell a tap, a drag and a text selection apart. It
/// reports the end slightly after the raw release, sometimes before it and
/// sometimes never. CanvasInput therefore keeps this gesture on release, until
/// the widget finishes it or the next press replaces it.
final class WidgetGesture extends ActiveGesture {
  WidgetGesture(
    super.pointer,
    this.pressedId, {
    required this.session,
    required this.selection,
    required this.duplicate,
    required this.modified,
    required this.spaceHeld,
    required this.control,
    required this.slop,
  });

  final EditorSession session;
  final String pressedId;
  String? copyId;
  String get id => copyId ?? pressedId;
  Set<String> selection;
  final bool duplicate;
  final bool modified;
  final bool spaceHeld;
  final bool control;
  final double slop;
  final pendingDrop = <String, Object?>{};
  Offset pendingMove = Offset.zero;
  bool transforming = false;

  /// Lets go of the pressed element, which stays active while its copy is dragged away.
  void release() {
    if (copyId != null && session.activeId == pressedId) session.setActive(null);
  }

  @override
  void cancel() {
    release();
    if (transforming) session.finishOperation();
  }
}
