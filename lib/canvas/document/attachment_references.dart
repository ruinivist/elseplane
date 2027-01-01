// Finds and renames the local attachments that a document uses.
// Used by clipboard selections and document transfer flows.

import 'package:elseplane/attachments/attachment_reference.dart' show isCanvasAttachmentReference, isImageReference;
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:flutter_markdown_plus/latex.dart';
import 'package:markdown/markdown.dart' as md;

Set<String> canvasAttachmentPaths(Iterable<CanvasElementData> elements) {
  final paths = <String>{};
  for (final element in elements) {
    switch (element) {
      case TextElementData(markdown: final source) || ShapeElementData(text: final source):
        paths.addAll(_imageSources(source).where(isImageReference));
      case MediaElementData(:final url):
        final path = url.trim();
        if (isCanvasAttachmentReference(path)) paths.add(path);
      case CodeElementData() || FrameElementData() || PenElementData() || ArrowElementData():
        break;
    }
  }
  return Set.unmodifiable(paths);
}

/// Returns [document] with the attachment [from] replaced by [to] wherever it is shown.
/// Code, links and plain text that mention the name stay as they are.
CanvasDocument renameAttachment(CanvasDocument document, {required String from, required String to}) {
  final elements = [
    for (final element in document.elements)
      switch (element) {
        TextElementData(:final markdown) when markdown.contains(from) => element.copyWith(
          markdown: _renameImages(markdown, from, to),
        ),
        ShapeElementData(:final text) when text.contains(from) => element.copyWith(text: _renameImages(text, from, to)),
        // A new url alone would reset the rest.
        MediaElementData(:final url, :final width, :final pdf, :final aspectRatio) when url.trim() == from =>
          element.copyWith(url: url.replaceFirst(from, to), width: width, pdf: pdf, aspectRatio: aspectRatio),
        TextElementData() ||
        ShapeElementData() ||
        MediaElementData() ||
        CodeElementData() ||
        FrameElementData() ||
        PenElementData() ||
        ArrowElementData() => element,
      },
  ];
  final expected = canvasAttachmentPaths(document.elements).map((path) => path == from ? to : path).toSet();
  final renamed = canvasAttachmentPaths(elements);
  if (renamed.length != expected.length || !renamed.containsAll(expected)) {
    throw FormatException('Could not rename attachment: $from');
  }
  return document.copyWith(elements: elements);
}

/// The parser gives no positions, so this tries each mention and keeps the change if one image fewer shows [from].
String _renameImages(String source, String from, String to) {
  int uses(String source) => _imageSources(source).where((path) => path == from).length;

  var result = source;
  var left = uses(source);
  for (var at = source.indexOf(from); left > 0 && at >= 0; at = result.indexOf(from, at + 1)) {
    final renamed = result.replaceRange(at, at + from.length, to);
    final leftAfter = uses(renamed);
    if (leftAfter < left) {
      result = renamed;
      left = leftAfter;
    }
  }
  return result;
}

Iterable<String> _imageSources(String source) => _markdownImages(source).map((image) => image.attributes['src']!);

Iterable<md.Element> _markdownImages(String source) => _imageNodes(
  md.Document(
    extensionSet: md.ExtensionSet(
      [...md.ExtensionSet.gitHubFlavored.blockSyntaxes, const LatexBlockSyntax()],
      [...md.ExtensionSet.gitHubFlavored.inlineSyntaxes, LatexInlineSyntax()],
    ),
    encodeHtml: false,
  ).parse(source),
);

Iterable<md.Element> _imageNodes(List<md.Node> nodes) sync* {
  for (final node in nodes.whereType<md.Element>()) {
    if (node.tag == 'img') yield node;
    if (node.children != null) yield* _imageNodes(node.children!);
  }
}
