// Renders options for new and existing arrows.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_stroke_style_icon.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_color_control.dart';
import 'package:elseplane/canvas/editor/widgets/stroke_width_control.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class ArrowToolSettings extends StatelessWidget {
  const ArrowToolSettings({
    required this.color,
    required this.strokeStyle,
    required this.strokeWidth,
    required this.onColorChanged,
    required this.onStrokeStyleChanged,
    required this.onStrokeWidthChanged,
    super.key,
  });

  final CanvasColor color;
  final ArrowStrokeStyle strokeStyle;
  final double strokeWidth;
  final ValueChanged<CanvasColor> onColorChanged;
  final ValueChanged<ArrowStrokeStyle> onStrokeStyleChanged;
  final ValueChanged<double> onStrokeWidthChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: BSpacing.panel,
      children: [
        ToolSetting(
          'Style',
          child: Wrap(
            children: [
              for (final option in ArrowStrokeStyle.values)
                Tooltip(
                  message: option == ArrowStrokeStyle.solid ? 'Solid' : 'Dashed',
                  child: ToolbarButton(
                    key: ValueKey('arrow-style-${option.name}'),
                    selected: option == strokeStyle,
                    onPressed: () => onStrokeStyleChanged(option),
                    child: ArrowStrokeStyleIcon(style: option),
                  ),
                ),
            ],
          ),
        ),
        ToolSetting(
          'Color',
          child: CanvasColorControl(
            key: const ValueKey('arrow-color'),
            color: color,
            onChanged: onColorChanged,
          ),
        ),
        StrokeWidthControl(width: strokeWidth, normalWidth: normalStrokeWidth, onChanged: onStrokeWidthChanged),
      ],
    );
  }
}
