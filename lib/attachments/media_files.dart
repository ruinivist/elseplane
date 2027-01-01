// Reads dropped, pasted and picked pictures and PDFs.
// Used by the canvas, Markdown fields and Media blocks before an import.

import 'dart:async';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:super_clipboard/super_clipboard.dart';

// ---------- Types ----------

const canvasImageFormats = <FileFormat, String>{
  Formats.png: 'png',
  Formats.jpeg: 'jpg',
  Formats.gif: 'gif',
  Formats.webp: 'webp',
};

const Map<FileFormat, String> canvasMediaFormats = {...canvasImageFormats, Formats.pdf: 'pdf'};

typedef MediaFile = ({Uint8List bytes, String extension, String? name});
typedef CanvasClipboardSnapshot = ({String? text, MediaFile? file});

// ---------- Reading ----------

/// Reads plain text and an image, or a PDF if [pdf] is set and there is no image.
/// Used by canvas paste handling before interpreting internal payloads.
Future<CanvasClipboardSnapshot> readCanvasClipboard(
  ClipboardReader reader, {
  required bool pdf,
}) async {
  final file =
      await readCanvasFile(reader, canvasImageFormats) ??
      (pdf ? await readCanvasFile(reader, const {Formats.pdf: 'pdf'}) : null);
  final text = reader.canProvide(Formats.plainText) ? await reader.readValue(Formats.plainText) : null;
  return (text: text, file: file);
}

Future<MediaFile?> readCanvasFile(DataReader? reader, Map<FileFormat, String> types) async {
  if (reader == null) return null;
  final formats = reader.getFormats(types.keys.toList());
  if (formats.isEmpty) return null;
  final format = formats.first as FileFormat;
  final result = Completer<MediaFile?>();
  // getFile synthesizes files from desktop file:// URIs by default.
  final progress = reader.getFile(
    format,
    (file) async {
      try {
        validateAttachmentSize(file.fileSize ?? 0, 'File exceeds $attachmentMaximumLabel');
        final bytes = await file.readAll();
        validateAttachmentSize(bytes.length, 'File exceeds $attachmentMaximumLabel');
        if (!result.isCompleted) result.complete((bytes: bytes, extension: types[format]!, name: file.fileName));
      } on Object catch (error, stackTrace) {
        if (!result.isCompleted) result.completeError(error, stackTrace);
      }
    },
    onError: (error) {
      if (!result.isCompleted) result.completeError(error);
    },
  );
  if (progress == null && !result.isCompleted) result.complete(null);
  return await result.future;
}
