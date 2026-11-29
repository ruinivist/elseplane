import 'package:elseplane/theme/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

enum TreeDropPosition { before, inside, after }

class TreeDropRow extends StatefulWidget {
  const TreeDropRow({
    required this.id,
    required this.label,
    required this.enabled,
    required this.acceptsChildren,
    required this.canMove,
    required this.onMove,
    required this.child,
    super.key,
  });

  final String id;
  final String label;
  final bool enabled;
  final bool acceptsChildren;
  final bool Function(String sourceId, TreeDropPosition position) canMove;
  final void Function(String sourceId, TreeDropPosition position) onMove;
  final Widget child;

  @override
  State<TreeDropRow> createState() => _TreeDropRowState();
}

class _TreeDropRowState extends State<TreeDropRow> {
  TreeDropPosition? _hover;

  TreeDropPosition _position(Offset globalPosition) {
    final box = context.findRenderObject()! as RenderBox;
    final y = box.globalToLocal(globalPosition).dy;
    final height = box.size.height;
    if (widget.acceptsChildren && y >= height * 8 / 30 && y <= height * 22 / 30) {
      return TreeDropPosition.inside;
    }
    return y < height / 2 ? TreeDropPosition.before : TreeDropPosition.after;
  }

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final row = widget.enabled
        ? Draggable<String>(
            data: widget.id,
            allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: Material(
              color: theme.colors.surfaceRaised,
              borderRadius: theme.geo.radiusSmall,
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Text(widget.label, style: theme.typo.body),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.4, child: widget.child),
            child: widget.child,
          )
        : widget.child;

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => widget.enabled && details.data != widget.id,
      onMove: (details) {
        final position = _position(details.offset);
        final valid = widget.canMove(details.data, position);
        if (_hover != (valid ? position : null)) setState(() => _hover = valid ? position : null);
      },
      onLeave: (_) {
        if (_hover != null) setState(() => _hover = null);
      },
      onAcceptWithDetails: (details) {
        // The consumer validates the final move and can report why it was rejected.
        widget.onMove(details.data, _position(details.offset));
        setState(() => _hover = null);
      },
      builder: (context, _, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: _hover == TreeDropPosition.inside ? theme.colors.accentSoft : null,
          border: Border(
            top: _hover == TreeDropPosition.before ? BorderSide(color: theme.colors.accent, width: 2) : BorderSide.none,
            bottom: _hover == TreeDropPosition.after
                ? BorderSide(color: theme.colors.accent, width: 2)
                : BorderSide.none,
          ),
        ),
        child: row,
      ),
    );
  }
}
