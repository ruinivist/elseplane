import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_actions.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/pointer_scroll_boundary.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:elseplane/ui/common/surface_icon_button.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:scroll_animator/scroll_animator.dart';

/// Lists the outline of the provided session and jumps to its entries.
/// Key it by session: a replaced canvas starts with an open, expanded panel.
class CanvasOutlinePanel extends StatefulWidget {
  const CanvasOutlinePanel({required this.blocked, super.key});

  /// Whether the page blocks the canvas. CanvasInput does not announce this part of its own blocked state.
  final bool blocked;

  static bool get hasPanelFocus => _focusedOutline?._open ?? false;

  static _CanvasOutlinePanelState? get _focusedOutline =>
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<_CanvasOutlinePanelState>();

  @override
  State<CanvasOutlinePanel> createState() => _CanvasOutlinePanelState();
}

class _CanvasOutlinePanelState extends State<CanvasOutlinePanel> {
  static const _width = 240.0;
  static const _headerHeight = 48.0;
  static const _leftInset = 14.0;
  static const _labelPadding = 8.0;

  final _collapsed = <String>{};
  final _triggerFocus = FocusNode(debugLabel: 'Open outline');
  final _closeFocus = FocusNode(debugLabel: 'Close outline');
  late final EditorSession _session;
  late final CanvasActions _actions;
  late List<CanvasOutlineNode> _outline;
  var _open = true;
  int? _activationPointer;

  @override
  void initState() {
    super.initState();
    _session = context.read<EditorSession>();
    _actions = context.read<CanvasActions>();
    _outline = _session.document.outline;
    _session.documentChanges.addListener(_documentChanged);
  }

  @override
  void dispose() {
    _session.documentChanges.removeListener(_documentChanged);
    _triggerFocus.dispose();
    _closeFocus.dispose();
    super.dispose();
  }

