// Retains text controllers and requests accepted content edits.
// Used by text views, clipboard insertion, and editing controls.

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_images.dart';
import 'package:elseplane/ui/common/retained_scroll_controller.dart';
import 'package:flutter/widgets.dart';

// ---------- Resources ----------

/// Owns controllers and mutable state for a persisted text element.
/// Used by the text tool, Markdown surfaces, controls, and persistence.
class TextEditorResources extends ElementResources<TextElementData> {
  // ---------- Construction ----------

  TextEditorResources(
    EditorSession session,
    TextElementData data,
    AttachmentStore attachmentStore, {
    String canvasDirectory = '',
  }) : super(session, data) {
    images = TextMarkdownImages(data.markdown, attachmentStore, canvasDirectory: canvasDirectory);
    controller = TextEditingController(text: data.markdown);
    controller.addListener(_syncMarkdown);
  }

  // ---------- State and geometry ----------

  TextElementData get node => data;
  late final TextEditingController controller;
  late final TextMarkdownImages images;
  String get canvasDirectory => images.canvasDirectory;
  final FocusNode focusNode = FocusNode();
  final scrollController = RetainedScrollController();

  @override
  late final fields = {EditorField.markdown: focusNode};

  double get rotation => node.rotation;

  @override
  Offset get canvasPosition => data.position;

  @override
  Size get canvasSize => Size(data.width, data.height ?? textNodeMinimumHeight);

  TextNodeStyle get style => node.style;

  // ---------- Content insertion ----------

  void insertPastedText(String text) => pasteIntoField(controller, text);

  void setCanvasDirectory(String directory) => images.setCanvasDirectory(directory);

  // ---------- Private helpers ----------

  @override
  void synchronizeData(TextElementData previous, {required bool restored}) {
    if (previous.markdown != data.markdown) images.synchronize(data.markdown);
    if (controller.text != data.markdown) controller.text = data.markdown;
  }

  void _syncMarkdown() {
    if (!attached || node.markdown == controller.text) return;
    session.setMarkdown(data.id, controller.text);
  }

  // ---------- Lifecycle ----------

  @override
  void detach() {
    images.retire();
    super.detach();
  }

  @override
  void dispose() {
    controller
      ..removeListener(_syncMarkdown)
      ..dispose();
    focusNode.dispose();
    scrollController.dispose();
    images.dispose();
    super.dispose();
  }
}
