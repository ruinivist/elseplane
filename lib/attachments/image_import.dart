// Validates and stores local images and PDFs for canvas edits.

import 'dart:typed_data';
import 'dart:ui';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:pdfrx/pdfrx.dart';

/// Returns null if the target disappears meanwhile. A file that was already being stored then stays, unused.
Future<({String reference, Size size})?> importCanvasImage(
  Uint8List bytes,
  String extension,
  Attachments attachments, {
  required bool Function() isLive,
}) async {
  final suffix = extension.toLowerCase();
  final size = await readCanvasImageSize(bytes);
  if (!isLive()) return null;
  final reference = await attachments.add(bytes, suffix == 'jpeg' ? 'jpg' : suffix);
  return isLive() ? (reference: reference, size: size) : null;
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
  Attachments attachments, {
  required bool Function() isLive,
}) async {
  final document = await openCanvasPdf(bytes);
  await document.dispose();
  if (!isLive()) return null;
  final reference = await attachments.add(bytes, 'pdf');
  return isLive() ? reference : null;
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
