// Coordinates file-tree navigation and inline creation and renaming.
// Used by the canvas title to manage the browser's saved library.

import 'dart:async';

import 'package:elseplane/library/canvas_import.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/widgets/file_tree_popup.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/context_menu.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

// ---------- Picker ----------

class CanvasFilePicker extends StatefulWidget {
  const CanvasFilePicker({required this.controller, this.copyLinkFor, super.key});

  final LibraryController controller;
  final VoidCallback? Function(String fileId)? copyLinkFor;

  @override
  State<CanvasFilePicker> createState() => _CanvasFilePickerState();
}

class _CanvasFilePickerState extends State<CanvasFilePicker> {
  // ---------- State ----------

  CanvasLibrary get _library => widget.controller.library;
  late final Set<String> _expanded = {
    if (_library.hasCanvas(widget.controller.openId))
      for (final file in _library.path(widget.controller.openId)) file.id,
  };
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  LibraryEntry? _editing;
  var _isNew = false;

  /// Whether another window deleted what is being named, or its folder.
  bool get _editingGone => switch (_editing) {
    LibraryEntry(:final id, :final parentId) =>
      !_isNew && _library.find(id) == null || parentId != null && _library.find(parentId) == null,
    null => false,
  };
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  // ---------- Actions ----------

  void _edit(LibraryEntry file, {bool isNew = false}) {
    setState(() {
      _editing = file;
      _isNew = isNew;
      _error = null;
      _name.text = file.name;
      _name.selection = TextSelection(baseOffset: 0, extentOffset: file.name.length);
      if (file.parentId != null) _expanded.add(file.parentId!);
    });
    _nameFocus.requestFocus();
  }

  void _create({required bool folder, String? parentId}) => _edit(
    LibraryEntry(id: const Uuid().v4(), name: '', isFolder: folder, parentId: parentId),
    isNew: true,
  );

  void _cancelEdit() => setState(() {
    _editing = null;
    _error = null;
  });

  Future<bool> _saveName({String? openId, bool close = false}) async {
    final editing = _editing;
    if (editing == null || _busy) return false;
    if (_name.text.trim().isEmpty) {
      _cancelEdit();
      if (openId != null) {
        await _open(openId);
      } else if (close) {
        Navigator.of(context).pop();
      }
      return true;
    }
    final error = _editingGone
        ? null
        : _library.nameError(_name.text, editing.parentId, exceptId: editing.id, isFolder: editing.isFolder);
    if (error != null) {
      setState(() => _error = error);
      _nameFocus.requestFocus();
      return false;
    }
    final file = editing.copyWith(name: _name.text.trim());
    final isNew = _isNew;
    final saved = await _save(
      () => isNew ? widget.controller.create(file, open: openId == null) : widget.controller.rename(file.id, file.name),
    );
    if (!mounted) return false;
    if (!saved) {
      if (_editingGone) {
        setState(() => _editing = null);
      } else {
        _nameFocus.requestFocus();
      }
      return false;
    }
    setState(() => _editing = null);
    if (openId != null) {
      await _open(openId);
    } else if (close || isNew && !file.isFolder) {
      Navigator.of(context).pop();
    }
    return true;
  }

  Future<void> _open(String id) async {
    if (_editing != null) {
      await _saveName(openId: id);
      return;
    }
    final opened = await _save(
      () => widget.controller.openCanvas(id),
      failure: 'Could not open canvas. Your current canvas is still open.',
    );
    if (!opened || !mounted) return;
    Navigator.of(context).pop();
  }

  Future<bool> _commitPendingEdit() async {
    final editing = _editing;
    if (editing == null) return true;
    final empty = _name.text.trim().isEmpty;
    final opensCanvas = !editing.isFolder && _isNew;
    return await _saveName() && (empty || !opensCanvas) && mounted;
  }

  Future<void> _toggle(String id) async {
    if (!await _commitPendingEdit()) return;
    setState(() {
      if (!_expanded.remove(id)) _expanded.add(id);
    });
  }

  Future<void> _createAfterEdit({required bool folder, String? parentId}) async {
    if (await _commitPendingEdit()) _create(folder: folder, parentId: parentId);
  }

  Future<void> _createDemo() async {
    if (!kDebugMode || _busy || !await _commitPendingEdit() || !mounted) return;
    if (await _save(() => createDemo(widget.controller)) && mounted) Navigator.of(context).pop();
  }

  void _close() {
    if (_editing != null) {
      unawaited(_saveName(close: true));
    } else if (!_busy) {
      Navigator.of(context).pop();
    }
  }

  (String?, String?) _destination(String sourceId, String targetId, TreeDropPosition position) {
    final target = _library.file(targetId);
    if (position == TreeDropPosition.inside) return (target.id, null);
    if (position == TreeDropPosition.before) return (target.parentId, target.id);
    final siblings = _library.files.where((file) => file.parentId == target.parentId && file.id != sourceId).toList();
    final index = siblings.indexWhere((file) => file.id == targetId);
    return (target.parentId, index + 1 < siblings.length ? siblings[index + 1].id : null);
  }

