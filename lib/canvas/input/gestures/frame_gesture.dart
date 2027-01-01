// Draws a new frame.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/foundation.dart';

class FrameGesture extends CanvasGesture with ChangeNotifier {
  FrameGesture(PointerSample down, {required this.session}) : _start = down.canvas, super(down.event.pointer);

  final EditorSession session;
  final Offset _start;
  Rect? _preview;

  /// The drawn frame on the canvas, or null before the first move.
  Rect? get preview => _preview;

  @override
  void move(PointerSample sample) {
    _preview = Rect.fromPoints(_start, sample.canvas);
    notifyListeners();
  }

  @override
  void end(PointerSample sample) {
    final rect = Rect.fromPoints(_start, sample.canvas);
    if (rect.width >= frameMinimumSize.width && rect.height >= frameMinimumSize.height) session.createFrame(rect);
  }
}
