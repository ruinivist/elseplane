// Retains the Markdown field of a shape label.
// Owned by CanvasView across lazy culling.

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_field.dart';
import 'package:flutter/widgets.dart';

// ---------- Resources ----------

class ShapeEditorResources extends ElementResources<ShapeElementData> {
  ShapeEditorResources(
    EditorSession session,
    ShapeElementData data,
    AttachmentStore attachmentStore, {
    String canvasDirectory = '',
  }) : super(session, data) {
    field = TextMarkdownField(this, data.text, attachmentStore, canvasDirectory: canvasDirectory);
  }

  late final TextMarkdownField field;

  @override
  late final fields = {EditorField.markdown: field.focusNode};

  @override
  Offset get canvasPosition => data.position;

  @override
  Size get canvasSize => data.size;

  @override
  void fieldOpened() => field.controller.selection = TextSelection.collapsed(offset: field.controller.text.length);

  @override
  void synchronizeData(ShapeElementData previous, {required bool restored}) {
    if (previous.text != data.text) field.synchronize(data.text);
  }

  @override
  void detach() {
    field.images.retire();
    super.detach();
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }
}
