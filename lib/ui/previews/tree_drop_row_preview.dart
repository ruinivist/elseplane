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
            children: [
              for (final (label, acceptsChildren) in [('Sibling only', false), ('Accepts children', true)])
                TreeDropRow(
                  id: label,
                  label: label,
                  enabled: true,
                  acceptsChildren: acceptsChildren,
                  canMove: (_, _) => true,
                  onMove: (sourceId, position) => setState(() => move = '$sourceId → ${position.name} $label'),
                  child: SizedBox(
                    height: 30,
                    child: Align(alignment: Alignment.centerLeft, child: Text(label)),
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
