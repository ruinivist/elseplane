// Lists each canvas key combination once.
// Shortcuts match these keys, and menus and tooltips show them.

import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;

/// Where a command has several keys, a menu shows the first.
class CanvasKeys {
  const CanvasKeys(TargetPlatform platform) : macOS = platform == TargetPlatform.macOS;

  final bool macOS;

  static const Map<CanvasTool, LogicalKeyboardKey> tools = {
    CanvasTool.text: LogicalKeyboardKey.keyT,
    CanvasTool.code: LogicalKeyboardKey.keyC,
    CanvasTool.media: LogicalKeyboardKey.keyM,
    CanvasTool.frame: LogicalKeyboardKey.keyF,
    CanvasTool.shape: LogicalKeyboardKey.keyS,
    CanvasTool.pen: LogicalKeyboardKey.keyP,
    CanvasTool.eraser: LogicalKeyboardKey.keyE,
    CanvasTool.arrow: LogicalKeyboardKey.keyA,
  };
  static const LogicalKeyboardKey cancel = LogicalKeyboardKey.escape;
  static const LogicalKeyboardKey pan = LogicalKeyboardKey.space;
  static const redoAlternative = SingleActivator(LogicalKeyboardKey.keyY, control: true);

  SingleActivator get library => _command(LogicalKeyboardKey.keyP);
  SingleActivator get find => _command(LogicalKeyboardKey.keyF);
  SingleActivator get undo => _command(LogicalKeyboardKey.keyZ);
  List<SingleActivator> get redo => [_command(LogicalKeyboardKey.keyZ, shift: true), redoAlternative];
  SingleActivator get cut => _command(LogicalKeyboardKey.keyX);
  SingleActivator get copy => _command(LogicalKeyboardKey.keyC);
  SingleActivator get paste => _command(LogicalKeyboardKey.keyV);
  SingleActivator get duplicate => _command(LogicalKeyboardKey.keyD);
  SingleActivator get selectAll => _command(LogicalKeyboardKey.keyA);
  SingleActivator get wrapInFrame => _command(LogicalKeyboardKey.keyG);
  SingleActivator get ungroup => _command(LogicalKeyboardKey.keyG, shift: true);
  SingleActivator get lock => _command(LogicalKeyboardKey.keyL, shift: true);
  List<SingleActivator> get delete {
    const delete = SingleActivator(LogicalKeyboardKey.delete);
    const backspace = SingleActivator(LogicalKeyboardKey.backspace);
    return macOS ? const [backspace, delete] : const [delete, backspace];
  }

  /// Many keyboards report a brace for a bracket pressed with Shift.
  List<SingleActivator> arrange(ArrangeAction action) => switch (action) {
    ArrangeAction.forward => [_command(LogicalKeyboardKey.bracketRight)],
    ArrangeAction.backward => [_command(LogicalKeyboardKey.bracketLeft)],
    ArrangeAction.front => [
      _command(LogicalKeyboardKey.bracketRight, shift: true),
      _command(LogicalKeyboardKey.braceRight, shift: true),
    ],
    ArrangeAction.back => [
      _command(LogicalKeyboardKey.bracketLeft, shift: true),
      _command(LogicalKeyboardKey.braceLeft, shift: true),
    ],
  };

  SingleActivator _command(LogicalKeyboardKey key, {bool shift = false}) =>
      SingleActivator(key, meta: macOS, control: !macOS, shift: shift);
}
