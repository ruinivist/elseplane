// Offers the canvas presets and custom colors for one saved color.
// Used by every element option that has a color.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/widgets/canvas_colors.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/color_picker.dart';
import 'package:flutter/widgets.dart';

class CanvasColorControl extends StatelessWidget {
  const CanvasColorControl({
    required this.color,
    required this.onChanged,
    required Key super.key,
  });

  /// Null marks no preset, and starts a custom color from the default one.
  final CanvasColor? color;
  final ValueChanged<CanvasColor> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = BTheme.of(context).colors;
    return ColorControl<CanvasPreset>(
      id: key!,
      presets: [
        for (final preset in CanvasPreset.values) (value: preset, label: preset.label, color: preset.resolve(colors)),
      ],
      selected: switch (color) {
        PresetColor(:final preset) => preset,
        ExactColor() || null => null,
      },
      color: (color ?? defaultCanvasColor).resolve(colors),
      onPresetChanged: (preset) => onChanged(PresetColor(preset)),
      onCustomChanged: (color) => onChanged(ExactColor.of(color)),
    );
  }
}
