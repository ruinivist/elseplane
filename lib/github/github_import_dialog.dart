// Presents the cancellable and saving phases of a GitHub repository import.

import 'package:elseplane/github/github_sync.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showGitHubImportDialog(
  BuildContext context, {
  required GitHubSync sync,
  required GitHubImport attempt,
}) async {
  await showScaleDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _GitHubImportDialog(sync: sync, attempt: attempt),
  );
}

class _GitHubImportDialog extends StatelessWidget {
  const _GitHubImportDialog({required this.sync, required this.attempt});

  final GitHubSync sync;
  final GitHubImport attempt;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final theme = BTheme.of(context);
      final phase = attempt.phase;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => _dismiss(context),
        },
        child: PopScope<void>(
          canPop: phase != GitHubImportPhase.saving,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) sync.closeImport(attempt);
          },
          child: SurfaceConfirmationDialog(
            key: const ValueKey('github-import-dialog'),
            title: SizedBox(
              // The dialog keeps its width from step to step.
              width: SurfaceConfirmationDialog.maxContentWidth,
              child: Row(
                children: [
                  const Expanded(child: Text('Import from GitHub')),
                  IconButton(
                    key: const ValueKey('github-import-close'),
                    tooltip: 'Close',
                    onPressed: phase == GitHubImportPhase.saving ? null : () => _dismiss(context),
                    style: BSizes.compactIconButtonStyle,
                    icon: const Icon(LucideIcons.x),
                  ),
                ],
              ),
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (phase != GitHubImportPhase.result) ...[
                  Text(
                    '${attempt.destination.owner}/${attempt.destination.repository} · ${attempt.destination.branch}',
                  ),
                  const SizedBox(height: BSpacing.group),
                ],
                _phaseContent(theme, phase),
              ],
            ),
            actions: _actions(context, phase),
          ),
        ),
      );
    },
  );

  Widget _phaseContent(BTheme theme, GitHubImportPhase phase) => switch (phase) {
    GitHubImportPhase.preparing => _progress(theme, 'Preparing import…'),
    GitHubImportPhase.confirm => _confirmation(),
    GitHubImportPhase.saving => _progress(theme, 'Saving canvases…'),
    GitHubImportPhase.result => Semantics(
      liveRegion: true,
      child: Text(attempt.result ?? 'Import could not be completed.'),
    ),
  };

  Widget _progress(BTheme theme, String message) => Row(
    children: [
      ExcludeSemantics(
        child: SizedBox.square(
          dimension: BSizes.iconMedium,
          child: CircularProgressIndicator(strokeWidth: 2, color: theme.colors.text),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(message),
        ),
      ),
    ],
  );

  Widget _confirmation() {
    final paths = attempt.overwritePaths.toList()..sort();
    final count = attempt.canvasCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$count ${count == 1 ? 'canvas' : 'canvases'} ready to import.'),
        if (paths.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Will replace ${paths.length} local ${paths.length == 1 ? 'canvas' : 'canvases'}:'),
          const SizedBox(height: 8),
          for (final path in paths) Text(path),
        ],
      ],
    );
  }

  List<Widget> _actions(BuildContext context, GitHubImportPhase phase) => switch (phase) {
    GitHubImportPhase.preparing || GitHubImportPhase.confirm => [
      TextButton(
        key: const ValueKey('github-import-cancel'),
        onPressed: () => _dismiss(context),
        child: const Text('Cancel'),
      ),
      if (phase == GitHubImportPhase.confirm)
        FilledButton(
          style: attempt.overwritePaths.isEmpty ? null : filledStyle(BTheme.of(context), danger: true),
          onPressed: () {
            if (attempt.phase != GitHubImportPhase.confirm) return;
            // This button goes away, and no other one may take its focus.
            FocusManager.instance.primaryFocus?.unfocus();
            sync.confirmImport(attempt);
          },
          child: const Text('Import canvases'),
        ),
    ],
    GitHubImportPhase.saving => const [],
    GitHubImportPhase.result => [
      TextButton(onPressed: () => _dismiss(context), child: const Text('Done')),
    ],
  };

  void _dismiss(BuildContext context) {
    if (attempt.phase == GitHubImportPhase.saving || ModalRoute.of(context)?.isCurrent != true) return;
    sync.closeImport(attempt);
    if (context.mounted) Navigator.of(context).pop();
  }
}
