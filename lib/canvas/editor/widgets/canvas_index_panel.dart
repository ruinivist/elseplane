import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/pointer_scroll_boundary.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:elseplane/ui/common/surface_icon_button.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scroll_animator/scroll_animator.dart';

class CanvasIndexPanel extends StatefulWidget {
  const CanvasIndexPanel({
    required this.session,
    required this.blocked,
    required this.onJump,
    super.key,
  });

  final EditorSession session;
  final bool blocked;
  final void Function(String id, Object lifetime) onJump;

  @override
  State<CanvasIndexPanel> createState() => _CanvasIndexPanelState();
}

class _CanvasIndexPanelState extends State<CanvasIndexPanel> {
  final _collapsed = <String>{};
  late List<CanvasIndexNode> _index;
  List<Widget>? _visibleRows;
  var _open = false;

  @override
  void initState() {
    super.initState();
    _index = widget.session.document.index;
    widget.session.documentChanges.addListener(_updateIndex);
  }

  @override
  void dispose() {
    widget.session.documentChanges.removeListener(_updateIndex);
    super.dispose();
  }

  @override
  void didUpdateWidget(CanvasIndexPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.blocked != oldWidget.blocked) _visibleRows = null;
  }

  void _updateIndex() {
    final next = widget.session.document.index;
    if (listEquals(next, _index)) return;
    setState(() {
      _index = next;
      _visibleRows = null;
      _collapsed.removeWhere((id) => widget.session.elementIndexLabel(id) == null);
      if (next.isEmpty) _open = false;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (_index.isEmpty || constraints.maxWidth < 900) return const SizedBox.shrink();
      return SafeArea(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 12),
            child: TextFieldTapRegion(
              child: ExcludeFocus(
                excluding: widget.blocked,
                child: AbsorbPointer(
                  absorbing: widget.blocked,
                  child: _open
                      ? _tree(context)
                      : SurfaceIconButton(
                          tooltip: 'Open canvas index',
                          icon: Icon(LucideIcons.listTree, color: BTheme.of(context).colors.textMuted),
                          onPressed: widget.blocked ? null : () => setState(() => _open = true),
                        ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _tree(BuildContext context) => SizedBox(
    width: 240,
    child: Surface(
      child: PointerScrollBoundary(
        child: AnimatedPrimaryScrollController(
          child: SingleChildScrollView(
            primary: true,
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 8),
                    Expanded(child: Text('Index', style: BTheme.of(context).typo.body)),
                    IconButton(
                      tooltip: 'Close canvas index',
                      onPressed: widget.blocked ? null : () => setState(() => _open = false),
                      icon: const Icon(LucideIcons.x, size: 16),
                    ),
                  ],
                ),
                ...(_visibleRows ??= _rows(_index, 0).toList()),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Iterable<Widget> _rows(List<CanvasIndexNode> nodes, int depth) sync* {
    for (final node in nodes) {
      final id = node.elementId;
      final expanded = !_collapsed.contains(id);
      final lifetime = widget.session.elementLifetime(id);
      yield Padding(
        key: ValueKey(id),
        padding: EdgeInsets.only(left: math.min(depth * 12.0, 120)),
        child: TreeDropRow(
          id: id,
          label: node.label,
          enabled: !widget.blocked,
          acceptsChildren: true,
          canMove: (source, position) => widget.session.canMoveIndexNode(source, id, _indexPosition(position)),
          onMove: (source, position) {
            if (!widget.blocked) widget.session.moveIndexNode(source, id, _indexPosition(position));
          },
          child: SizedBox(
            height: 30,
            child: Row(
              children: [
                if (node.children.isEmpty)
                  const SizedBox(width: 30)
                else
                  SizedBox.square(
                    dimension: 30,
                    child: Semantics(
                      expanded: expanded,
                      child: IconButton(
                        tooltip: expanded ? 'Collapse ${node.label}' : 'Expand ${node.label}',
                        padding: EdgeInsets.zero,
                        onPressed: widget.blocked
                            ? null
                            : () => setState(() {
                                if (expanded) {
                                  _collapsed.add(id);
                                } else {
                                  _collapsed.remove(id);
                                }
                                _visibleRows = null;
                              }),
                        icon: Icon(expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 14),
                      ),
                    ),
                  ),
                Expanded(
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      onTap: widget.blocked || lifetime == null ? null : () => widget.onJump(id, lifetime),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(node.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (expanded) yield* _rows(node.children, depth + 1);
    }
  }
}

CanvasIndexDropPosition _indexPosition(TreeDropPosition position) => switch (position) {
  TreeDropPosition.before => CanvasIndexDropPosition.before,
  TreeDropPosition.inside => CanvasIndexDropPosition.inside,
  TreeDropPosition.after => CanvasIndexDropPosition.after,
};
