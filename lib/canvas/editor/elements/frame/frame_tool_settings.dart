import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:material_ui/material_ui.dart';

class FrameToolSettings extends StatelessWidget {
  const FrameToolSettings({
    required this.inOutline,
    required this.onOutline,
    required this.onFit,
    super.key,
  });
  final VoidCallback? onFit;
  final bool inOutline;
  final ValueChanged<bool> onOutline;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabeledSwitch(label: 'Outline item', value: inOutline, onChanged: onOutline),
      TextButton(onPressed: onFit, child: const Text('Fit to contents')),
    ],
  );
}
