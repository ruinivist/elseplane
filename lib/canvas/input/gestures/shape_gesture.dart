// Draws a new shape.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

class ShapeGesture extends CanvasGesture with ChangeNotifier {
  ShapeGesture(PointerSample down, {required this.session})
    : defaults = session.defaults,
      _start = down.canvas,
      _end = down.canvas,
      super(down.event.pointer);

  final EditorSession session;
  final DrawingDefaults defaults;
  final Offset _start;
  Offset _end;

  ShapePreview get preview => (
    kind: defaults.shapeKind,
    rect: Rect.fromPoints(_start, _end),
    strokeColor: defaults.shapeColor,
    fillColor: defaults.shapeFill,
    strokeWidth: defaults.shapeWidth,
  );

  @override
  void move(PointerSample sample) {
    _end = sample.canvas;
    notifyListeners();
  }

  @override
  void end(PointerSample sample) {
    _end = sample.canvas;
    final (:kind, :rect, :strokeColor, :fillColor, :strokeWidth) = preview;
    if (rect.width < shapeMinimumSize.width || rect.height < shapeMinimumSize.height) return;
    final shape = ShapeElementData(
      id: const Uuid().v4(),
      kind: kind,
      position: rect.topLeft,
      size: rect.size,
      strokeColor: strokeColor,
      fillColor: fillColor,
      strokeWidth: strokeWidth,
    );
    session.placeMember(shape, result: Selection([shape.id]));
  }
}

typedef ShapePreview = ({
  ShapeKind kind,
  Rect rect,
  CanvasColor strokeColor,
  CanvasColor? fillColor,
  double strokeWidth,
});
