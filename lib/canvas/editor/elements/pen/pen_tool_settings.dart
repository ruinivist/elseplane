// Renders options for new and existing pen strokes.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_color_control.dart';
import 'package:elseplane/canvas/editor/widgets/stroke_width_control.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/discrete_slider.dart';
import 'package:flutter/widgets.dart';

class PenToolSettings extends StatelessWidget {
  const PenToolSettings({
    required this.color,
    required this.width,
    required this.streamline,
    required this.onColorChanged,
    required this.onWidthChanged,
    required this.onStreamlineChanged,
    super.key,
  });

  final CanvasColor color;
  final double width;

  /// Null for an existing stroke, which has no smoothing option.
  final double? streamline;
  final ValueChanged<CanvasColor> onColorChanged;
  final ValueChanged<double> onWidthChanged;
  final ValueChanged<double> onStreamlineChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    spacing: BSpacing.panel,
    children: [
      ToolSetting(
        'Color',
        child: CanvasColorControl(
          key: const ValueKey('pen-color'),
          color: color,
          onChanged: onColorChanged,
        ),
      ),
      StrokeWidthControl(width: width, normalWidth: normalPenWidth, onChanged: onWidthChanged),
      if (streamline case final streamline?)
        ToolSetting(
          'Smoothing',
          child: DiscreteSlider(
            key: const ValueKey('pen-smoothing-slider'),
            value: streamline,
            min: penStreamlineMinimum,
            max: penStreamlineMaximum,
            stepSize: 0.25,
            onChanged: onStreamlineChanged,
          ),
        ),
    ],
  );
}
