// Imports canvases from a file or from GitHub, from preparing to the result.

import 'dart:async';

import 'package:elseplane/library/canvas_import.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Imports what [open] returns and shows it as [name]. Returns whether anything was imported.
///
/// Closing the dialog stops the import at its next step. With a GitHub [destination] it always asks before saving,
/// otherwise only before it replaces a canvas. Saving runs inside [whileSaving].
Future<bool> showImportDialog(
  BuildContext context, {
  required LibraryController library,
  required String name,
  required Future<TransferSource> Function(bool Function() isCurrent) open,
  required Future<void> Function(Future<void> Function() save) whileSaving,
  GitHubDestination? destination,
}) async {
  var imported = false;
  await showScaleDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _ImportDialog(
      library: library,
      name: name,
      open: open,
      whileSaving: whileSaving,
      destination: destination,
      onImported: () => imported = true,
    ),
  );
  return imported;
}

enum _Phase { preparing, confirm, saving, result }

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({
    required this.library,
    required this.name,
    required this.open,
    required this.whileSaving,
    required this.destination,
    required this.onImported,
  });

  final LibraryController library;
  final String name;
  final Future<TransferSource> Function(bool Function() isCurrent) open;
  final Future<void> Function(Future<void> Function() save) whileSaving;
  final GitHubDestination? destination;
  final VoidCallback onImported;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  _Phase _phase = _Phase.preparing;

  /// Set at once, while the dialog is still on screen for its closing animation.
  var _closed = false;
  bool get _isOpen => mounted && !_closed;

  late TransferImport _source;
  late SeenLibrary _seen;
  late ImportPlan _plan;

  /// Whether the library changed after the person agreed. From then on the dialog always asks before it saves.
  var _changed = false;

  /// The reason by path. Planning again may skip the same file again.
  final _skipped = <String, String>{};
  late String _result;

  /// Takes the focus of a button that goes away, so that no other button gets it and Escape still works.
  final _focus = FocusNode(debugLabel: 'Import dialog', skipTraversal: true);

  // ---------- Import ----------

  @override
  void initState() {
    super.initState();
    unawaited(_run(_prepare));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Ends in the result if [step] fails.
  Future<void> _run(Future<void> Function() step) async {
    try {
      await step();
    } on Object catch (error) {
      if (!_isOpen) return;
      debugPrint('Import failed: $error');
      final saving = _phase == _Phase.saving;
      final reason = switch (error) {
        TransferException(:final message) || FormatException(:final message) => message,
        _ => saving ? 'Library save failed' : 'Could not prepare the import. Try again.',
      };
      _finish([if (saving) 'Imported canvases were not saved.', reason]);
    }
  }

  Future<void> _prepare() async {
    _source = await decodeTransfer(
      await widget.open(() => _isOpen),
      maxConcurrentReads: widget.destination == null ? 1 : 8,
      isCurrent: () => _isOpen,
    );
    _skip(_source.skipped);
    await _preview();
  }

  /// Saves right away if there is nothing to ask.
  Future<void> _preview() async {
    _seen = await seeBeforeImport(widget.library);
    if (!_isOpen) return;
    _plan = planImport(_seen.library, (documents: _source.canvases, directories: _source.directories));
    _skipped.clear();
    _skip(_source.skipped);
    _skip(_plan.skipped);
    if (_plan.canvases.isEmpty && _plan.library.files.length == _seen.library.files.length) {
      _finish(['No canvases to import.']);
    } else if (_changed || widget.destination != null || _plan.replaced.isNotEmpty) {
      setState(() => _phase = _Phase.confirm);
    } else {
      await _save();
    }
  }

  Future<void> _save() async {
    _focus.requestFocus();
    setState(() => _phase = _Phase.saving);
    try {
      await widget.whileSaving(() async {
        _plan = await applyImport(widget.library, _source, _plan, seen: _seen, destination: widget.destination);
      });
    } on CanvasChanged {
      if (!_isOpen) return;
      _changed = true;
      setState(() => _phase = _Phase.preparing);
      return await _preview();
    }
    widget.onImported();
    _skip(_plan.skipped);
    _finish(['Imported ${_canvases(_plan.canvases.length)}.']);
  }

  void _skip(List<TransferIssue> issues) => _skipped.addAll({for (final issue in issues) issue.path: issue.reason});

  void _finish(List<String> lines) {
    if (!_isOpen) return;
    const shown = 10;
    setState(() {
      _phase = _Phase.result;
      _result = [
        ...lines,
        if (_skipped.isNotEmpty) 'Skipped:',
        for (final MapEntry(key: path, value: reason) in _skipped.entries.take(shown)) '$path: $reason',
        if (_skipped.length > shown) 'and ${_skipped.length - shown} more',
      ].join('\n');
    });
  }

  String _canvases(int count, [String kind = '']) => '$count $kind${count == 1 ? 'canvas' : 'canvases'}';

  void _dismiss() {
    if (_phase == _Phase.saving || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop();
  }

  // ---------- Layout ----------

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): _dismiss},
    child: Focus(
      focusNode: _focus,
      child: PopScope<void>(
        canPop: _phase != _Phase.saving,
        onPopInvokedWithResult: (didPop, _) => _closed |= didPop,
        child: SurfaceConfirmationDialog(
          key: const ValueKey('import-dialog'),
          title: SizedBox(
            // The dialog keeps its width from step to step.
            width: SurfaceConfirmationDialog.maxContentWidth,
            child: Row(
              children: [
                Expanded(child: Text(widget.destination == null ? 'Import from file' : 'Import from GitHub')),
                IconButton(
                  key: const ValueKey('import-close'),
                  tooltip: 'Close',
                  onPressed: _phase == _Phase.saving ? null : _dismiss,
                  style: BSizes.compactIconButtonStyle,
                  icon: const Icon(LucideIcons.x),
                ),
              ],
            ),
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_phase != _Phase.result) ...[
                Text(widget.name),
                const SizedBox(height: BSpacing.group),
              ],
              switch (_phase) {
                _Phase.preparing => _progress('Preparing import…'),
                _Phase.confirm => _confirmation(),
                _Phase.saving => _progress('Saving canvases…'),
                _Phase.result => Semantics(liveRegion: true, child: Text(_result)),
              },
            ],
          ),
          actions: switch (_phase) {
            _Phase.preparing || _Phase.confirm => [
              TextButton(key: const ValueKey('import-cancel'), onPressed: _dismiss, child: const Text('Cancel')),
              if (_phase == _Phase.confirm)
                FilledButton(
                  style: _plan.replaced.isEmpty ? null : filledStyle(BTheme.of(context), danger: true),
                  onPressed: () {
                    // A second click may arrive before the button goes away.
                    if (_phase == _Phase.confirm) unawaited(_run(_save));
                  },
                  child: const Text('Import canvases'),
                ),
            ],
            _Phase.saving => const [],
            _Phase.result => [TextButton(onPressed: _dismiss, child: const Text('Done'))],
          },
        ),
      ),
    ),
  );

  Widget _progress(String message) => Row(
    children: [
      ExcludeSemantics(
        child: SizedBox.square(
          dimension: BSizes.iconMedium,
          child: CircularProgressIndicator(strokeWidth: 2, color: BTheme.of(context).colors.text),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Semantics(liveRegion: true, child: Text(message)),
      ),
    ],
  );

  Widget _confirmation() {
    final replaced = _plan.replaced.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_changed) ...[
          const Text('Your canvases changed in the meantime. Check the import again.'),
          const SizedBox(height: 16),
        ],
        Text('${_canvases(_plan.canvases.length)} ready to import.'),
        if (replaced.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Will replace ${_canvases(replaced.length, 'local ')}:'),
          const SizedBox(height: 8),
          for (final path in replaced) Text(path),
        ],
      ],
    );
  }
}
