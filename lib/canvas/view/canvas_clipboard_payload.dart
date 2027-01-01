// Turns copied canvas elements into clipboard text and back.
// Used by CanvasClipboard for copy, cut and paste.

import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';

const _format = 'elseplane-canvas-clipboard';
final _formatMarker = RegExp(
  r'"format"\s*:\s*"elseplane-canvas-clipboard"',
);

const canvasClipboardVersion = 8;

String encodeCanvasClipboard(Iterable<CanvasElementData> elements) => jsonEncode(<String, Object>{
  'format': _format,
  'version': canvasClipboardVersion,
  'elements': elements.map((element) => element.toJson()).toList(),
});

List<CanvasElementData>? decodeCanvasClipboard(String text) {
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
        (key) => !{'format', 'version', 'elements'}.contains(key),
      ) ||
      decoded['version'] != canvasClipboardVersion ||
      decoded['elements'] is! List) {
    throw const FormatException('Malformed elseplane clipboard payload');
  }
  final elements = (decoded['elements'] as List).map(CanvasElementData.fromJson).toList();
  if (elements.isEmpty) {
    throw const FormatException('Clipboard elements must not be empty');
  }
  validateElementRelationships(elements);
  return elements;
}
