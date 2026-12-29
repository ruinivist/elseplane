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
  Set<String>? _ids;

  /// The elements a release here would select, or null while the press may still be a click.
  Set<String>? get ids => _ids;

  @override
  void move(PointerSample sample) {
    if (_rect == null) {
      if ((sample.screen - _start).distance <= slop) return;
      session.endTyping();
      _previous = session.selectedIds;
      // Nothing is selected until the release, which also hides all controls.
      session.setSelection(const []);
    }
    final rect = _rect = Rect.fromPoints(_start, sample.screen);
    final inside = viewport.overlapping(rect).toSet();
    // A delayed cut can still delete elements during the drag.
    final before = {..._previous.where((id) => session.element(id) != null)};
    _ids = toggle ? {...before.difference(inside), ...inside.difference(before)} : inside;
    notifyListeners();
  }

  @override
  void end(PointerSample sample) {
    move(sample);
    if (_ids == null && toggle) return session.endTyping();
    session.setSelection(_ids ?? const {});
  }
}
