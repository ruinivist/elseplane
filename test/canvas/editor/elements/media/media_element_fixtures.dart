import 'package:elseplane/canvas/document/canvas_document.dart';

const unusableMediaSource = 'https:///missing-host';

CanvasDocument mediaDocument([MediaElementData? media]) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [?media],
);
