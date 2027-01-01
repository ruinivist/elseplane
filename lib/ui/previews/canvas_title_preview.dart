// Previews the canvas title and its hover-revealed breadcrumb path.
// Used by Flutter widget previews to show the title without a page.

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:elseplane/ui/previews/theme_preview.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

// ---------- Preview ----------

@Preview(
  name: 'CanvasTitle',
  size: Size(640, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget canvasTitlePreview() => Builder(
  builder: (context) => ColoredBox(
    color: BTheme.of(context).colors.canvas,
    child: const Center(
      child: CanvasTitle(path: ['Notes', 'Projects', 'Brainstorm']),
    ),
  ),
);
