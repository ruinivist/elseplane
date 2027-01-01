import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/widgets/canvas_colors.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/widgets.dart';

class FramePreview extends StatelessWidget {
  const FramePreview(this.body, this.viewport, {super.key});
  final Rect body;
  final CanvasViewport viewport;
  @override
  Widget build(BuildContext context) => Positioned.fromRect(
    rect: Rect.fromPoints(
      (body.topLeft - viewport.offset) * viewport.scale,
      (body.bottomRight - viewport.offset) * viewport.scale,
    ),
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: defaultCanvasColor.resolve(BTheme.of(context).colors))),
      ),
    ),
  );
}
