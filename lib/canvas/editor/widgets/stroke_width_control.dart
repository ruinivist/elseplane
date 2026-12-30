// Shares the width control between pen, arrow and shape settings.

import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/ui/common/discrete_slider.dart';
import 'package:flutter/widgets.dart';

/// Shows a thickness as a whole number from 1 to 20, where 10 is [normalWidth].
class StrokeWidthControl extends StatelessWidget {
  const StrokeWidthControl({required this.width, required this.normalWidth, required this.onChanged, super.key});

  final double width;
  final double normalWidth;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => ToolSetting(
    'Width',
    child: DiscreteSlider(
      key: const ValueKey('stroke-width-slider'),
      value: (width * 10 / normalWidth).roundToDouble().clamp(1, 20),
      min: 1,
      max: 20,
      stepSize: 1,
      onChanged: (value) => onChanged(value.round() * normalWidth / 10),
    ),
  );
}
