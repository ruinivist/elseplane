import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

class FrameTool extends ChangeNotifier {
  FrameTool(this.onFrame);
  final ValueChanged<Rect> onFrame;
  int? _pointer;
  Offset? _start;
  Rect? preview;
  void onPointerDown(PointerDownEvent event, Offset position) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    _pointer = event.pointer;
    _start = position;
  }

  void onPointerMove(PointerMoveEvent event, Offset position) {
    if (_pointer != event.pointer) return;
    preview = Rect.fromPoints(_start!, position);
    notifyListeners();
  }

  void onPointerUp(PointerUpEvent event, Offset position) {
    if (_pointer != event.pointer) return;
    final rect = Rect.fromPoints(_start!, position);
    cancel();
    if (rect.width >= frameMinimumSize.width && rect.height >= frameMinimumSize.height) onFrame(rect);
  }

  void cancel() {
    if (_pointer == null) return;
    _pointer = null;
    _start = null;
    preview = null;
    notifyListeners();
  }
}
