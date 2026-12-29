// Selects the elements inside a rectangle dragged over empty canvas. A click there clears the selection.

import 'dart:ui';

import 'package:elseplane/canvas/editor/canvas_input_viewport.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:flutter/foundation.dart';

class MarqueeGesture extends CanvasGesture with ChangeNotifier {
  MarqueeGesture(
    PointerSample down, {
    required this.session,
    required this.viewport,
    required this.slop,
    required this.toggle,
  }) : _start = down.screen,
       super(down.event.pointer);

  final EditorSession session;
  final CanvasInputViewport viewport;
  final double slop;

  /// Adds to the previous selection or removes from it, instead of replacing it.
  final bool toggle;
  final Offset _start;
  late final Set<String> _previous;
  Rect? _rect;

  /// The dragged rectangle on screen, or null while the press may still be a click.
  Rect? get rect => _rect;

  @override
  void move(PointerSample sample) {
    if (_rect == null) {
      if ((sample.screen - _start).distance <= slop) return;
      session.endTyping();
      _previous = session.selectedIds;
    }
    final rect = _rect = Rect.fromPoints(_start, sample.screen);
    final inside = viewport.overlapping(rect).toSet();
    final before = _remaining();
    session.setSelection(
      toggle ? {...before.difference(inside), ...inside.difference(before)} : inside,
    );
    notifyListeners();
  }

  @override
  void end(PointerSample sample) {
    move(sample);
    if (_rect == null) toggle ? session.endTyping() : session.setSelection(const []);
  }

  @override
  void cancel() {
    if (_rect != null) session.setSelection(_remaining());
  }

  /// Elements can be deleted from the keyboard during the drag.
  Set<String> _remaining() => {..._previous.where((id) => session.element(id) != null)};
}
