// Dispatches canvas keyboard commands after focused surfaces have priority.
// Used by CanvasView alongside native editor and browser clipboard handlers.

import 'dart:async';

import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/canvas_keys.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;

// ---------- Keyboard dispatch ----------

class CanvasShortcuts {
  CanvasShortcuts({
    required this.input,
    required this.keys,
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

  final CanvasInput input;
  final CanvasKeys Function() keys;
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
    if (!keys().find.accepts(event, HardwareKeyboard.instance)) return false;
    if (blocked() || !enabled() || !currentRoute() || menuOpen() || foreignMenuOpen()) return false;
    return input.pressing || event is! KeyDownEvent || openFind();
  }

  bool handle(KeyEvent event) {
    final session = input.session;
    final keyboard = HardwareKeyboard.instance;
    final keys = this.keys();
    final down = event is KeyDownEvent || event is KeyRepeatEvent;
    bool pressed(SingleActivator key) => key.accepts(event, keyboard);
    // A release must count even when a menu, dialog or field owns the keyboard.
    if (event is KeyUpEvent && event.logicalKey == CanvasKeys.pan) input.spaceHeld = false;
    if (keyboard.isAltPressed) input.cancelDoubleClick();
    input.modifierPressed.value = keys.macOS ? keyboard.isMetaPressed : keyboard.isControlPressed;
    final library = pressed(keys.library);
    if (blocked()) return library;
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
      if (event is KeyDownEvent && event.logicalKey == CanvasKeys.cancel) input.cancelGesture();
      return event is! KeyUpEvent;
    }
    if (library) {
      if (event is KeyDownEvent) unawaited(openLibrary());
      return true;
    }
    if (!editing() || menuOpen()) {
      final run = pressed(keys.wrapInFrame)
          ? session.wrapInFrame
          : pressed(keys.ungroup)
          ? session.ungroup
          : pressed(keys.lock)
          ? session.toggleLock
          : null;
      if (run != null) {
        if (event is KeyDownEvent) input.runCommand(() => run(session.selectedIds));
        return true;
      }
      for (final action in ArrangeAction.values) {
        if (!keys.arrange(action).any(pressed)) continue;
        // The Arrange menu stays open for repeated use.
        if (input.canRunCommand) session.arrange(session.selectedIds, action);
        return true;
      }
    }
    final cut = event is KeyDownEvent && pressed(keys.cut);
    final copies = cut || event is KeyDownEvent && pressed(keys.copy);
    final pastes = event is KeyDownEvent && pressed(keys.paste);
    if (menuOpen()) {
      if (copies || pastes) {
        if (nativeClipboard()) return false;
        pastes ? paste() : copy(cut: cut);
        return true;
      }
      if (event is KeyDownEvent && keys.delete.any(pressed)) {
        input.runCommand(() => session.delete(session.selectedIds));
        return true;
      }
      if (plain && event.logicalKey == CanvasKeys.cancel) closeMenu();
      return false;
    }
    if (plain && event.logicalKey == CanvasKeys.cancel) {
      escape();
      return true;
    }
    if (editing()) return false;
    if (pressed(keys.undo)) {
      input.undo();
      return true;
    }
    if (keys.redo.any(pressed)) {
      input.redo();
      return true;
    }
    if (event is KeyDownEvent && pressed(keys.duplicate)) {
      // Without a target, the browser keeps the key.
      if (session.selectedIds.isEmpty) return false;
      input.runCommand(() => session.duplicate(session.selectedIds, scale: input.viewport.scale));
      return true;
    }
    if ((copies || pastes) && !nativeClipboard()) {
      if (copies && session.selectedIds.isEmpty) return false;
      pastes ? paste() : copy(cut: cut);
      return true;
    }
    if (event is KeyDownEvent && pressed(keys.selectAll)) {
      selectAll();
      return true;
    }
    if (plain) {
      for (final tool in CanvasKeys.tools.entries) {
        if (tool.value != event.logicalKey) continue;
        input.toggleTool(tool.key);
        return true;
      }
    }
    // Delete works with any modifier held.
    if (down && keys.delete.any((key) => key.trigger == event.logicalKey)) {
      input.runCommand(() => session.delete(session.selectedIds));
      return true;
    }
    if (event.logicalKey != CanvasKeys.pan) return false;
    if (down) input.spaceHeld = true;
    // In Select, Space keeps its normal use, such as pressing a focused button.
    return session.tool != CanvasTool.select;
  }
}
