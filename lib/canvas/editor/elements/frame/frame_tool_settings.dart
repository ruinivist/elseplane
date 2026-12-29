import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/color_picker.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:material_ui/material_ui.dart';

class FrameToolSettings extends StatelessWidget {
  const FrameToolSettings({
    required this.color,
    required this.inOutline,
    required this.colorPickerExpanded,
    required this.onColorChanged,
    required this.onColorPickerExpandedChanged,
    required this.onOutline,
    required this.onFit,
    super.key,
  });
  final Color color;
  final bool inOutline;
  final bool colorPickerExpanded;
  final ValueChanged<Color> onColorChanged;
  final ValueChanged<bool> onColorPickerExpandedChanged;
  final ValueChanged<bool> onOutline;
  final VoidCallback? onFit;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Color', style: BTheme.of(context).typo.label),
      const SizedBox(height: 6),
      ColorControl(
        color: color,
        expanded: colorPickerExpanded,
        onExpandedChanged: onColorPickerExpandedChanged,
        onChanged: onColorChanged,
      ),
      const SizedBox(height: 10),
      LabeledSwitch(label: 'Outline item', value: inOutline, onChanged: onOutline),
      TextButton(onPressed: onFit, child: const Text('Fit to contents')),
    ],
  );
}
