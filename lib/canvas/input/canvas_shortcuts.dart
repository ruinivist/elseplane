// Dispatches canvas keyboard commands after focused surfaces have priority.
// Used by CanvasView alongside native editor and browser clipboard handlers.

import 'dart:async';

import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;

// ---------- Keyboard dispatch ----------

class CanvasShortcuts {
  CanvasShortcuts({
    required this.input,
    required this.macOS,
    required this.enabled,
    required this.blocked,
    required this.currentRoute,
    required this.editing,
    required this.menuOpen,
    required this.foreignMenuOpen,
    required this.nativeClipboard,
    required this.openLibrary,
    required this.openFind,
    required this.copy,
    required this.paste,
    required this.closeMenu,
    required this.escape,
    required this.selectAll,
  });

  static const Map<CanvasTool, LogicalKeyboardKey> toolKeys = {
    CanvasTool.text: LogicalKeyboardKey.keyT,
    CanvasTool.code: LogicalKeyboardKey.keyC,
    CanvasTool.media: LogicalKeyboardKey.keyM,
    CanvasTool.frame: LogicalKeyboardKey.keyF,
    CanvasTool.shape: LogicalKeyboardKey.keyS,
    CanvasTool.pen: LogicalKeyboardKey.keyP,
    CanvasTool.eraser: LogicalKeyboardKey.keyE,
    CanvasTool.arrow: LogicalKeyboardKey.keyA,
  };

  final CanvasInput input;
  final bool Function() macOS;
  final bool Function() enabled;
  final bool Function() blocked;
  final bool Function() currentRoute;
  final bool Function() editing;
  final bool Function() menuOpen;
  final bool Function() foreignMenuOpen;
  final bool Function() nativeClipboard;
  final Future<void> Function() openLibrary;
  final bool Function() openFind;
  final void Function({required bool cut}) copy;
  final VoidCallback paste;
  final VoidCallback closeMenu;
  final VoidCallback escape;
  final VoidCallback selectAll;

  bool find(KeyEvent event) {
    if (!SingleActivator(
      LogicalKeyboardKey.keyF,
      meta: macOS(),
      control: !macOS(),
    ).accepts(event, HardwareKeyboard.instance)) {
      return false;
    }
    if (blocked() || !enabled() || !currentRoute() || menuOpen() || foreignMenuOpen()) return false;
    return input.pressing || event is! KeyDownEvent || openFind();
  }

