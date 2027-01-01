// Defines what can own the pointer between a press and its end.
// CanvasInput holds at most one gesture and drops it when it ends.

import 'dart:ui';

import 'package:elseplane/canvas/input/gestures/arrow_end_drag.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/foundation.dart';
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
/// Every kind starts from a pointer press. Their names say who follows the
/// pointer after it: the canvas, a widget, or the options panel. They are
/// separate classes on purpose, because they end differently.
sealed class ActiveGesture {
  const ActiveGesture(this.pointer);

  final int pointer;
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
///
/// It notifies its listeners only when [arrowEnd] moves.
final class WidgetGesture extends ActiveGesture with ChangeNotifier {
  WidgetGesture(
    super.pointer,
    this.pressedId, {
    required this.position,
    required this.duplicate,
    required this.control,
    required this.slop,
  });

  final String pressedId;

  /// The global position the drag has followed the pointer to. It starts at the press, so nothing jumps.
  Offset position;

  /// The copies an Alt-drag moves, by the ID of their original.
  Map<String, String> copies = const {};
  String get id => copies[pressedId] ?? pressedId;
  final bool duplicate;
  final bool control;
  final double slop;
  final pendingDrop = <String, Object?>{};
  Offset pendingMove = Offset.zero;
  bool transforming = false;

  /// The body of a resized object before the first change, and how far its corner has moved since, in canvas units.
  /// Nothing else is kept, because an image can get its real proportions during the drag.
  Rect? resizeStart;
  Offset resizeDelta = Offset.zero;

  /// The end of an arrow this press drags, from its first movement on.
  ArrowEndDrag? arrowEnd;

  void arrowEndMoved() => notifyListeners();
}

/// A press on the options panel, whose sliders and color fields report edits until the release.
final class OptionsGesture extends ActiveGesture {
  OptionsGesture(super.pointer, this.defaults);

  /// The drawing defaults before the press, for Escape.
  final DrawingDefaults defaults;
  bool changed = false;
}
