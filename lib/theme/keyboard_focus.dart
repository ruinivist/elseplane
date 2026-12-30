// Decides when a focused control shows its keyboard outline.
// Used by control_style.dart and by controls that draw their own outline.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// ---------- Keyboard focus ----------

/// True while the focused control should show an outline: after keys or assistive tools, never after a pointer.
/// Flutter reports the same focus for all of them, and menu rows even take it on hover.
final ValueListenable<bool> keyboardFocus = _KeyboardFocus();

class _KeyboardFocus extends ChangeNotifier implements ValueListenable<bool> {
  static final Set<LogicalKeyboardKey> _modifiers = {
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.meta,
  };

  FocusManager? _focus; // Set while something listens.
  var _usesKeys = false;
  var _value = false;

  @override
  bool get value => _value;

  void _show(bool value) {
    if (_value == value) return;
    _value = value;
    notifyListeners();
  }

  // ---------- Input ----------

  KeyEventResult _handleKey(KeyEvent event) {
    final isModifier = _modifiers.contains(event.logicalKey.synonyms.firstOrNull ?? event.logicalKey);
    if (event is! KeyUpEvent && !isModifier) _show(_usesKeys = true);
    return KeyEventResult.ignored;
  }

  void _handlePointer(PointerEvent event) {
    _usesKeys = false;
    if (event is PointerDownEvent) _show(false);
  }

  void _handleSemantics(SemanticsActionEvent event) => _show(_usesKeys = true);

  // A pointer hides the outline only once focus moves, so nudging the mouse does not lose the user's place.
  void _handleFocusChange() => _show(_usesKeys);

  // ---------- Listeners ----------

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) {
      _focus = FocusManager.instance
        ..addEarlyKeyEventHandler(_handleKey)
        ..addListener(_handleFocusChange);
      GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointer);
      SemanticsBinding.instance.addSemanticsActionListener(_handleSemantics);
    }
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners || _focus == null) return;
    _focus!
      ..removeEarlyKeyEventHandler(_handleKey)
      ..removeListener(_handleFocusChange);
    _focus = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_handlePointer);
    SemanticsBinding.instance.removeSemanticsActionListener(_handleSemantics);
  }
}