  CanvasLibrary _movedLibrary(String sourceId, String targetId, TreeDropPosition position) {
    final (parentId, beforeId) = _destination(sourceId, targetId, position);
    return _library.move(sourceId, parentId: parentId, beforeId: beforeId);
  }

  bool _canMove(String sourceId, String targetId, TreeDropPosition position) {
    try {
      return !identical(_movedLibrary(sourceId, targetId, position), _library);
    } on FormatException {
      return false;
    }
  }

  Future<void> _move(String sourceId, String targetId, TreeDropPosition position) async {
    if (_busy || _editing != null) return;
    CanvasLibrary next;
    try {
      next = _movedLibrary(sourceId, targetId, position);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    if (identical(next, _library)) return;
    final (parentId, beforeId) = _destination(sourceId, targetId, position);
    if (!await _save(() => widget.controller.move(sourceId, parentId: parentId, beforeId: beforeId)) || !mounted) {
      return;
    }
    if (position == TreeDropPosition.inside) setState(() => _expanded.add(targetId));
  }

  Future<bool> _save(
    Future<void> Function() operation, {
    String failure = 'Could not save changes. Please try again.',
  }) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await operation();
      if (!mounted) return false;
      setState(() {
        _error = null;
      });
      return true;
    } on LibraryRefusal catch (error) {
      if (mounted) setState(() => _error = error.message);
      return false;
    } on Object catch (error, stackTrace) {
      debugPrint('Canvas file picker save failed: $error');
      debugPrint('Canvas file picker save stack:\n$stackTrace');
      if (mounted) setState(() => _error = failure);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(LibraryEntry file) async {
    // Another window may save newer work while the question is open.
    final seen = widget.controller.see()..ignore();
    final confirmed = await showConfirmation(
      context,
      title: 'Delete “${file.name}”?',
      content: Text(file.isFolder ? 'This deletes the folder and all its canvases.' : 'This canvas will be deleted.'),
      action: 'Delete',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    final openId = widget.controller.openId;
    if (!await _save(() async => await widget.controller.delete(file.id, seen: await seen)) || !mounted) return;
    setState(() => _editing = null);
    if (widget.controller.openId != openId) Navigator.of(context).pop();
  }

  // ---------- Rendering ----------

  List<FileTreeNode> _nodes(String? parentId) {
    final files = [..._library.files];
    if (_isNew && _editing != null) files.add(_editing!);
    return [
      for (final file in files.where((file) => file.parentId == parentId))
        FileTreeNode(
          id: file.id,
          name: file.name,
          type: file.isFolder ? FileTreeNodeType.folder : FileTreeNodeType.file,
          children: file.isFolder ? _nodes(file.id) : const [],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !_busy && _editing == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _editing != null && !_busy) unawaited(_saveName(close: true));
    },
    child: SurfaceDialog(
      child: AbsorbPointer(
        absorbing: _busy,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            if (_editing != null) unawaited(_saveName());
          },
          child: FileTreePopup(
            enabled: !_busy,
            nodes: _nodes(null),
            selectedId: _library.find(widget.controller.openId)?.id,
            expandedIds: _expanded,
            editingId: _editing?.id,
            error: _error,
            editor: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _cancelEdit,
              },
              child: TextField(
                controller: _name,
                focusNode: _nameFocus,
                autofocus: true,
                style: BTheme.of(context).typo.body,
                decoration: const InputDecoration(
                  hintText: 'Name',
                  filled: false,
                  contentPadding: EdgeInsets.symmetric(vertical: 5),
                  border: InputBorder.none,
                ),
                onSubmitted: (_) => _saveName(),
              ),
            ),
            onSelect: (node) => _open(node.id),
            onToggle: (node) => _toggle(node.id),
            canMove: _canMove,
            onMove: _move,
            onNewFile: () => _createAfterEdit(folder: false),
            onNewFolder: () => _createAfterEdit(folder: true),
            onDemo: kDebugMode ? _createDemo : null,
            onClose: _close,
            actionsFor: (node) {
              final file = _library.find(node.id);
              if (file == null) return [];
              return [
                if (file.isFolder) ...[
                  ContextMenuAction(
                    label: 'New canvas',
                    icon: LucideIcons.filePlus,
                    onPressed: () => _createAfterEdit(folder: false, parentId: file.id),
                  ),
                  ContextMenuAction(
                    label: 'New folder',
                    icon: LucideIcons.folderPlus,
                    onPressed: () => _createAfterEdit(folder: true, parentId: file.id),
                  ),
                ] else
                  ContextMenuAction(
                    label: 'Copy link',
                    icon: LucideIcons.link,
                    onPressed: widget.copyLinkFor?.call(file.id),
                  ),
                ContextMenuAction(
                  label: 'Rename',
                  icon: LucideIcons.pencil,
                  onPressed: () async {
                    if (await _commitPendingEdit()) _edit(_library.find(file.id) ?? file);
                  },
                ),
                ContextMenuAction(
                  label: 'Delete',
                  icon: BIcons.delete,
                  destructive: true,
                  onPressed: () async {
                    if (await _commitPendingEdit()) await _delete(_library.find(file.id) ?? file);
                  },
                ),
              ];
            },
          ),
        ),
      ),
    ),
  );
}
