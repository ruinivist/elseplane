// Retains the Markdown field of a Text block.
// Used by text views, clipboard insertion, and editing controls.

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/element_resources.dart';
import 'package:elseplane/canvas/elements/markdown/text_markdown_field.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/widgets.dart';

// ---------- Resources ----------

/// Owns mutable state for a persisted text element.
/// Used by the text tool, Markdown surfaces, controls, and persistence.
class TextEditorResources extends ElementResources<TextElementData> {
  TextEditorResources(
    EditorSession session,
    TextElementData data,
    AttachmentStore attachmentStore, {
    String canvasDirectory = '',
  }) : super(session, data) {
    field = TextMarkdownField(this, data.markdown, attachmentStore, canvasDirectory: canvasDirectory);
  }

  // ---------- State and geometry ----------

  late final TextMarkdownField field;

  @override
  late final fields = {EditorField.markdown: field.focusNode};

  @override
  Offset get canvasPosition => data.position;

  @override
  Size get canvasSize => data.size;

  @override
  void synchronizeData(TextElementData previous, {required bool restored}) {
    if (previous.markdown != data.markdown) field.synchronize(data.markdown);
  }

  // ---------- Lifecycle ----------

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
