// Synchronizes retained rendering resources with accepted editor snapshots.
// Owned by CanvasView outside lazily culled element widgets.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show FocusNode, WidgetsBinding;

// ---------- Presentation adapter ----------

abstract class ElementResources<T extends CanvasElementData> extends ChangeNotifier {
  ElementResources(this.session, T data)
    : _data = data,
      _restoration = session.restorationGeneration,
      _targetLifetime = session.elementLifetime(data.id) {
    _interaction = _currentInteraction;
    session.addListener(_synchronize);
  }

  final EditorSession session;
  T _data;
  final Object? _targetLifetime;
  int _restoration;
  late (bool, bool, bool, EditorField?) _interaction;
  bool _disposed = false;
  bool _detached = false;
  bool get disposed => _disposed;
  T get data => _data;
  bool get selected => attached && session.isSelected(data.id);
  bool get active => attached && session.activeId == data.id;
  bool get locked => attached && session.isLocked(data.id);
  bool get autoArrange => data.autoArrange;
  bool get attached =>
      _targetLifetime != null &&
      !disposed &&
      !_detached &&
      session.isLive &&
      identical(_targetLifetime, session.elementLifetime(data.id));

  (bool, bool, bool, EditorField?) get _currentInteraction {
    final editing = session.editing;
    return (selected, active, locked, editing?.id == data.id ? editing?.field : null);
  }

  void _synchronize() {
    if (!attached) {
      detach();
      return;
    }
    final next = session.element(data.id);
    if (next is! T || next.runtimeType != data.runtimeType) return;
    final previous = _data;
    final interaction = _currentInteraction;
    final restored = _restoration != session.restorationGeneration;
    if (next == previous && !restored && interaction == _interaction) return;
    _data = next;
    _restoration = session.restorationGeneration;
    _interaction = interaction;
    synchronizeData(previous, restored: restored);
    notifyListeners();
  }

  @protected
  void synchronizeData(T previous, {required bool restored}) {}

  Offset get canvasPosition;
  Size get canvasSize;

  // ---------- Text fields ----------

  /// The element's text fields, with the one that opens by default first.
  Map<EditorField, FocusNode> get fields => const {};

  bool get editing => attached && session.editing?.id == data.id;

  /// Whether the canvas accepts input. CanvasView sets this, because a blocked page must not regain focus.
  bool Function() canFocus = () => true;

  /// Opens the default field.
  void enterEditing() {
    if (!attached || fields.isEmpty) return;
    session.editField((id: data.id, field: fields.keys.first));
    focusOpenField();
  }

  /// Closes the open field if it belongs to this element.
  void finishEditing() {
    if (!attached) return;
    if (editing) session.editField(null);
    for (final focus in fields.values) {
      focus.unfocus();
    }
  }

  /// Runs when the element is activated without asking for its editor.
  void activated() {}

  /// Focuses the open field after this frame has built it.
  void focusOpenField() {
    if (session.editing case final open? when editing) {
      focusAfterFrame(() {
        if (session.editing == open) fields[open.field]!.requestFocus();
      });
    }
  }

  @protected
  void focusAfterFrame(VoidCallback focus) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && canFocus()) focus();
    });
  }

  // ---------- Lifecycle ----------

  void detach() {
    _detached = true;
  }

  @override
  void dispose() {
    detach();
    _disposed = true;
    session.removeListener(_synchronize);
    super.dispose();
  }
}
