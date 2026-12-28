// Defines what floating controls may ask of the mounted canvas view.
// Implemented by CanvasView and provided to its chrome.

import 'package:elseplane/canvas/editor/editor_session.dart';

abstract interface class CanvasActions {
  /// Returns focus to the editor of [editing] if it is still open after this frame.
  void resumeEditorFocus(EditorContext editing);
  void fitFrame(String id);
  void jumpToOutlineItem(String id);
  void focusCanvas();

  /// Whether outline actions are unavailable at this moment.
  /// It does not notify; widgets that show it must select its sources.
  bool get outlineBlocked;

  /// The tap region of the active block's own field, or null if it has none.
  /// It changes only with the session's active element.
  Object? get activeTapRegionGroup;
}
