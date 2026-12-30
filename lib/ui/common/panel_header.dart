// Names a panel and holds its buttons.
// Used by Explorer, Outline and narrow Settings.

import 'package:elseplane/theme/theme.dart';
import 'package:flutter/widgets.dart';

class PanelHeader extends StatelessWidget {
  const PanelHeader({required this.title, required this.actions, super.key});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    // Lines the title up with the arrows of the rows below it.
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(title, style: BTheme.of(context).typo.label)),
        ),
        ...actions,
      ],
    ),
  );
}
