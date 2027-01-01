// Synchronizes retained rendering resources with accepted editor snapshots.
// Owned by CanvasView outside lazily culled element widgets.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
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
    if (editing) focusOpenField();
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
  bool get showControls => attached && session.controlsId == data.id;
  bool get locked => attached && session.isLocked(data.id);
  bool get autoArrange => data.autoArrange;
  bool get attached =>
      _targetLifetime != null &&
      !disposed &&
      !_detached &&
      session.isLive &&
      identical(_targetLifetime, session.elementLifetime(data.id));

  (bool, bool, bool, EditorField?) get _currentInteraction => (selected, showControls, locked, openField);

  void _synchronize() {
    if (!attached) {
      detach();
      return;
    }
    final next = session.element(data.id);
    if (next is! T || next.runtimeType != data.runtimeType) return;
    final previous = _data;
    final interaction = _currentInteraction;
    final previousField = _interaction.$4;
    final restored = _restoration != session.restorationGeneration;
    if (next == previous && !restored && interaction == _interaction) return;
    _data = next;
    _restoration = session.restorationGeneration;
    _interaction = interaction;
    synchronizeData(previous, restored: restored);
    notifyListeners();
    if (openField == previousField) return;
    fields[previousField]?.unfocus();
    if (previousField != null) fieldClosed();
    if (openField == null) return;
    fieldOpened();
    focusOpenField();
  }

  @protected
  void synchronizeData(T previous, {required bool restored}) {}

  Offset get canvasPosition;
  Size get canvasSize;

  // ---------- Text fields ----------

  Map<EditorField, FocusNode> get fields => const {};

  /// The open field if it belongs to this element. Only this field is editable, and focus follows it.
  EditorField? get openField => switch (session.editing) {
    (:final id, :final field) when attached && id == data.id => field,
    _ => null,
  };

  bool get editing => openField != null;

  /// Whether the canvas accepts input. CanvasView sets this, because a blocked page must not regain focus.
  bool Function() canFocus = () => true;

  /// Prepares the field that just opened, before it takes focus.
  @protected
  void fieldOpened() {}

  /// Applies what the field that just closed still holds back.
  @protected
  void fieldClosed() {}

  /// Closes the open field if it belongs to this element, which selects the element.
  void finishEditing() {
    if (editing) session.endTyping();
  }

  /// Focuses the open field after this frame has built it.
  void focusOpenField() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (canFocus()) fields[openField]?.requestFocus();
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
