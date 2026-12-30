// Moves the rows of a tree by dragging, and gives every tree the same row.
// Used by Explorer and Outline.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

enum TreeDropPosition { before, inside, after }

typedef _TreeDrag = ({String id, bool Function()? isCurrent});

class TreeDropRow extends StatefulWidget {
  const TreeDropRow({
    required this.id,
    required this.label,
    required this.depth,
    required this.enabled,
    required this.acceptsChildren,
    required this.canMove,
    required this.onMove,
    required this.child,
    this.isBlocked,
    super.key,
  });

  final String id;
  final String label;
  final int depth;
  final bool enabled;
  final bool acceptsChildren;
  final bool Function(String sourceId, TreeDropPosition position) canMove;
  final void Function(String sourceId, TreeDropPosition position) onMove;
  final Widget child;
  final bool Function()? isBlocked;

  /// Where the arrow of a row starts. Rows fill the width of the list, so the indent is inside them.
  static double indentOf(int depth) => BSpacing.related + depth * 16;

  /// The row's button. Its content starts with the arrow or an equal gap.
  static ButtonStyle style(BTheme theme, int depth, {bool current = false}) => rowStyle(
    theme,
    current: current,
    marker: ControlMarker.bar,
    height: BSizes.controlSmall,
    padding: EdgeInsets.only(left: indentOf(depth), right: BSpacing.related),
  );

  @override
  State<TreeDropRow> createState() => _TreeDropRowState();
}

class _TreeDropRowState extends State<TreeDropRow> {
  TreeDropPosition? _hover;
  int _dragGeneration = 0;
  bool get _enabled => widget.enabled && widget.isBlocked?.call() != true;

  @override
  void didUpdateWidget(TreeDropRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled) {
      _hover = null;
      _dragGeneration++;
    }
  }

  bool _accepts(_TreeDrag drag) => _enabled && drag.id != widget.id && drag.isCurrent?.call() != false;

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
    final dragGeneration = _dragGeneration;
    final row = _enabled
        ? Draggable<_TreeDrag>(
            data: (
              id: widget.id,
              // Flutter can keep an avatar alive after its draggable is disabled.
              isCurrent: widget.isBlocked == null
                  ? null
                  : () => mounted && _enabled && dragGeneration == _dragGeneration,
            ),
            allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: Material(
              color: theme.colors.raised,
              borderRadius: BGeo.radiusSmall,
              elevation: BGeo.elevationLow,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Text(widget.label, style: theme.typo.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.4, child: widget.child),
            child: widget.child,
          )
        : widget.child;

    return DragTarget<_TreeDrag>(
      onWillAcceptWithDetails: (details) => _accepts(details.data),
      onMove: (details) {
        if (!_accepts(details.data)) {
          if (_hover != null) setState(() => _hover = null);
          return;
        }
        final position = _position(details.offset);
        final valid = widget.canMove(details.data.id, position);
        if (_hover != (valid ? position : null)) setState(() => _hover = valid ? position : null);
      },
      onLeave: (_) {
        if (_hover != null) setState(() => _hover = null);
      },
      onAcceptWithDetails: (details) {
        // The consumer validates the final move and can report why it was rejected.
        if (_accepts(details.data)) widget.onMove(details.data.id, _position(details.offset));
        setState(() => _hover = null);
      },
      builder: (context, drags, _) => Stack(
        fit: StackFit.passthrough,
        children: [
          ColoredBox(
            color: _hover == TreeDropPosition.inside ? theme.colors.dropTarget : Colors.transparent,
            // A row under a drag would also paint its hover, which hides the drop color.
            child: IgnorePointer(ignoring: drags.isNotEmpty, child: row),
          ),
          // The line starts at the level where the dragged row will land.
          if (_hover case final position? when position != TreeDropPosition.inside)
            Positioned(
              top: position == TreeDropPosition.before ? 0 : null,
              bottom: position == TreeDropPosition.after ? 0 : null,
              left: TreeDropRow.indentOf(widget.depth),
              right: 0,
              height: 2,
              child: ColoredBox(color: theme.colors.accent),
            ),
        ],
      ),
    );
  }
}
