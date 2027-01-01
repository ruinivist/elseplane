// Defines what floating controls may ask of the mounted canvas view.
// Implemented by CanvasView and provided to its chrome.

abstract interface class CanvasActions {
  /// Returns focus to the open field, unless a text input or menu is in use.
  void resumeEditorFocus();
  void fitFrame(String id);
  void jumpToOutlineItem(String id);
  void focusCanvas();

  /// Whether outline actions are unavailable at this moment.
  /// It does not notify; widgets that show it must select its sources.
  bool get outlineBlocked;
}
