// Retains the typing state of a Markdown field and handles its pasting.
// Owned by the resources of Text blocks and shape labels.

import 'dart:async';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_images.dart';
import 'package:elseplane/ui/common/paste_into_field.dart';
import 'package:elseplane/ui/common/retained_scroll_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:super_clipboard/super_clipboard.dart';

class TextMarkdownField {
  TextMarkdownField(this.resources, String source, AttachmentStore attachmentStore, {required String canvasDirectory})
    : images = TextMarkdownImages(source, attachmentStore, canvasDirectory: canvasDirectory),
      controller = TextEditingController(text: source) {
    controller.addListener(_save);
  }

  final ElementResources resources;
  final TextMarkdownImages images;
  final TextEditingController controller;
  final focusNode = FocusNode();
  final scrollController = RetainedScrollController();

  /// Shows an accepted [source].
  void synchronize(String source) {
    images.synchronize(source);
    if (controller.text != source) controller.text = source;
  }

  void _save() {
    if (resources.attached) resources.session.setMarkdown(resources.data.id, controller.text);
  }

  // ---------- Pasting ----------

  Future<void> paste(Future<ClipboardReader> readerFuture) async {
    // The canvas can move to another folder while the clipboard is read.
    final canvasDirectory = images.canvasDirectory;
    try {
      final clipboard = await readCanvasClipboard(await readerFuture, pdf: false);
      if (!resources.attached) return;
      if (clipboard.file case final image?) {
        await insertPastedImage(image.bytes, image.extension, canvasDirectory: canvasDirectory);
      } else if (clipboard.text case final text?) {
        insertPastedText(text);
      }
    } on Object {
      if (resources.attached) rethrow;
    }
  }

  Future<void> insertPastedImage(Uint8List bytes, String extension, {required String canvasDirectory}) async {
    final image = await importCanvasImage(
      bytes,
      extension,
      images.attachmentStore,
      canvasDirectory: canvasDirectory,
      isLive: () => resources.attached,
    );
    if (image == null || !resources.attached) return;
    insertPastedText('![pasted image](${image.reference})');
  }

  void insertPastedText(String text) => pasteIntoField(controller, text);

  void dispose() {
    controller.dispose();
    focusNode.dispose();
    scrollController.dispose();
    images.dispose();
  }
}
