// Encodes canvas elements and reads compatible clipboard content.
// Used by the editor's copy, cut, paste, and image insertion flows.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/code_fence.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_cloning.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:flutter/widgets.dart' show TextEditingController, TextEditingValue, TextSelection;
import 'package:super_clipboard/super_clipboard.dart';
import 'package:uuid/uuid.dart';

// ---------- Clipboard format ----------

const _format = 'elseplane-canvas-clipboard';
final _formatMarker = RegExp(
  r'"format"\s*:\s*"elseplane-canvas-clipboard"',
);

const canvasClipboardVersion = 7;

const canvasImageFormats = <FileFormat, String>{
  Formats.png: 'png',
  Formats.jpeg: 'jpg',
  Formats.gif: 'gif',
  Formats.webp: 'webp',
};

// ---------- Text fields ----------

/// Puts pasted [text] in place of the selection, or at the end without one.
void pasteIntoField(TextEditingController controller, String text, {bool singleLine = false}) {
  final value = controller.value;
  final selection = value.selection.isValid ? value.selection : TextSelection.collapsed(offset: value.text.length);
  final inserted = singleLine ? text.replaceAll('\n', '') : text;
  controller.value = TextEditingValue(
    text: value.text.replaceRange(selection.start, selection.end, inserted),
    selection: TextSelection.collapsed(offset: selection.start + inserted.length),
  );
}

// ---------- Types ----------

const Map<FileFormat, String> canvasMediaFormats = {...canvasImageFormats, Formats.pdf: 'pdf'};

typedef MediaFile = ({Uint8List bytes, String extension, String? name});
typedef CanvasClipboardSnapshot = ({String? text, MediaFile? file});

// ---------- Clipboard reading ----------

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

// ---------- Element serialization ----------

String encodeCanvasClipboard(
  Iterable<CanvasElementData> elements, {
  required String sourceDirectory,
}) {
  validateAttachmentDirectory(sourceDirectory);
  return jsonEncode(<String, Object>{
    'format': _format,
    'version': canvasClipboardVersion,
    'sourceDirectory': sourceDirectory,
    'elements': elements.map((element) => element.toJson()).toList(),
  });
}

({List<CanvasElementData> elements, String sourceDirectory})? decodeCanvasClipboard(String text) {
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    if (_formatMarker.hasMatch(text)) {
      throw const FormatException('Malformed elseplane clipboard payload');
    }
    return null;
  }
  if (decoded is! Map || decoded['format'] != _format) return null;
  if (decoded.keys.any(
        (key) => !{'format', 'version', 'sourceDirectory', 'elements'}.contains(key),
      ) ||
      decoded['version'] != canvasClipboardVersion ||
      decoded['sourceDirectory'] is! String ||
      decoded['elements'] is! List) {
    throw const FormatException('Malformed elseplane clipboard payload');
  }
  final sourceDirectory = decoded['sourceDirectory'] as String;
  validateAttachmentDirectory(sourceDirectory);
  final elements = (decoded['elements'] as List).map(CanvasElementData.fromJson).toList();
  if (elements.isEmpty) {
    throw const FormatException('Clipboard elements must not be empty');
  }
  validateElementRelationships(elements);
  return (elements: elements, sourceDirectory: sourceDirectory);
}

// ---------- Private helpers ----------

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

// ---------- Canvas clipboard workflow ----------

/// Interprets clipboard values and commits accepted canvas edits.
/// Scoped to one editor lifetime.
class CanvasClipboard {
  CanvasClipboard({
    required this.session,
    required this.attachments,
    required this.enabled,
    required this.editing,
    required this.pressing,
    required this.pointerPosition,
    required this.scale,
    required this.screenToCanvas,
    required this.viewportSize,
    required this.boundsOf,
    required this.mediaWidth,
    required this.onError,
    String canvasDirectory = '',
    this.invalidateAttachments,
    this.readClipboard,
    this.writeClipboardText,
    ArrowGeometry Function(ArrowElementData)? resolveArrow,
    void Function(Iterable<String>)? removeElements,
  }) : _canvasDirectory = canvasDirectory,
       _resolveArrow = resolveArrow ?? ((arrow) => arrow.geometry),
       _removeElements = removeElements ?? session.remove {
    validateAttachmentDirectory(canvasDirectory);
  }
  final EditorSession session;
  final AttachmentStore attachments;
  final bool Function() enabled;
  final bool Function() editing;
  final bool Function() pressing;
  final Offset? Function() pointerPosition;
  final double Function() scale;
  final Offset Function(Offset) screenToCanvas;
  final Size Function() viewportSize;
  final Rect Function(CanvasElementData) boundsOf;
  final double mediaWidth;
  String _canvasDirectory;
  String get canvasDirectory => _canvasDirectory;
  set canvasDirectory(String value) {
    validateAttachmentDirectory(value);
    _canvasDirectory = value;
  }

