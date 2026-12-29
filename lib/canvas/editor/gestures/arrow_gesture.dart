// Draws a new arrow, with snapping ends and bends pinned by the secondary button.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/geometry/arrow_anchor_geometry.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:uuid/uuid.dart';

class ArrowGesture extends CanvasGesture with ChangeNotifier {
  ArrowGesture(
    this._down, {
    required this.defaults,
    required this.screenToCanvas,
    required this.onArrow,
    this.snapArrow,
    this.resolveAnchor,
  }) : _startSnap = snapArrow?.call(_down.canvas),
       super(_down.event.pointer);

  final DrawingDefaults defaults;
  final Offset Function(Offset) screenToCanvas;
  final ValueChanged<ArrowElementData> onArrow;
  final ArrowSnap? Function(Offset)? snapArrow;
  final Offset? Function(ArrowAttachment)? resolveAnchor;
  final PointerSample _down;
  final ArrowSnap? _startSnap;
  final _bends = <Offset>[];
  bool _secondaryHeld = false;

  /// Kept on screen, so the arrowhead stays below the pointer when the canvas pans or zooms.
  Offset? _screenEnd;

  // A snapped start follows its target, which can move while the arrow is drawn.
  Offset get _start => switch (_startSnap) {
    final snap? => resolveAnchor?.call(snap.attachment) ?? snap.position,
    null => _down.canvas,
  };

  ArrowPreview get preview {
    final start = _start;
    final requested = switch (_screenEnd) {
      final screen? => screenToCanvas(screen),
      null => null,
    };
    // Before the first move the arrow is a point at its start.
    final snap = requested == null ? _startSnap : snapArrow?.call(requested);
    final end = requested == null ? start : snap?.position ?? requested;
    return (
      geometry: ArrowGeometry(start: start, controls: _controls(start, end), end: end),
      color: defaults.arrowColor,
      strokeStyle: defaults.arrowStyle,
      strokeWidth: defaults.arrowWidth,
      showControls: _bends.isNotEmpty,
      snapPoints: [if (snap != null) end],
    );
  }

  @override
  void move(PointerSample sample) {
    _screenEnd = sample.screen;
    if (sample.event.kind == PointerDeviceKind.mouse) {
      final secondaryHeld = sample.event.buttons & kSecondaryButton != 0;
      if (secondaryHeld && !_secondaryHeld) _bends.add(sample.canvas);
      _secondaryHeld = secondaryHeld;
    }
    notifyListeners();
  }

  @override
  void end(PointerSample sample) {
    // Both points use the current viewport, so panning alone cannot give a click its length.
    if ((sample.canvas - screenToCanvas(_down.screen)).distance < arrowMinimumLength) return;
    final start = _start;
    final snap = snapArrow?.call(sample.canvas);
    final end = snap?.position ?? sample.canvas;
    if ((end - start).distance < arrowMinimumLength) return;
    onArrow(
      ArrowElementData(
        id: const Uuid().v4(),
        start: start,
        controls: _controls(start, end),
        end: end,
        startAttachment: _startSnap?.attachment,
        endAttachment: snap?.attachment,
        color: defaults.arrowColor,
        strokeStyle: defaults.arrowStyle,
        strokeWidth: defaults.arrowWidth,
      ),
    );
  }

  @override
  void cancel() {}

  List<Offset> _controls(Offset start, Offset end) =>
      _bends.isEmpty ? [arrowControlPoint(start: start, end: end)] : List.of(_bends);
}

// ---------- Control geometry ----------

/// Places the control point that gives a new arrow its default bend.
Offset arrowControlPoint({
  required Offset start,
  required Offset end,
}) {
  final vector = end - start;
  final length = vector.distance;
  if (length == 0) return start;

  final bendLength = (length * 0.09).clamp(6.0, 32.0);
  final normal = Offset(vector.dy / length, -vector.dx / length);

  return start + vector * 0.5 + normal * bendLength;
}

typedef ArrowPreview = ({
  ArrowGeometry geometry,
  Color color,
  ArrowStrokeStyle strokeStyle,
  double strokeWidth,
  bool showControls,
  List<Offset> snapPoints,
});
