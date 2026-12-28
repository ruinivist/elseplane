// Renders the settings panel for the canvas text tool.
// Used by the editor's tool-options overlay for the active text element.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_font_controls.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/color_picker.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Settings ----------

/// Presents typography, color, background and outline controls for the active text element.
/// Used by the canvas tool-options overlay during text editing.
class TextToolSettings extends StatelessWidget {
  const TextToolSettings({
    required this.style,
    required this.inOutline,
    required this.fontSelect,
    required this.colorPickerExpanded,
    required this.onPointerDown,
    required this.onFontSizeChanged,
    required this.onColorChanged,
    required this.onBackgroundChanged,
    required this.onOutline,
    required this.onColorPickerExpandedChanged,
    super.key,
  });

  final TextNodeStyle style;
  final bool inOutline;

  /// The [CanvasFontSelect] of the element, which applies a font only after loading it.
  final Widget fontSelect;
  final bool colorPickerExpanded;
  final VoidCallback onPointerDown;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<Color> onColorChanged;
  final ValueChanged<BlockBackgroundKind> onBackgroundChanged;
  final ValueChanged<bool> onOutline;
  final ValueChanged<bool> onColorPickerExpandedChanged;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return Listener(
      key: const ValueKey('text-settings-panel'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => onPointerDown(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Font', style: theme.typo.label),
          const SizedBox(height: 6),
          fontSelect,
          const SizedBox(height: 10),
          Text('Font size', style: theme.typo.label),
          const SizedBox(height: 6),
          CanvasFontSizeSelect(
            key: const ValueKey('text-font-size-select'),
            value: style.fontSize ?? defaultTextFontSize,
            onChanged: onFontSizeChanged,
          ),
          const SizedBox(height: 10),
          Text('Color', style: theme.typo.label),
          const SizedBox(height: 6),
          ColorControl(
            color: style.color ?? theme.colors.textPrimary,
            expanded: colorPickerExpanded,
            enableAlpha: false,
            onExpandedChanged: onColorPickerExpandedChanged,
            onChanged: onColorChanged,
          ),
          const SizedBox(height: 10),
          Text('Background', style: theme.typo.label),
          const SizedBox(height: 6),
          Select<BlockBackgroundKind>(
            key: const ValueKey('text-background-select'),
            value: style.background,
            options: const [
              SelectOption(value: BlockBackgroundKind.transparent, label: 'Transparent'),
              SelectOption(value: BlockBackgroundKind.card, label: 'Card'),
              SelectOption(value: BlockBackgroundKind.glass, label: 'Glass'),
            ],
            onChanged: onBackgroundChanged,
          ),
          const SizedBox(height: 10),
          LabeledSwitch(label: 'Outline item', value: inOutline, onChanged: onOutline),
        ],
      ),
    );
  }
}
