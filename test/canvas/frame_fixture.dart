import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';

final framedDocument = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  viewport: (offset: const Offset(10, -30), scale: 1.5),
  elements: [
    const FrameElementData(
      id: 'frame',
      name: '地図',
      position: Offset.zero,
      size: Size(600, 500),
      color: ExactColor(0xffabcdef),
      locked: true,
    ),
    TextElementData(
      id: 'title',
      position: const Offset(30, 50),
      size: const Size(200, 120),
      markdown: '# Title',
      style: const TextNodeStyle(fontFamily: 'Inter'),
      frameId: 'frame',
      autoFrame: false,
    ),
    MediaElementData(
      id: 'link',
      position: const Offset(260, 50),
      width: 240,
      url: 'https://example.com',
      frameId: 'frame',
      locked: true,
    ),
    ArrowElementData(
      id: 'arrow',
      start: const Offset(230, 110),
      end: const Offset(260, 70),
      controls: const [Offset(245, 100)],
      color: const ExactColor(0xffabcdef),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
      frameId: 'frame',
      startAttachment: const ArrowAttachment(targetId: 'title', side: ArrowAnchorSide.right),
      endAttachment: const ArrowAttachment(targetId: 'link', side: ArrowAnchorSide.left),
    ),
  ],
  outline: [
    CanvasOutlineNode(
      elementId: 'frame',
      children: [CanvasOutlineNode(elementId: 'title')],
    ),
  ],
);
