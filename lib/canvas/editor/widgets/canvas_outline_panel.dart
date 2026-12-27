import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/pointer_scroll_boundary.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:elseplane/ui/common/surface_icon_button.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:scroll_animator/scroll_animator.dart';

class CanvasOutlinePanel extends StatefulWidget {
  const CanvasOutlinePanel({
    required this.session,
    required this.isBlocked,
    required this.onJump,
    required this.onFocusCanvas,
    this.tapRegionGroupId,
    super.key,
  });

  final EditorSession session;
  final bool Function() isBlocked;
  final void Function(String id, Object lifetime) onJump;
  final VoidCallback onFocusCanvas;
  final Object? tapRegionGroupId;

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
  var _open = true;
  int? _activationPointer;

  @override
  void initState() {
    super.initState();
    widget.session.documentChanges.addListener(_documentChanged);
  }

  @override
  void dispose() {
    widget.session.documentChanges.removeListener(_documentChanged);
    _triggerFocus.dispose();
    _closeFocus.dispose();
    super.dispose();
  }

  void _documentChanged() {
    final outline = widget.session.document.outline;
    if (outline.isEmpty && identical(CanvasOutlinePanel._focusedOutline, this)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.session.document.outline.isEmpty && !widget.isBlocked()) widget.onFocusCanvas();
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
      _collapsed.retainAll(branches);
      if (outline.isEmpty) _open = true;
    });
  }

  void _setOpen(bool open) {
    if (widget.isBlocked()) return;
    final handoff = _activationPointer == null;
    setState(() => _open = open);
    if (!handoff) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _open != open || widget.isBlocked()) return;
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final outline = widget.session.document.outline;
      if (outline.isEmpty || MediaQuery.sizeOf(context).width < 900 || constraints.maxHeight < _headerHeight) {
        return const SizedBox.shrink();
      }
      final blocked = widget.isBlocked();
      final groupId = widget.tapRegionGroupId;
      final content = _open
          ? _tree(context, outline, blocked)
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

  Widget _tree(BuildContext context, List<CanvasOutlineNode> outline, bool blocked) => Semantics(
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
                      children: _rows(outline, 0, blocked).toList(),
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
      final element = widget.session.element(id);
      final lifetime = widget.session.elementLifetime(id);
      if (lifetime == null) continue;
      final label = switch (element) {
        final TextElementData t => canvasOutlineLabel(t.markdown),
        final FrameElementData f => f.displayName,
        _ => null,
      };
      if (label == null) continue;
      final expanded = !_collapsed.contains(id);
      yield Padding(
        key: ValueKey(id),
        padding: EdgeInsets.only(left: depth * 12.0),
        child: TreeDropRow(
          id: id,
          label: label,
          enabled: !blocked,
          isBlocked: widget.isBlocked,
          feedbackMaxWidth: _width,
          acceptsChildren: true,
          canMove: (source, position) => widget.session.canMoveOutlineNode(source, id, _outlinePosition(position)),
          onMove: (source, position) {
            final moved = widget.session.moveOutlineNode(source, id, _outlinePosition(position));
            if (moved && position == TreeDropPosition.inside && _collapsed.remove(id)) setState(() {});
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
                      onTap: blocked
                          ? null
                          : () {
                              if (!widget.isBlocked()) widget.onJump(id, lifetime);
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: _labelPadding),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ),
                  ),
                ),
                if (node.children.isNotEmpty)
                  SizedBox.square(
                    dimension: 30,
                    child: Semantics(
                      expanded: expanded,
                      child: IconButton(
                        tooltip: expanded ? 'Collapse $label' : 'Expand $label',
                        padding: EdgeInsets.zero,
                        onPressed: blocked
                            ? null
                            : () {
                                if (widget.isBlocked()) return;
                                setState(() {
                                  if (expanded) {
                                    _collapsed.add(id);
                                  } else {
                                    _collapsed.remove(id);
                                  }
                                });
                              },
                        icon: Icon(expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 14),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      if (expanded) yield* _rows(node.children, depth + 1, blocked);
    }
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
