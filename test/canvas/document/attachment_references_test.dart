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

  test('renames an attachment only where it is shown', () {
    String source(String shown) =>
        '''
![first]($shown) ![sized]($shown "title") ![by name][ref] $_path0
![other]($_path2) ![longer](${_path0}x) ![nested](old/$_path0) [link]($_path0) `![code]($_path0)`

```markdown
![fenced]($_path0)
```

[ref]: $shown
''';
    final code = CodeElementData(
      id: 'code',
      position: Offset.zero,
      size: const Size(400, 300),
      source: '![a]($_path0)',
      language: CodeLanguage.markdown,
      title: 'Example',
      showLineNumbers: false,
    );
    final unused = _text('unused', 'See $_path0');
    final document = _document([
      _text('text', source(_path0)),
      _shape('![label]($_path0) $_path0'),
      MediaElementData(id: 'media', position: Offset.zero, width: 240, url: ' $_path0 ', aspectRatio: 1.5),
      code,
      unused,
    ]);

    final renamed = renameAttachment(document, from: _path0, to: _path1);

    expect(renamed.elements, [
      _text('text', source(_path1)),
      _shape('![label]($_path1) $_path0'),
      MediaElementData(id: 'media', position: Offset.zero, width: 240, url: ' $_path1 ', aspectRatio: 1.5),
      code,
      unused,
    ]);
  });

  test('renames a PDF without losing its size, title or reading position', () {
    const renamedPdf = 'attachments/123e4567-e89b-42d3-a456-426614174009.pdf';
    const pdf = (height: 300.0, title: 'Book', position: (page: 4, offset: 0.25, zoom: 1.5));
    MediaElementData media(String url) =>
        MediaElementData(id: 'pdf', position: Offset.zero, width: 333, url: url, pdf: pdf);

    final renamed = renameAttachment(_document([media(_pdf)]), from: _pdf, to: renamedPdf);

    expect(renamed.elements, [media(renamedPdf)]);
  });

  test('refuses a rename that would leave the old name in use', () {
    // Markdown reads the escaped slash as a plain one.
    final document = _document([_text('text', '![a]($_path0) ![b](${_path0.replaceFirst('/', r'\/')})')]);
    expect(canvasAttachmentPaths(document.elements), {_path0});
    expect(() => renameAttachment(document, from: _path0, to: _path1), throwsFormatException);
  });
}

CanvasDocument _document(List<CanvasElementData> elements) =>
    CanvasDocument(background: CanvasBackgroundKind.values.first, elements: elements);

TextElementData _text(String id, String markdown) => TextElementData(
  id: id,
  position: Offset.zero,
  size: const Size(420, 120),
  markdown: markdown,
  style: const TextNodeStyle(fontFamily: 'Inter'),
);

ShapeElementData _shape(String text) => ShapeElementData(
  id: 'shape',
  kind: ShapeKind.rectangle,
  position: Offset.zero,
  size: const Size(200, 100),
  strokeColor: const ExactColor(0xff201c1a),
  fillColor: null,
  strokeWidth: 2,
  text: text,
);