  bool handle(KeyEvent event) {
    final session = input.session;
    final keyboard = HardwareKeyboard.instance;
    final mac = macOS();
    // A release must count even when a menu, dialog or field owns the keyboard.
    if (event is KeyUpEvent && event.logicalKey == LogicalKeyboardKey.space) input.spaceHeld = false;
    if (keyboard.isAltPressed) input.cancelDoubleClick();
    input.modifierPressed.value = mac ? keyboard.isMetaPressed : keyboard.isControlPressed;
    final picker = SingleActivator(LogicalKeyboardKey.keyP, meta: mac, control: !mac).accepts(event, keyboard);
    if (blocked()) return picker;
    if (!enabled() || !currentRoute()) return false;
    final plain =
        event is KeyDownEvent &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isShiftPressed;
    if (!menuOpen() && foreignMenuOpen()) return false;
    if (input.pressing) {
      // Alt or Ctrl may be held for the drag itself.
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) input.cancelGesture();
      return event is! KeyUpEvent;
    }
    if (picker) {
      if (event is KeyDownEvent) unawaited(openLibrary());
      return true;
    }
    final command = mac
        ? keyboard.isMetaPressed && !keyboard.isControlPressed
        : keyboard.isControlPressed && !keyboard.isMetaPressed;
    final plainCommand = command && !keyboard.isAltPressed && !keyboard.isShiftPressed;
    final down = event is KeyDownEvent || event is KeyRepeatEvent;
    if ((!editing() || menuOpen()) && down && command && !keyboard.isAltPressed) {
      final run = switch (event.logicalKey) {
        LogicalKeyboardKey.keyG => keyboard.isShiftPressed ? session.ungroup : session.wrapInFrame,
        LogicalKeyboardKey.keyL when keyboard.isShiftPressed => session.toggleLock,
        _ => null,
      };
      if (run != null) {
        if (event is KeyDownEvent) input.runCommand(() => run(session.selectedIds));
        return true;
      }
      final right =
          event.logicalKey == LogicalKeyboardKey.bracketRight ||
          keyboard.isShiftPressed && event.logicalKey == LogicalKeyboardKey.braceRight;
      final left =
          event.logicalKey == LogicalKeyboardKey.bracketLeft ||
          keyboard.isShiftPressed && event.logicalKey == LogicalKeyboardKey.braceLeft;
      if (right || left) {
        final action = switch (keyboard.isShiftPressed) {
          true => right ? ArrangeAction.front : ArrangeAction.back,
          false => right ? ArrangeAction.forward : ArrangeAction.backward,
        };
        // The Arrange menu stays open for repeated use.
        if (input.canRunCommand) session.arrange(session.selectedIds, action);
        return true;
      }
    }
    if (menuOpen()) {
      if (event is KeyDownEvent && plainCommand) {
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX || key == LogicalKeyboardKey.keyV) {
          if (nativeClipboard()) return false;
          if (key == LogicalKeyboardKey.keyV) {
            paste();
          } else {
            copy(cut: key == LogicalKeyboardKey.keyX);
          }
          return true;
        }
      }
      if (plain &&
          (event.logicalKey == LogicalKeyboardKey.delete || event.logicalKey == LogicalKeyboardKey.backspace)) {
        input.runCommand(() => session.delete(session.selectedIds));
        return true;
      }
      if (plain && event.logicalKey == LogicalKeyboardKey.escape) closeMenu();
      return false;
    }
    if (plain && event.logicalKey == LogicalKeyboardKey.escape) {
      escape();
      return true;
    }
    if (editing()) return false;
    if (down && command && !keyboard.isAltPressed && event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (keyboard.isShiftPressed) {
        input.redo();
      } else {
        input.undo();
      }
      return true;
    }
    if (const SingleActivator(LogicalKeyboardKey.keyY, control: true).accepts(event, keyboard)) {
      input.redo();
      return true;
    }
    if (event is KeyDownEvent && plainCommand && event.logicalKey == LogicalKeyboardKey.keyD) {
      // Without a target, the browser keeps the key.
      if (session.selectedIds.isEmpty) return false;
      input.runCommand(() => session.duplicate(session.selectedIds, scale: input.viewport.scale));
      return true;
    }
    if (event is KeyDownEvent && plainCommand && !nativeClipboard()) {
      if (event.logicalKey == LogicalKeyboardKey.keyC || event.logicalKey == LogicalKeyboardKey.keyX) {
        if (session.selectedIds.isEmpty) return false;
        copy(cut: event.logicalKey == LogicalKeyboardKey.keyX);
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyV) {
        paste();
        return true;
      }
    }
    if (event is KeyDownEvent && plainCommand && event.logicalKey == LogicalKeyboardKey.keyA) {
      selectAll();
      return true;
    }
    if (plain) {
      for (final tool in toolKeys.entries) {
        if (tool.value != event.logicalKey) continue;
        input.toggleTool(tool.key);
        return true;
      }
    }
    if (down && (event.logicalKey == LogicalKeyboardKey.delete || event.logicalKey == LogicalKeyboardKey.backspace)) {
      input.runCommand(() => session.delete(session.selectedIds));
      return true;
    }
    if (event.logicalKey != LogicalKeyboardKey.space) return false;
    if (down) input.spaceHeld = true;
    // In Select, Space keeps its normal use, such as pressing a focused button.
    return session.tool != CanvasTool.select;
  }
}
