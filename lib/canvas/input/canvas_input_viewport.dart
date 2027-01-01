// Describes what canvas input may ask of the measured view.
// Used by CanvasInput and its gestures.

import 'dart:ui';

import 'package:flutter/gestures.dart' show Velocity;

/// Supplies measured viewport operations without giving input ownership of the grid.
/// Implemented by the document-to-grid projection.
abstract interface class CanvasInputViewport {
  double get scale;

  /// The size of the view in pixels.
  Size get viewSize;
  Offset globalToScreen(Offset globalPosition);
  void stopAnimation();
  Offset screenToCanvas(Offset screenPosition);
  Iterable<String> overlapping(Rect screenRect);
  Iterable<String> hitTest(Offset globalPosition);
  void startPan(Offset screenPosition);
  void updatePan(Offset screenPosition, Offset screenDelta);
  void endPan(Velocity velocity);
}
