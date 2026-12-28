// Presents the toolbar's drawing and placement tools.
// Used by CanvasPage; each button follows only its own selected state.

import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/canvas_shortcuts.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

List<Widget> canvasToolButtons({required bool enabled, required bool compact}) => [
  for (final (tool, key, message, icon, label) in const [
    (CanvasTool.text, 'text', 'Place text', LucideIcons.type, 'Text'),
    (CanvasTool.code, 'code', 'Place code block', LucideIcons.codeXml, 'Code'),
    (CanvasTool.media, 'media', 'Place media', LucideIcons.image, 'Media'),
    (CanvasTool.frame, 'frame', 'Draw frame', LucideIcons.frame, 'Frame'),
    (CanvasTool.shape, 'shape', 'Draw rounded rectangle', LucideIcons.squareRoundCorner, 'Rect'),
    (CanvasTool.pen, 'draw', 'Draw with pen', LucideIcons.pencil, 'Draw'),
    (CanvasTool.eraser, 'erase', 'Erase elements', LucideIcons.eraser, 'Erase'),
    (CanvasTool.arrow, 'arrow', 'Draw an arrow', LucideIcons.arrowUpRight, 'Arrow'),
  ])
    Tooltip(
      message: '$message (${CanvasShortcuts.toolKeys[tool]!.keyLabel})',
      child: _CanvasToolButton(
        tool: tool,
        buttonKey: ValueKey('toolbar-$key'),
        enabled: enabled,
        compact: compact,
        child: Icon(icon, semanticLabel: label),
      ),
    ),
];

class _CanvasToolButton extends StatelessWidget {
  const _CanvasToolButton({
    required this.tool,
    required this.buttonKey,
    required this.enabled,
    required this.compact,
    required this.child,
  });

  final CanvasTool tool;
  final Key buttonKey;
  final bool enabled;
  final bool compact;
  final Widget child;

  @override
  Widget build(BuildContext context) => ToolbarButton(
    key: buttonKey,
    compact: compact,
    selected: context.select<EditorSession?, bool>((session) => session?.tool == tool),
    onPressed: enabled ? () => context.read<CanvasInput>().toggleTool(tool) : null,
    child: child,
  );
}
