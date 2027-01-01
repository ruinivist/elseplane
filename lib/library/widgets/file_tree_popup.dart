// Provides the canvas file-tree popup and its controlled node model.
// Used by the canvas file picker and isolated previews.

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/context_menu.dart';
import 'package:elseplane/ui/common/inline_status.dart';
import 'package:elseplane/ui/common/panel_header.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scroll_animator/scroll_animator.dart';

// ---------- Models ----------

enum FileTreeNodeType { folder, file }

@immutable
class FileTreeNode {
  const FileTreeNode({
    required this.id,
    required this.name,
    required this.type,
    this.children = const [],
  });

  final String id;
  final String name;
  final FileTreeNodeType type;
  final List<FileTreeNode> children;
}

// ---------- Popup ----------

class FileTreePopup extends StatefulWidget {
  const FileTreePopup({
    required this.nodes,
    required this.selectedId,
    required this.expandedIds,
    required this.onSelect,
    required this.onToggle,
    required this.canMove,
    required this.onMove,
    required this.onNewFolder,
    required this.onNewFile,
    required this.onClose,
    required this.actionsFor,
    this.onDemo,
    this.editingId,
    this.editor,
    this.error,
    this.enabled = true,
    super.key,
  });

  final List<FileTreeNode> nodes;
  final String? selectedId;
  final Set<String> expandedIds;
  final ValueChanged<FileTreeNode> onSelect;
  final ValueChanged<FileTreeNode> onToggle;
  final bool Function(String sourceId, String targetId, TreeDropPosition position) canMove;
  final void Function(String sourceId, String targetId, TreeDropPosition position) onMove;
  final VoidCallback onNewFolder;
  final VoidCallback onNewFile;
  final VoidCallback onClose;
  final VoidCallback? onDemo;
  final List<ContextMenuAction> Function(FileTreeNode node) actionsFor;
  final String? editingId;
  final Widget? editor;
  final String? error;
  final bool enabled;

  @override
  State<FileTreePopup> createState() => _FileTreePopupState();
}

class _FileTreePopupState extends State<FileTreePopup> {
  static const _width = 380.0;
  static const _minHeight = 360.0;
  static const _maxHeight = 420.0;

  // ---------- Keyboard focus ----------

  final _focusNodes = <String, FocusNode>{};
  String? _focusedId;
  List<String> _visibleIds = [];

