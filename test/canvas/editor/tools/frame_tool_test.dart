import 'dart:ui';

import 'package:elseplane/canvas/editor/tools/frame_tool.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the owner can finish a normalized, large enough live draft', () {
    final accepted = <Rect>[];
    late FrameTool tool;
    tool = FrameTool((rect) {
      expect(tool.preview, isNull);
      accepted.add(rect);
    });
    addTearDown(tool.dispose);
    const down = PointerDownEvent(pointer: 1);
    const up = PointerUpEvent(pointer: 1);
    const start = Offset(200, 150);
    tool
      ..onPointerDown(down, start)
      ..onPointerMove(const PointerMoveEvent(pointer: 1), Offset.zero)
      ..onPointerUp(const PointerUpEvent(pointer: 2), Offset.zero);
    expect(tool.preview, const Rect.fromLTWH(0, 0, 200, 150));
    tool
      ..onPointerUp(up, Offset.zero)
      ..onPointerDown(down, start)
      ..onPointerUp(up, const Offset(60, 0))
      ..onPointerDown(down, start)
      ..cancel()
      ..onPointerUp(up, Offset.zero);
    expect(accepted, [const Rect.fromLTWH(0, 0, 200, 150)]);
  });
}
