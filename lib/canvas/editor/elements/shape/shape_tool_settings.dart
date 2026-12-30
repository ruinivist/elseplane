// Renders options for new and existing shapes.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_kind.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_color_control.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_font_controls.dart';
import 'package:elseplane/canvas/editor/widgets/stroke_width_control.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class ShapeToolSettings extends StatelessWidget {
  const ShapeToolSettings({
    required this.kind,
    required this.strokeColor,
    required this.fillColor,
    required this.strokeWidth,
    required this.onKindChanged,
    required this.onStrokeColorChanged,
    required this.onFillColorChanged,
    required this.onStrokeWidthChanged,
    this.labelOptions,
    super.key,
  });

  final ShapeKind kind;
  final CanvasColor strokeColor;
  final CanvasColor? fillColor;
  final double strokeWidth;
  final ValueChanged<ShapeKind> onKindChanged;
  final ValueChanged<CanvasColor> onStrokeColorChanged;
  final ValueChanged<CanvasColor?> onFillColorChanged;
  final ValueChanged<double> onStrokeWidthChanged;
  final Widget? labelOptions;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: BSpacing.panel,
      children: [
        ToolSetting(
          'Shape',
          child: Wrap(
            children: [
              for (final option in ShapeKind.values)
                Tooltip(
                  message: option.label,
                  child: ToolbarButton(
                    key: ValueKey('shape-option-${option.name}'),
                    selected: option == kind,
                    onPressed: () => onKindChanged(option),
                    child: Icon(
                      option.icon,
                      semanticLabel: option.label,
                    ),
                  ),
                ),
            ],
          ),
        ),
        ToolSetting(
          'Outline',
          child: CanvasColorControl(
            key: const ValueKey('shape-outline-color'),
            color: strokeColor,
            onChanged: onStrokeColorChanged,
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: BSpacing.tight,
          children: [
            Row(
              children: [
                Expanded(child: Text('Fill', style: theme.typo.label)),
                Semantics(
                  selected: fillColor == null,
                  child: IconButton(
                    key: const ValueKey('shape-fill-none'),
                    tooltip: 'No fill',
                    style: controlStyle(theme, current: fillColor == null, marker: ControlMarker.ring).merge(
                      BSizes.compactIconButtonStyle,
                    ),
                    onPressed: () => onFillColorChanged(null),
                    icon: const Icon(LucideIcons.ban),
                  ),
                ),
              ],
            ),
            CanvasColorControl(
              key: const ValueKey('shape-fill-color'),
              color: fillColor,
              onChanged: onFillColorChanged,
            ),
          ],
        ),
        StrokeWidthControl(width: strokeWidth, normalWidth: normalStrokeWidth, onChanged: onStrokeWidthChanged),
        ?labelOptions,
      ],
    );
  }
}

/// Presents label typography while the shape has visible text.
class ShapeLabelSettings extends StatelessWidget {
  const ShapeLabelSettings({
    required this.fontSize,
    required this.color,
    required this.fontSelect,
    required this.onFontSizeChanged,
    required this.onColorChanged,
    required this.onUseOutlineColor,
    super.key,
  });

  final double fontSize;
  final CanvasColor color;

  /// The [CanvasFontSelect] of the label, which applies a font only after loading it.
  final Widget fontSelect;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<CanvasColor> onColorChanged;

  /// Null while the label already follows the outline color.
  final VoidCallback? onUseOutlineColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: BSpacing.panel,
      children: [
        ToolSetting('Font', child: fontSelect),
        ToolSetting(
          'Font size',
          child: CanvasFontSizeSelect(
            key: const ValueKey('shape-label-size-select'),
            value: fontSize,
            onChanged: onFontSizeChanged,
          ),
        ),
        ToolSetting(
          'Text color',
          child: CanvasColorControl(
            key: const ValueKey('shape-label-color'),
            color: color,
            onChanged: onColorChanged,
          ),
        ),
        if (onUseOutlineColor != null) TextButton(onPressed: onUseOutlineColor, child: const Text('Use outline color')),
      ],
    );
  }
}
