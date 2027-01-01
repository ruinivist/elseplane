// Builds the Text, Code and media elements that tools, pastes and drops add.
// Used by EditorSession and the canvas clipboard.

import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:uuid/uuid.dart';

TextElementData newText({
  required String fontFamily,
  Offset position = Offset.zero,
  String markdown = '',
  BlockBackgroundKind background = BlockBackgroundKind.glass,
}) => TextElementData(
  id: const Uuid().v4(),
  position: position,
  size: textNodeDefaultSize,
  markdown: markdown,
  style: TextNodeStyle(fontFamily: fontFamily, color: defaultCanvasColor, background: background),
);

/// Fits the block into a view of [viewSize] pixels at [scale], down to its minimum size.
CodeElementData newCode({
  required Size viewSize,
  required double scale,
  Offset position = Offset.zero,
  String source = '',
  CodeLanguage language = CodeLanguage.plainText,
}) => CodeElementData(
  id: const Uuid().v4(),
  position: position,
  size: Size(
    math.max(codeBlockMinimumSize.width, math.min(codeBlockDefaultSize.width, (viewSize.width - 32) / scale)),
    math.max(codeBlockMinimumSize.height, math.min(codeBlockDefaultSize.height, (viewSize.height - 32) / scale)),
  ),
  language: language,
  source: source,
  title: '',
  showLineNumbers: true,
  background: BlockBackgroundKind.glass,
);

MediaElementData newMedia({Offset position = Offset.zero, String url = '', double? aspectRatio}) => MediaElementData(
  id: const Uuid().v4(),
  position: position,
  width: mediaNodeDefaultWidth,
  url: url,
  aspectRatio: aspectRatio,
);
