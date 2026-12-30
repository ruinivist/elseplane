import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:elseplane/ui/previews/theme_preview.dart';
import 'package:flutter/widget_previews.dart';
import 'package:material_ui/material_ui.dart';

@Preview(
  name: 'TreeDropRow',
  size: Size(280, 160),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget treeDropRowPreview() {
  var move = 'Drag a row to try a drop.';
  return Scaffold(
    body: StatefulBuilder(
      builder: (context, setState) => Center(
        child: SizedBox(
          width: 220,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (depth, label, acceptsChildren) in [(0, 'Accepts children', true), (1, 'Sibling only', false)])
                TreeDropRow(
                  id: label,
                  label: label,
                  depth: depth,
                  enabled: true,
                  acceptsChildren: acceptsChildren,
                  canMove: (_, _) => true,
                  onMove: (sourceId, position) => setState(() => move = '$sourceId → ${position.name} $label'),
                  child: TextButton(
                    onPressed: () {},
                    style: TreeDropRow.style(BTheme.of(context), depth),
                    child: Text(label),
                  ),
                ),
              Text(move),
            ],
          ),
        ),
      ),
    ),
  );
}