  FocusNode _focusNode(String id) => _focusNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'File tree $id'));

  List<FileTreeNode> _visibleNodes(List<FileTreeNode> nodes) => [
    for (final node in nodes) ...[
      node,
      if (widget.expandedIds.contains(node.id)) ..._visibleNodes(node.children),
    ],
  ];

  FileTreeNode? _parent(String id, List<FileTreeNode> nodes) {
    for (final node in nodes) {
      if (node.children.any((child) => child.id == id)) return node;
      final parent = _parent(id, node.children);
      if (parent != null) return parent;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _focusedId = widget.selectedId ?? _visibleNodes(widget.nodes).firstOrNull?.id;
    _restoreFocus();
  }

  @override
  void didUpdateWidget(FileTreePopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    final visible = _visibleNodes(widget.nodes);
    final visibleIds = visible.map((node) => node.id).toSet();
    final previousId = _focusedId;
    while (_focusedId != null && !visibleIds.contains(_focusedId)) {
      _focusedId = _parent(_focusedId!, oldWidget.nodes)?.id;
    }
    if (_focusedId == null && visible.isNotEmpty) {
      final previousIndex = _visibleIds.indexOf(previousId ?? '');
      _focusedId = visible[previousIndex.clamp(0, visible.length - 1)].id;
    }
    if (_focusedId != previousId ||
        oldWidget.editingId != null && widget.editingId == null ||
        !oldWidget.enabled && widget.enabled) {
      _restoreFocus();
    }
  }

  @override
  void dispose() {
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _restoreFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.editingId != null || !widget.enabled || ModalRoute.of(context)?.isCurrent == false) return;
      if (_focusedId case final id?) _focusNode(id).requestFocus();
    });
  }

  void _revealFocusedRow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rowContext = _focusNodes[_focusedId]?.context;
      if (rowContext == null) return;
      final row = rowContext.findRenderObject()!;
      final viewport = RenderAbstractViewport.of(row);
      final position = Scrollable.of(rowContext).position;
      final rowStart = viewport.getOffsetToReveal(row, 0).offset;
      position.ensureVisible(
        row,
        alignmentPolicy: rowStart < position.pixels
            ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  KeyEventResult _onKeyEvent(FocusNode _, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (widget.editingId != null ||
        ModalRoute.of(context)?.isCurrent == false ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed ||
        event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext != null && MenuController.maybeOf(focusContext)?.isOpen == true) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final navigationKey =
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (!navigationKey) return KeyEventResult.ignored;
    if (!widget.enabled) return KeyEventResult.handled;
    final visible = _visibleNodes(widget.nodes);
    final index = visible.indexWhere((node) => node.id == _focusedId);
    if (index < 0) return KeyEventResult.handled;
    final node = visible[index];
    final folder = node.type == FileTreeNodeType.folder;
    final expanded = widget.expandedIds.contains(node.id);
    String? target;
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      target = visible[(index + (key == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(0, visible.length - 1)].id;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      if (folder && !expanded) {
        widget.onToggle(node);
      } else if (folder && node.children.isNotEmpty) {
        target = node.children.first.id;
      }
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      if (folder && expanded) {
        widget.onToggle(node);
      } else {
        target = _parent(node.id, widget.nodes)?.id;
      }
    } else if (event is KeyDownEvent) {
      if (folder) {
        widget.onToggle(node);
      } else {
        widget.onSelect(node);
      }
    }
    if (target != null) _focusNode(target).requestFocus();
    return KeyEventResult.handled;
  }

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    _visibleIds = _visibleNodes(widget.nodes).map((node) => node.id).toList();
    return ConstrainedBox(
      constraints: const BoxConstraints.tightFor(width: _width).copyWith(minHeight: _minHeight, maxHeight: _maxHeight),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeader(
            title: 'Explorer',
            actions: [
              _control('new-file', LucideIcons.filePlus, 'New canvas', widget.onNewFile),
              _control('new-folder', LucideIcons.folderPlus, 'New folder', widget.onNewFolder),
              if (widget.onDemo case final onDemo?) _control('demo', LucideIcons.flaskConical, 'Demo', onDemo),
              _control('close', LucideIcons.x, 'Close', widget.onClose),
            ],
          ),
          Expanded(
            // Keep scrolling rows together so their moving bounds cannot
            // reorder Tab traversal around the fixed header controls.
            child: FocusTraversalGroup(
              child: AnimatedPrimaryScrollController(
                child: SingleChildScrollView(
                  primary: true,
                  padding: const EdgeInsets.fromLTRB(BSpacing.related, 0, BSpacing.related, BSpacing.related),
                  child: Column(
                    children: [for (final node in widget.nodes) _node(context, node, 0)],
                  ),
                ),
              ),
            ),
          ),
          if (widget.error case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(BSpacing.group, 0, BSpacing.group, BSpacing.group),
              child: InlineStatus(error),
            ),
        ],
      ),
    );
  }

  Widget _node(BuildContext context, FileTreeNode node, int depth) {
    final isFolder = node.type == FileTreeNodeType.folder;
    final isExpanded = isFolder && widget.expandedIds.contains(node.id);
    final isSelected = !isFolder && widget.selectedId == node.id;

    return Column(
      // The list can change while a name is typed. The field and its focus stay with the row.
      key: ValueKey(node.id),
      mainAxisSize: MainAxisSize.min,
      children: [
        TreeDropRow(
          id: node.id,
          label: node.name,
          depth: depth,
          enabled: widget.enabled && widget.editingId == null,
          acceptsChildren: isFolder,
          canMove: (sourceId, position) => widget.canMove(sourceId, node.id, position),
          onMove: (sourceId, position) => widget.onMove(sourceId, node.id, position),
          child: ContextMenu(
            groups: [widget.actionsFor(node)],
            onClose: _restoreFocus,
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: _onKeyEvent,
              child: TextButton(
                key: ValueKey('file-tree-node-${node.id}'),
                focusNode: _focusNode(node.id),
                onFocusChange: (focused) {
                  if (focused) {
                    _focusedId = node.id;
                    _revealFocusedRow();
                  }
                },
                onPressed: () {
                  if (!widget.enabled) return;
                  _focusNode(node.id).requestFocus();
                  if (isFolder) {
                    widget.onToggle(node);
                  } else {
                    widget.onSelect(node);
                  }
                },
                style: TreeDropRow.style(BTheme.of(context), depth, current: isSelected),
                child: Semantics(
                  selected: isSelected,
                  expanded: isFolder ? isExpanded : null,
                  child: Row(
                    spacing: BSpacing.related,
                    children: [
                      if (isFolder)
                        Icon(isExpanded ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: BSizes.iconSmall)
                      else
                        const SizedBox(width: BSizes.iconSmall),
                      Icon(isFolder ? LucideIcons.folder : LucideIcons.file, size: BSizes.iconSmall),
                      Expanded(
                        child: widget.editingId == node.id
                            ? widget.editor!
                            : Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (isExpanded)
          for (final child in node.children) _node(context, child, depth + 1),
      ],
    );
  }

  Widget _control(String key, IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
    key: ValueKey('file-tree-$key'),
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon),
    style: BSizes.compactIconButtonStyle,
  );
}