  void _documentChanged() {
    final outline = _session.document.outline;
    if (identical(outline, _outline)) return;
    if (outline.isEmpty && identical(CanvasOutlinePanel._focusedOutline, this)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _session.document.outline.isEmpty && !_actions.outlineBlocked) _actions.focusCanvas();
      });
    }
    final branches = <String>{};
    void collectBranches(List<CanvasOutlineNode> nodes) {
      for (final node in nodes) {
        if (node.children.isEmpty) continue;
        branches.add(node.elementId);
        collectBranches(node.children);
      }
    }

    if (_collapsed.isNotEmpty) collectBranches(outline);
    setState(() {
      _outline = outline;
      _collapsed.retainAll(branches);
      if (outline.isEmpty) _open = true;
    });
  }

  void _setExpanded(String id, {required bool expanded}) {
    if (expanded ? _collapsed.remove(id) : _collapsed.add(id)) setState(() {});
  }

  void _setOpen(bool open) {
    if (_actions.outlineBlocked) return;
    final handoff = _activationPointer == null;
    setState(() => _open = open);
    if (!handoff) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _open != open || _actions.outlineBlocked) return;
      final focus = open ? _closeFocus : _triggerFocus;
      if (focus.context?.mounted == true) focus.requestFocus();
    });
  }

  void _finishPointerActivation(int pointer) {
    scheduleMicrotask(() {
      if (_activationPointer == pointer) _activationPointer = null;
    });
  }

  Widget _activationButton(Widget button) => Listener(
    onPointerDown: (event) => _activationPointer = event.pointer,
    onPointerUp: (event) => _finishPointerActivation(event.pointer),
    onPointerCancel: (event) => _finishPointerActivation(event.pointer),
    child: button,
  );

  @override
  Widget build(BuildContext context) {
    final inputBlocked = context.select<CanvasInput, bool>((input) => input.blocked);
    final covered = ModalRoute.isCurrentOf(context) == false;
    final blocked = widget.blocked || inputBlocked || covered;
    final groupId = context.select<EditorSession, Object?>((_) => _actions.activeTapRegionGroup);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_outline.isEmpty || MediaQuery.sizeOf(context).width < 900 || constraints.maxHeight < _headerHeight) {
          return const SizedBox.shrink();
        }
        final content = _open
            ? _tree(context, blocked)
            : _activationButton(
                SurfaceIconButton(
                  tooltip: 'Open outline',
                  icon: Icon(LucideIcons.listTree, color: BTheme.of(context).colors.textMuted),
                  focusNode: _triggerFocus,
                  onPressed: blocked ? null : () => _setOpen(true),
                ),
              );
        return TextFieldTapRegion(
          child: ExcludeFocus(
            excluding: blocked,
            child: AbsorbPointer(
              absorbing: blocked,
              child: TextFieldTapRegion(enabled: groupId != null, groupId: groupId, child: content),
            ),
          ),
        );
      },
    );
  }

  Widget _tree(BuildContext context, bool blocked) => Semantics(
    container: true,
    label: 'Outline',
    child: SizedBox(
      width: _width,
      child: Surface(
        child: PointerScrollBoundary(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: _headerHeight,
                child: Row(
                  children: [
                    const SizedBox(width: _leftInset),
                    Expanded(child: Text('Outline', style: BTheme.of(context).typo.body)),
                    _activationButton(
                      IconButton(
                        tooltip: 'Close outline',
                        focusNode: _closeFocus,
                        onPressed: blocked ? null : () => _setOpen(false),
                        icon: const Icon(LucideIcons.x, size: 16),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
              ),
              Flexible(
                child: AnimatedPrimaryScrollController(
                  child: SingleChildScrollView(
                    primary: true,
                    padding: const EdgeInsets.fromLTRB(_leftInset - _labelPadding, 0, 6, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _rows(_outline, 0, blocked).toList(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Iterable<Widget> _rows(List<CanvasOutlineNode> nodes, int depth, bool blocked) sync* {
    for (final node in nodes) {
      final id = node.elementId;
      final expanded = !_collapsed.contains(id);
      yield Padding(
        key: ValueKey(id),
        padding: EdgeInsets.only(left: depth * 12.0),
        child: _OutlineRow(
          id: id,
          enabled: !blocked,
          hasChildren: node.children.isNotEmpty,
          expanded: expanded,
          onExpandedChanged: (expanded) => _setExpanded(id, expanded: expanded),
        ),
      );
      if (expanded) yield* _rows(node.children, depth + 1, blocked);
    }
  }
}

typedef _RowSource = ({String? markdown, String? frameName});

/// Shows one outline entry and follows only its own element.
class _OutlineRow extends StatelessWidget {
  const _OutlineRow({
    required this.id,
    required this.enabled,
    required this.hasChildren,
    required this.expanded,
    required this.onExpandedChanged,
  });

  final String id;
  final bool enabled;
  final bool hasChildren;
  final bool expanded;
  final ValueChanged<bool> onExpandedChanged;

  @override
  Widget build(BuildContext context) {
    final (:markdown, :frameName) = context.select<EditorSession, _RowSource>(
      (session) => switch (session.element(id)) {
        TextElementData(:final markdown) => (markdown: markdown, frameName: null),
        FrameElementData(:final displayName) => (markdown: null, frameName: displayName),
        _ => (markdown: null, frameName: null),
      },
    );
    final label = markdown == null ? frameName : canvasOutlineLabel(markdown);
    if (label == null) return const SizedBox.shrink();
    final actions = context.read<CanvasActions>();
    return TreeDropRow(
      id: id,
      label: label,
      enabled: enabled,
      isBlocked: () => actions.outlineBlocked,
      feedbackMaxWidth: _CanvasOutlinePanelState._width,
      acceptsChildren: true,
      canMove: (source, position) =>
          context.read<EditorSession>().canMoveOutlineNode(source, id, _outlinePosition(position)),
      onMove: (source, position) {
        final moved = context.read<EditorSession>().moveOutlineNode(source, id, _outlinePosition(position));
        if (moved && position == TreeDropPosition.inside) onExpandedChanged(true);
      },
      child: SizedBox(
        height: 30,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                child: InkWell(
                  borderRadius: BTheme.of(context).geo.radiusSmall,
                  onTap: enabled ? () => actions.jumpToOutlineItem(id) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _CanvasOutlinePanelState._labelPadding),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ),
              ),
            ),
            if (hasChildren)
              SizedBox.square(
                dimension: 30,
                child: Semantics(
                  expanded: expanded,
                  child: IconButton(
                    tooltip: expanded ? 'Collapse $label' : 'Expand $label',
                    padding: EdgeInsets.zero,
                    onPressed: enabled
                        ? () {
                            if (!actions.outlineBlocked) onExpandedChanged(!expanded);
                          }
                        : null,
                    icon: Icon(expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 14),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

final _labelMarkdown = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false);

String canvasOutlineLabel(String markdown) {
  for (final line in LineSplitter.split(markdown)) {
    if (line.trim().isEmpty) continue;
    final label = switch (_labelMarkdown.parse(line)) {
      [final heading && md.Element(tag: 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6')] => _labelText(heading),
      _ => _labelMarkdown.parseInline(line.trim()).map(_labelText).join(),
    }.trim();
    return label.isEmpty ? 'Untitled' : label;
  }
  return 'Untitled';
}

String _labelText(md.Node node) => switch (node) {
  md.Element(tag: 'img', attributes: {'alt': final alt}) => alt,
  md.Element(children: final children?) => children.map(_labelText).join(),
  _ => node.textContent,
};

CanvasOutlineDropPosition _outlinePosition(TreeDropPosition position) => switch (position) {
  TreeDropPosition.before => CanvasOutlineDropPosition.before,
  TreeDropPosition.inside => CanvasOutlineDropPosition.inside,
  TreeDropPosition.after => CanvasOutlineDropPosition.after,
};
