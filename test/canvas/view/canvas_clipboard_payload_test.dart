// Verifies the clipboard text of copied canvas elements.

import 'dart:convert';
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/view/canvas_clipboard_payload.dart';
import 'package:flutter_test/flutter_test.dart';

import '../frame_fixture.dart';

void main() {
  test('clipboard round-trips every element type, Auto setting and raw media source', () {
    final elements = [
      ...framedDocument.elements,
      CodeElementData(
        id: 'code',
        position: const Offset(40, 50),
        size: const Size(280, 240),
        language: CodeLanguage.dart,
        source: 'void main() {}',
        title: 'main.dart',
        showLineNumbers: true,
        background: BlockBackgroundKind.glass,
        autoArrange: false,
      ),
      PenElementData(
        id: 'pen',
        position: const Offset(70, 80),
        color: const ExactColor(0xff000000),
        width: 1,
        points: const [PenPointData(Offset.zero, pressure: 0)],
      ),
      ShapeElementData(
        id: 'shape',
        kind: ShapeKind.diamond,
        position: const Offset(30, 40),
        size: const Size(120, 80),
        strokeColor: const ExactColor(0xffdc3f3f),
        fillColor: const ExactColor(0xffffc936),
        strokeWidth: 4,
        text: 'Canvas label — 雪',
        labelFontSize: 24,
        labelFontFamily: 'Unavailable Family',
        labelColor: const ExactColor(0x80ff0000),
      ),
      for (final (index, url) in [
        '  example.com/article?x=1  ',
        'javascript:alert(1)',
        'https:///missing-host',
      ].indexed)
        MediaElementData(id: 'media-$index', position: Offset.zero, width: 480, url: url),
    ];
    final restored = decodeCanvasClipboard(encodeCanvasClipboard(elements))!;
    expect(restored, elements);
  });

  test('clipboard ignores ordinary text and rejects a truncated payload', () {
    final payload = encodeCanvasClipboard(framedDocument.elements);
    expect(decodeCanvasClipboard('ordinary clipboard text'), isNull);
    expect(() => decodeCanvasClipboard(payload.substring(0, payload.length - 1)), throwsFormatException);
  });

  for (final (defect, message, change) in <(String, String, void Function(Map<String, Object?>))>[
    ('the previous version', 'Malformed', (json) => json['version'] = canvasClipboardVersion - 1),
    ('an unknown key', 'Malformed', (json) => json['extra'] = true),
    ('no elements', 'must not be empty', (json) => json['elements'] = <Object>[]),
  ]) {
    test('clipboard rejects a payload with $defect', () {
      final payload = encodeCanvasClipboard(framedDocument.elements);
      final json = jsonDecode(payload) as Map<String, Object?>;
      change(json);
      expect(
        () => decodeCanvasClipboard(jsonEncode(json)),
        throwsA(isA<FormatException>().having((error) => error.message, 'message', contains(message))),
      );
    });
  }
}
