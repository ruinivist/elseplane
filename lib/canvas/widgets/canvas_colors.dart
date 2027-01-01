// Turns saved canvas colors into the colors people see in the current theme.
// Used by every element view, drawing preview and color picker.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/widgets.dart';

// ---------- Presentation ----------

extension CanvasPresetPresentation on CanvasPreset {
  String get label => switch (this) {
    CanvasPreset.standard => 'Default',
    CanvasPreset.gray => 'Gray',
    CanvasPreset.red => 'Red',
    CanvasPreset.orange => 'Orange',
    CanvasPreset.yellow => 'Yellow',
    CanvasPreset.green => 'Green',
    CanvasPreset.blue => 'Blue',
    CanvasPreset.purple => 'Purple',
    CanvasPreset.pink => 'Pink',
  };

  Color resolve(BColors colors) => switch (this) {
    CanvasPreset.standard => colors.strong,
    CanvasPreset.gray => colors.canvasPalette.gray,
    CanvasPreset.red => colors.canvasPalette.red,
    CanvasPreset.orange => colors.canvasPalette.orange,
    CanvasPreset.yellow => colors.canvasPalette.yellow,
    CanvasPreset.green => colors.canvasPalette.green,
    CanvasPreset.blue => colors.canvasPalette.blue,
    CanvasPreset.purple => colors.canvasPalette.purple,
    CanvasPreset.pink => colors.canvasPalette.pink,
  };
}

extension CanvasColorPresentation on CanvasColor {
  /// Call this while building or painting, so a theme change always reaches the result.
  Color resolve(BColors colors) => switch (this) {
    PresetColor(:final preset) => preset.resolve(colors),
    ExactColor(:final color) => color,
  };
}

// ---------- Shape labels ----------

/// The color of a shape's label. A [label] color the user picked always wins.
/// Otherwise the label follows the [outline], unless that is hard to read on the [fill] as seen on the canvas.
CanvasColor shapeLabelColor(
  BColors colors, {
  required CanvasColor? label,
  required CanvasColor outline,
  required CanvasColor? fill,
}) {
  if (label != null) return label;
  final fillColor = fill?.resolve(colors);
  if (fillColor == null || fillColor.a == 0) return outline;
  final background = Color.alphaBlend(fillColor, colors.canvas);
  final text = Color.alphaBlend(outline.resolve(colors), background);
  return contrastRatio(text, background) < 4.5 ? ExactColor.of(readableOn(background)) : outline;
}
