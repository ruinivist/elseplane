// Checks that canvases of released versions open and keep their form.

import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stored_data.dart';

void main() {
  final canvas = jsonDecode(storedCanvas) as Map<String, dynamic>;

  test('a stored canvas opens and is written back unchanged', () async {
    await checkStoredData(() => expect(CanvasDocument.fromJson(canvas).toJson(), canvas));
  });

  void testNames(List<Enum> values, String stored, Object? Function(String name) rewrite) {
    test('${values.first.runtimeType} keeps its stored names', () async {
      final names = stored.split(' ');
      await checkStoredData(() {
        expect([for (final name in names) rewrite(name)], names);
      });
      expect(values, hasLength(names.length), reason: 'List the stored name of every value in this test.');
    });
  }

  Object? inElement(String type, String key, String name) {
    final element = (canvas['elements'] as List<dynamic>).cast<Map<String, dynamic>>().firstWhere(
      (element) => element['type'] == type,
    );
    return CanvasElementData.fromJson({...element, key: name}).toJson()[key];
  }

  testNames(
    ShapeKind.values,
    'rectangle roundedRectangle ellipse diamond triangle hexagon',
    (name) => inElement('shape', 'kind', name),
  );
  testNames(
    CanvasPreset.values,
    'default gray red orange yellow green blue purple pink',
    (name) => inElement('frame', 'color', name),
  );
  testNames(ArrowStrokeStyle.values, 'solid dashed', (name) => inElement('arrow', 'strokeStyle', name));
  testNames(
    ArrowAnchorSide.values,
    'top right bottom left',
    (name) => ArrowAttachment.fromJson({'targetId': 'text', 'side': name}).toJson()['side'],
  );
  testNames(
    BlockBackgroundKind.values,
    'transparent card glass',
    (name) => inElement('code', 'background', name),
  );
  testNames(
    CodeLanguage.values,
    'python typescript javascript java csharp cpp c go rust sql bash kotlin swift php ruby dart html css json yaml '
    'markdown plainText',
    (name) => inElement('code', 'language', name),
  );
  testNames(
    CanvasBackgroundKind.values,
    'dotGrid plain',
    (name) => CanvasDocument.fromJson({...canvas, 'background': name}).toJson()['background'],
  );
}
