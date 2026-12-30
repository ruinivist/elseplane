import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_color_control.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:material_ui/material_ui.dart';

class FrameToolSettings extends StatelessWidget {
  const FrameToolSettings({
    required this.color,
    required this.inOutline,
    required this.onColorChanged,
    required this.onOutline,
    required this.onFit,
    super.key,
  });
  final CanvasColor color;
  final bool inOutline;
  final ValueChanged<CanvasColor> onColorChanged;
  final ValueChanged<bool> onOutline;
  final VoidCallback? onFit;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: BSpacing.panel,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ToolSetting(
        'Color',
        child: CanvasColorControl(
          key: const ValueKey('frame-color'),
          color: color,
          onChanged: onColorChanged,
        ),
      ),
      LabeledSwitch(label: 'Outline item', value: inOutline, onChanged: onOutline),
      TextButton(onPressed: onFit, child: const Text('Fit to contents')),
    ],
  );
}
