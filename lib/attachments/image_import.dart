// Validates and stores local images and PDFs for canvas edits.

import 'dart:typed_data';
import 'dart:ui';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:uuid/uuid.dart';

/// Returns null if the target disappears before the image can be published.
Future<({String reference, Size size})?> importCanvasImage(
  Uint8List bytes,
  String extension,
  AttachmentStore store, {
  required String canvasDirectory,
  required bool Function() isLive,
}) async {
  final suffix = extension.toLowerCase();
  final reference = 'attachments/${const Uuid().v4()}.${suffix == 'jpeg' ? 'jpg' : suffix}';
  if (!isImageReference(reference)) throw const FormatException('Unsupported image type');
  final size = await readCanvasImageSize(bytes);
  if (!await _store(bytes, store, canvasDirectory, reference, isLive)) return null;
  return (reference: reference, size: size);
}

Future<PdfDocument> openCanvasPdf(Uint8List bytes) async {
  validateAttachmentSize(bytes.length, 'PDF exceeds $attachmentMaximumLabel');
  await pdfrxFlutterInitialize();
  final document = await PdfDocument.openData(bytes);
  if (document.isEncrypted ||
      document.pages.isEmpty ||
      document.pages.any(
        (page) => !page.width.isFinite || !page.height.isFinite || page.width <= 0 || page.height <= 0,
      )) {
    await document.dispose();
    throw const FormatException('Invalid or encrypted PDF');
  }
  return document;
}

Future<String?> importCanvasPdf(
  Uint8List bytes,
  AttachmentStore store, {
  required String canvasDirectory,
  required bool Function() isLive,
}) async {
  final document = await openCanvasPdf(bytes);
  await document.dispose();
  final reference = 'attachments/${const Uuid().v4()}.pdf';
  return await _store(bytes, store, canvasDirectory, reference, isLive) ? reference : null;
}

Future<bool> _store(
  Uint8List bytes,
  AttachmentStore store,
  String canvasDirectory,
  String reference,
  bool Function() isLive,
) async {
  final path = resolveAttachmentPath(canvasDirectory, reference);
  if (!isLive()) return false;
  var written = false;
  try {
    await store.write(path, bytes);
    return written = isLive();
  } finally {
    if (!written) {
      try {
        await store.delete(path);
      } on Object {
        // Cleanup must not hide the original failure.
      }
    }
  }
}

// ---------- Image validation ----------

/// Decodes the first frame to validate and measure an image on every supported platform.
/// Used by attachment validation and clipboard/device image placement.
Future<Size> readCanvasImageSize(Uint8List bytes) async {
  validateAttachmentSize(bytes.length, 'Image exceeds $attachmentMaximumLabel');
  Codec? codec;
  FrameInfo? frame;
  try {
    codec = await instantiateImageCodec(bytes);
    frame = await codec.getNextFrame();
    return Size(frame.image.width.toDouble(), frame.image.height.toDouble());
  } catch (error) {
    throw FormatException('Invalid encoded image: $error');
  } finally {
    frame?.image.dispose();
    codec?.dispose();
  }
}