  final void Function(String) onError;
  final void Function(Set<String>)? invalidateAttachments;
  final Future<CanvasClipboardSnapshot> Function()? readClipboard;
  final Future<void> Function(String)? writeClipboardText;
  final ArrowGeometry Function(ArrowElementData) _resolveArrow;
  final void Function(Iterable<String>) _removeElements;
  String? _lastPastedPayload;
  String? _cutPayload;
  Offset _pasteOffset = Offset.zero;
  (String, Offset?)? _pointerReference;

  MediaElementData newMedia(String url) => _newMediaData(url);
  Future<void> copy(ClipboardWriter? writer, {bool cut = false}) async {
    if (!enabled() || editing()) return;
    final ids = session.selectedIds;
    if (ids.isEmpty) return;
    final sourceDirectory = canvasDirectory;
    try {
      final selected = captureElements(session, ids, _resolveArrow);
      if (selected.isEmpty) return;
      final targetLifetimes = cut ? {for (final value in selected) value.id: session.elementLifetime(value.id)} : null;
      final payload = encodeCanvasClipboard(selected, sourceDirectory: sourceDirectory);
      final write = writeClipboardText;
      if (write != null) {
        await write(payload);
      } else {
        final clipboard = writer ?? SystemClipboard.instance;
        if (clipboard == null) throw StateError('Clipboard unavailable');
        final item = DataWriterItem()..add(Formats.plainText(payload));
        await clipboard.write([item]);
      }
      if (!session.isLive) return;
      _lastPastedPayload = null;
      _pasteOffset = Offset.zero;
      _cutPayload = cut ? payload : null;
      _pointerReference = (payload, pointerPosition());
      if (cut) {
        session.finishOperation();
        _removeElements([
          for (final entry in targetLifetimes!.entries)
            if (entry.value != null && identical(entry.value, session.elementLifetime(entry.key))) entry.key,
        ]);
        session.finishOperation();
      }
    } on Object {
      if (!session.isLive) return;
      onError(
        cut ? 'Could not cut canvas elements' : 'Could not copy canvas elements',
      );
    }
  }

  Future<void> paste(
    Future<ClipboardReader>? readerFuture, {
    Offset? position,
    TextElementData Function(String markdown)? newTextBlock,
    CodeElementData Function(String source, CodeLanguage language)? newCodeBlock,
  }) async {
    if (!enabled()) return;
    session.chooseTool(CanvasTool.select);
    final destinationDirectory = canvasDirectory;
    final pointer = this.pointerPosition();
    final scale = this.scale();
    final pointerPosition = pointer == null ? null : screenToCanvas(pointer);
    final pastePosition = position ?? pointerPosition ?? screenToCanvas(viewportSize().center(Offset.zero));
    try {
      final read = readClipboard;
      final clipboard = read != null
          ? await read()
          : await readCanvasClipboard(await (readerFuture ?? SystemClipboard.instance!.read()), pdf: true);
      if (!session.isLive) return;
      final text = clipboard.text;
      final decoded = text == null ? null : decodeCanvasClipboard(text);
      if (decoded == null) {
        FrameMemberData? block;
        if (clipboard.file case final file?) {
          block = await _importMedia(file, destinationDirectory, () => session.isLive);
        } else if (text case final source? when isCanvasLinkPasteCandidate(source)) {
          block = _newMediaData(source);
        } else if (text != null && text.trim().isNotEmpty) {
          final code = parseSingleFencedCodeBlock(text);
          block = code != null && newCodeBlock != null
              ? newCodeBlock(code.source, code.language)
              : newTextBlock?.call(text);
        }
        if (block != null && session.isLive) _insert([_centerAt(block, pastePosition)]);
        return;
      }
      final payload = text!;
      final elements = decoded.elements;

      await _copyAttachments(decoded, destinationDirectory);
      if (!session.isLive) return;

      final placeAtPointer = position != null || (pointer != null && (payload, pointer) != _pointerReference);
      final pasted = cloneElements(elements).elements;
      if (placeAtPointer) {
        final bounds = pasted.map(boundsOf).reduce((bounds, next) => bounds.expandToInclude(next));
        _pasteOffset = (position ?? pointerPosition!) - bounds.center;
      } else if (_lastPastedPayload != payload) {
        _pasteOffset = payload == _cutPayload ? Offset.zero : const Offset(24, 24) / scale;
      } else {
        _pasteOffset += const Offset(24, 24) / scale;
      }
      _lastPastedPayload = payload;
      _pointerReference = (payload, pointer);
      _insert([for (final value in pasted) moveElement(value, _pasteOffset)]);
    } on Object catch (error) {
      if (!session.isLive) return;
      onError(
        error is AttachmentTooLarge ? 'File exceeds $attachmentMaximumLabel' : 'Could not paste canvas elements',
      );
    }
  }

