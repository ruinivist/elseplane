// Retains native text editing state for a persisted shape label.
// Owned by CanvasView across lazy culling.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/ui/common/retained_scroll_controller.dart';
import 'package:flutter/widgets.dart';

// ---------- Resources ----------

class ShapeEditorResources extends ElementResources<ShapeElementData> {
  ShapeEditorResources(EditorSession session, ShapeElementData data) : super(session, data) {
    controller = TextEditingController(text: data.text)..addListener(_syncText);
  }

  late final TextEditingController controller;
  final FocusNode focusNode = FocusNode();
  final RetainedScrollController scrollController = RetainedScrollController();

  @override
  late final fields = {EditorField.shapeText: focusNode};

  @override
  Offset get canvasPosition => data.position;

  @override
  Size get canvasSize => data.size;

  @override
  void enterEditing() {
    if (attached) controller.selection = TextSelection.collapsed(offset: controller.text.length);
    super.enterEditing();
  }

  @override
  void activated() {
    if (editing) focusNode.requestFocus();
  }

  @override
  void synchronizeData(ShapeElementData previous, {required bool restored}) {
    if (controller.text == data.text) return;
    controller.value = TextEditingValue(
      text: data.text,
      selection: TextSelection.collapsed(offset: data.text.length),
    );
  }

  void _syncText() {
    if (!attached || data.text == controller.text) return;
    session.setShapeText(data.id, controller.text);
  }

  @override
  void dispose() {
    controller
      ..removeListener(_syncText)
      ..dispose();
    focusNode.dispose();
    scrollController.dispose();
    super.dispose();
  }
}
