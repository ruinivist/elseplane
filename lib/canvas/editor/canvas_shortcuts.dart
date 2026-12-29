// Dispatches canvas keyboard commands after focused surfaces have priority.
// Used by CanvasView alongside native editor and browser clipboard handlers.

import 'dart:async';

import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show BuildContext, EditableText, FocusManager, FocusNode, SingleActivator;

// ---------- Keyboard dispatch ----------

class CanvasShortcuts {
  CanvasShortcuts({
    required this.input,
    required this.fieldForFocus,
    required this.keepsEditorOpen,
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
    required this.arrange,
    required this.copy,
    required this.paste,
    required this.delete,
    required this.closeMenu,
    required this.escape,
    required this.selectAll,
    this.wrap,
    this.ungroup,
    this.toggleLock,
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
  final EditorContext? Function(FocusNode) fieldForFocus;
  final bool Function(BuildContext) keepsEditorOpen;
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
  final void Function({required bool forward, required bool toEnd}) arrange;
  final void Function({required bool cut}) copy;
  final VoidCallback paste;
  final VoidCallback delete;
  final VoidCallback closeMenu;
  final VoidCallback escape;
  final VoidCallback selectAll;
  final VoidCallback? wrap;
  final VoidCallback? ungroup;
  final VoidCallback? toggleLock;

  void focusChanged() {
    final node = FocusManager.instance.primaryFocus;
    if (node == null) return;
    final field = fieldForFocus(node);
    if (field != null) {
      // A field stays mounted until the next frame after its element was left, and must not reopen by then.
      if (field.id == input.session.activeId) input.session.editField(field);
      return;
    }
    final context = node.context;
    if (context != null &&
        (context.widget is EditableText || context.findAncestorWidgetOfExactType<EditableText>() != null) &&
        !keepsEditorOpen(context)) {
      input.session.editField(null);
    }
  }

  bool find(KeyEvent event) {
    if (!SingleActivator(
      LogicalKeyboardKey.keyF,
      meta: macOS(),
      control: !macOS(),
    ).accepts(event, HardwareKeyboard.instance)) {
      return false;
    }
    if (blocked() || !enabled() || !currentRoute() || menuOpen() || foreignMenuOpen()) return false;
    return event is! KeyDownEvent || openFind();
  }

  bool handle(KeyEvent event) {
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
      final action = switch (event.logicalKey) {
        LogicalKeyboardKey.keyG => keyboard.isShiftPressed ? ungroup : wrap,
        LogicalKeyboardKey.keyL when keyboard.isShiftPressed => toggleLock,
        _ => null,
      };
      if (action != null) {
        if (event is KeyDownEvent) action();
        return true;
      }
      final right =
          event.logicalKey == LogicalKeyboardKey.bracketRight ||
          keyboard.isShiftPressed && event.logicalKey == LogicalKeyboardKey.braceRight;
      final left =
          event.logicalKey == LogicalKeyboardKey.bracketLeft ||
          keyboard.isShiftPressed && event.logicalKey == LogicalKeyboardKey.braceLeft;
      if (right || left) {
        arrange(forward: right, toEnd: keyboard.isShiftPressed);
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
          (event.logicalKey == LogicalKeyboardKey.delete || mac && event.logicalKey == LogicalKeyboardKey.backspace)) {
        delete();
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
    if (event is KeyDownEvent && plainCommand && event.logicalKey == LogicalKeyboardKey.keyD) {
      return input.duplicate();
    }
    if (event is KeyDownEvent && plainCommand && !nativeClipboard()) {
      if (event.logicalKey == LogicalKeyboardKey.keyC || event.logicalKey == LogicalKeyboardKey.keyX) {
        if (input.session.selectedIds.isEmpty && input.session.activeId == null) return false;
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
    if (down &&
        (event.logicalKey == LogicalKeyboardKey.delete || mac && event.logicalKey == LogicalKeyboardKey.backspace)) {
      delete();
      return true;
    }
    if (event.logicalKey != LogicalKeyboardKey.space) return false;
    if (down) input.spaceHeld = true;
    // In Select, Space keeps its normal use, such as pressing a focused button.
    return input.session.tool != CanvasTool.select;
  }
}