  Future<void> _copyAttachments(
    ({List<CanvasElementData> elements, String sourceDirectory}) clipboard,
    String destinationDirectory,
  ) async {
    if (clipboard.sourceDirectory == destinationDirectory) return;
    final pairs = <String, String>{
      for (final reference in canvasAttachmentPaths(clipboard.elements))
        resolveAttachmentPath(clipboard.sourceDirectory, reference): resolveAttachmentPath(
          destinationDirectory,
          reference,
        ),
    };
    final attempted = <String>{};
    late List<String> written;
    try {
      written = await copyAttachmentPaths(
        attachments,
        pairs,
        beforeWrite: attempted.add,
      );
    } on Object {
      if (attempted.isNotEmpty) invalidateAttachments?.call(Set.unmodifiable(attempted));
      rethrow;
    }
    if (written.isNotEmpty) invalidateAttachments?.call(written.toSet());
  }

  Future<MediaElementData?> _importMedia(MediaFile file, String directory, bool Function() isLive) async {
    if (file.extension == 'pdf') {
      final reference = await importCanvasPdf(file.bytes, attachments, canvasDirectory: directory, isLive: isLive);
      if (reference == null) return null;
      return _newMediaData(reference).copyWith(width: pdfDefaultSize.width, pdf: newPdfView(file.name ?? ''));
    }
    final imported = await importCanvasImage(
      file.bytes,
      file.extension,
      attachments,
      canvasDirectory: directory,
      isLive: isLive,
    );
    if (imported == null) return null;
    return _newMediaData(imported.reference, aspectRatio: imported.size.aspectRatio);
  }

  Future<void> dropMedia(
    Iterable<Future<MediaFile?> Function()> readers,
    Offset position, {
    required bool Function() attached,
  }) async {
    if (!enabled()) return;
    session.chooseTool(CanvasTool.select);
    final directory = canvasDirectory;
    final step = const Offset(24, 24) / scale();
    final placed = <MediaElementData>[];
    bool live() => session.isLive && attached();
    var failed = false;
    var tooLarge = false;
    for (final read in readers) {
      if (!live()) break;
      try {
        final file = await read();
        if (!live()) break;
        if (file == null) {
          failed = true;
          continue;
        }
        final media = await _importMedia(file, directory, live);
        if (media == null) break;
        placed.add(media);
      } on AttachmentTooLarge {
        tooLarge = true;
      } on Object {
        failed = true;
      }
    }
    if (!live()) {
      for (final file in placed) {
        try {
          await attachments.delete(resolveAttachmentPath(directory, file.url));
        } on Object {
          // Continue cleaning up the rest of the unpublished batch.
        }
      }
      return;
    }
    if (placed.isNotEmpty) {
      _insert([for (final (i, media) in placed.indexed) _centerAt(media, position + step * i.toDouble())]);
    }
    if (tooLarge) {
      onError('Some files could not be added. The limit is $attachmentMaximumLabel per file.');
    } else if (failed) {
      onError('Some files could not be added');
    }
  }

  MediaElementData _newMediaData(String url, {double? aspectRatio}) => MediaElementData(
    id: const Uuid().v4(),
    position: Offset.zero,
    width: mediaWidth,
    url: url,
    aspectRatio: aspectRatio,
  );

  /// Centers a new block with its title at [position]. The center of its body decides the frame.
  CanvasElementData _centerAt(FrameMemberData value, Offset position) {
    final delta = position - boundsOf(value).center;
    final titledBody = switch (value) {
      CodeElementData(:final position, :final size) => position & size,
      MediaElementData(:final position, :final width, pdf: final pdf?) => position & Size(width, pdf.height),
      _ => null,
    };
    final bodyCenter = titledBody == null ? position : titledBody.center + delta;
    return moveElement(value.copyWith(frameId: session.frameAt(bodyCenter)), delta);
  }

  /// Selects the result only when the canvas stayed idle in Select.
  void _insert(List<CanvasElementData> values) {
    final select =
        session.tool == CanvasTool.select && session.editing == null && session.selectedIds.isEmpty && !pressing();
    session.insert(values, result: select ? Selection(topLevelIds(values)) : null);
  }
}
