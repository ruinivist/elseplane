// Draws a new arrow, with snapping ends and bends pinned by the secondary button.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_anchor_geometry.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input_viewport.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:uuid/uuid.dart';

class ArrowGesture extends CanvasGesture with ChangeNotifier {
  ArrowGesture(
    this._down, {
    required this.session,
    required this.viewport,
  }) : defaults = session.defaults,
       _startSnap = session.layout.snapArrow(_down.canvas, scale: viewport.scale),
       super(_down.event.pointer);

  final EditorSession session;
  final CanvasInputViewport viewport;
  final DrawingDefaults defaults;
  final PointerSample _down;
  final ArrowSnap? _startSnap;
  final _bends = <Offset>[];
  bool _secondaryHeld = false;

  /// Kept on screen, so the arrowhead stays below the pointer when the canvas pans or zooms.
  Offset? _screenEnd;

  // A snapped start follows its target, which can move while the arrow is drawn.
  Offset get _start => switch (_startSnap) {
    final snap? => session.layout.anchor(snap.attachment) ?? snap.position,
    null => _down.canvas,
  };

  ArrowSnap? _snap(Offset position) => session.layout.snapArrow(position, scale: viewport.scale);

  ArrowPreview get preview {
    final start = _start;
    final requested = switch (_screenEnd) {
      final screen? => viewport.screenToCanvas(screen),
      null => null,
    };
    // Before the first move the arrow is a point at its start.
    final snap = requested == null ? _startSnap : _snap(requested);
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
    if ((sample.canvas - viewport.screenToCanvas(_down.screen)).distance < arrowMinimumLength) return;
    // A cut that was still being copied may have removed the object that the arrow starts from.
    if (_startSnap case final snap? when session.layout.anchor(snap.attachment) == null) return;
    final start = _start;
    final snap = _snap(sample.canvas);
    final end = snap?.position ?? sample.canvas;
    if ((end - start).distance < arrowMinimumLength) return;
    final arrow = ArrowElementData(
      id: const Uuid().v4(),
      start: start,
      controls: _controls(start, end),
      end: end,
      startAttachment: _startSnap?.attachment,
      endAttachment: snap?.attachment,
      color: defaults.arrowColor,
      strokeStyle: defaults.arrowStyle,
      strokeWidth: defaults.arrowWidth,
    );
    session.placeMember(arrow, result: Selection([arrow.id]));
  }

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
  CanvasColor color,
  ArrowStrokeStyle strokeStyle,
  double strokeWidth,
  bool showControls,
  List<Offset> snapPoints,
});
