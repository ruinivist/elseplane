// Sizes media blocks from their saved values.
// Used by the canvas layout and media rendering.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/document/media_link.dart';
import 'package:elseplane/canvas/document/media_source.dart';

const mediaUrlPanelMinimumWidth = 480.0;
const mediaUrlPanelCanvasHeight = 48.0;

/// Unmeasured images use a 4:3 box. A block without usable media shows its link field,
/// whose height depends on the text size.
Size mediaBlockSize(MediaElementData data, {double urlPanelHeight = mediaUrlPanelCanvasHeight}) => data.pdf != null
    ? Size(data.width, data.pdf!.height)
    : isLinkMediaSource(data.url)
    ? mediaLinkCardSize(data.url, data.width)
    : isImageMediaSource(data.url)
    ? Size(data.width, data.width / (data.aspectRatio ?? 4 / 3))
    : Size(mediaUrlPanelMinimumWidth, urlPanelHeight);

Size mediaLinkCardSize(String url, double width) => Size(
  width,
  width * (recognizeMediaLink(url) == null ? 80 / 480 : 3 / 4),
);
