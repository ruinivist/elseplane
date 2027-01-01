import 'dart:ui';

import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:flutter_test/flutter_test.dart';

const _pdf = 'attachments/123e4567-e89b-42d3-a456-426614174002.pdf';
const _path0 = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
const _path1 = 'attachments/123e4567-e89b-42d3-a456-426614174001.webp';

const _path2 = 'attachments/123e4567-e89b-42d3-a456-426614174003.png';

void main() {
  test('discovers references from any element iterable with existing Markdown semantics', () {
    final elements = [
      TextElementData(
        id: 'text',
        position: Offset.zero,
        size: const Size(420, 120),
        markdown:
            '''
![inline]($_path0)
![excluded]($_pdf)

```markdown
![ignored]($_path1)
```
''',
        style: const TextNodeStyle(fontFamily: 'Inter', color: ExactColor(0xff201c1a)),
      ),
      ShapeElementData(
        id: 'shape',
        kind: ShapeKind.rectangle,
        position: Offset.zero,
        size: const Size(200, 100),
        strokeColor: const ExactColor(0xff201c1a),
        fillColor: null,
        strokeWidth: 2,
        text: '![inline]($_path2) `![ignored]($_path1)`',
      ),
      MediaElementData(id: 'document', position: Offset.zero, width: 480, url: _pdf, pdf: newPdfView('Book.pdf')),
      MediaElementData(id: 'media', position: Offset.zero, width: 240, url: '  $_path1  '),
    ];

    expect(canvasAttachmentPaths(elements), {_path0, _path1, _path2, _pdf});
    expect(canvasAttachmentPaths(elements.take(2)), {_path0, _path2});
  });
}
