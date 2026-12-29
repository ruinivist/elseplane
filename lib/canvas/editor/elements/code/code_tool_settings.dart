// Renders options for the Code being edited or selected.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:material_ui/material_ui.dart';

/// Presents line-number and background settings for the Code being edited or selected.
class CodeToolSettings extends StatelessWidget {
  const CodeToolSettings({
    required this.lineNumbers,
    required this.background,
    required this.onLineNumbersChanged,
    required this.onBackgroundChanged,
    super.key,
  });

  final bool lineNumbers;
  final BlockBackgroundKind background;
  final ValueChanged<bool> onLineNumbersChanged;
  final ValueChanged<BlockBackgroundKind> onBackgroundChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      LabeledSwitch(
        key: const ValueKey('code-show-line-numbers'),
        label: 'Line numbers',
        value: lineNumbers,
        onChanged: onLineNumbersChanged,
      ),
      const SizedBox(height: 10),
      Text('Background', style: BTheme.of(context).typo.label),
      const SizedBox(height: 6),
      Select<BlockBackgroundKind>(
        key: const ValueKey('code-background-select'),
        value: background,
        options: const [
          SelectOption(value: BlockBackgroundKind.transparent, label: 'Transparent'),
          SelectOption(value: BlockBackgroundKind.card, label: 'Card'),
          SelectOption(value: BlockBackgroundKind.glass, label: 'Glass'),
        ],
        onChanged: onBackgroundChanged,
      ),
    ],
  );
}
