// Shares color and width controls between pen, arrow and shape settings.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_color_control.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/discrete_slider.dart';
import 'package:flutter/widgets.dart';

class StrokeSettings extends StatelessWidget {
  const StrokeSettings({
    required this.color,
    required this.width,
    required this.normalWidth,
    required this.colorPickerExpanded,
    required this.onColorChanged,
    required this.onColorPickerExpandedChanged,
    required this.onWidthChanged,
    super.key,
  });

  final CanvasColor color;
  final double width;
  final double normalWidth;
  final bool colorPickerExpanded;
  final ValueChanged<CanvasColor> onColorChanged;
  final ValueChanged<bool> onColorPickerExpandedChanged;
  final ValueChanged<double> onWidthChanged;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Color', style: theme.typo.label),
        const SizedBox(height: 6),
        CanvasColorControl(
          color: color,
          expanded: colorPickerExpanded,
          onChanged: onColorChanged,
          onExpandedChanged: onColorPickerExpandedChanged,
        ),
        const SizedBox(height: 10),
        StrokeWidthControl(width: width, normalWidth: normalWidth, onChanged: onWidthChanged),
      ],
    );
  }
}

/// Shows a thickness as a whole number from 1 to 20, where 10 is [normalWidth].
class StrokeWidthControl extends StatelessWidget {
  const StrokeWidthControl({required this.width, required this.normalWidth, required this.onChanged, super.key});

  final double width;
  final double normalWidth;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('Width', style: BTheme.of(context).typo.label),
      DiscreteSlider(
        key: const ValueKey('stroke-width-slider'),
        value: (width * 10 / normalWidth).roundToDouble().clamp(1, 20),
        min: 1,
        max: 20,
        stepSize: 1,
        onChanged: (value) => onChanged(value.round() * normalWidth / 10),
      ),
    ],
  );
}
