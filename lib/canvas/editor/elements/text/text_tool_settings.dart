// Renders the settings panel for the canvas text tool.
// Used by the editor's tool-options overlay for the Text being edited or selected.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_color_control.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_font_controls.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Settings ----------

/// Presents typography, color, background and outline controls for the Text being edited or selected.
/// Used by the canvas tool-options overlay during text editing.
class TextToolSettings extends StatelessWidget {
  const TextToolSettings({
    required this.style,
    required this.inOutline,
    required this.fontSelect,
    required this.onFontSizeChanged,
    required this.onColorChanged,
    required this.onBackgroundChanged,
    required this.onOutline,
    super.key,
  });

  final TextNodeStyle style;
  final bool inOutline;

  /// The [CanvasFontSelect] of the element, which applies a font only after loading it.
  final Widget fontSelect;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<CanvasColor> onColorChanged;
  final ValueChanged<BlockBackgroundKind> onBackgroundChanged;
  final ValueChanged<bool> onOutline;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('text-settings-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: BSpacing.panel,
      children: [
        ToolSetting('Font', child: fontSelect),
        ToolSetting(
          'Font size',
          child: CanvasFontSizeSelect(
            key: const ValueKey('text-font-size-select'),
            value: style.fontSize ?? defaultTextFontSize,
            onChanged: onFontSizeChanged,
          ),
        ),
        ToolSetting(
          'Color',
          child: CanvasColorControl(
            key: const ValueKey('text-color'),
            color: style.color,
            onChanged: onColorChanged,
          ),
        ),
        BackgroundSetting(
          key: const ValueKey('text-background-select'),
          value: style.background,
          onChanged: onBackgroundChanged,
        ),
        LabeledSwitch(label: 'Outline item', value: inOutline, onChanged: onOutline),
      ],
    );
  }
}
