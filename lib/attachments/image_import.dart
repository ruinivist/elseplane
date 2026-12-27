// Validates encoded attachment images and their storage limits.
// Used by image edits and project/library transfers before saving attachments.

import 'dart:typed_data';
import 'dart:ui';

import 'package:elseplane/attachments/attachment_store.dart';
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
  if (!isCanvasAttachmentReference(reference)) throw const FormatException('Unsupported image type');
  final path = resolveAttachmentPath(canvasDirectory, reference);
  final size = await readCanvasImageSize(bytes);
  if (!isLive()) return null;
  var written = false;
  try {
    await store.write(path, bytes);
    written = isLive();
    return written ? (reference: reference, size: size) : null;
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

Future<void> validateCanvasAttachment(String path, Uint8List bytes) async {
  if (!attachmentPathPattern.hasMatch(path)) throw FormatException('Invalid attachment path: $path');
  validateAttachmentSize(bytes.length, 'Attachment exceeds 10 MiB: $path');
  try {
    await readCanvasImageSize(bytes);
  } catch (error) {
    throw FormatException('Invalid encoded image: $path ($error)');
  }
}

/// Decodes the first frame to validate and measure an image on every supported platform.
/// Used by attachment validation and clipboard/device image placement.
Future<Size> readCanvasImageSize(Uint8List bytes) async {
  validateAttachmentSize(bytes.length, 'Image exceeds 10 MiB');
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
