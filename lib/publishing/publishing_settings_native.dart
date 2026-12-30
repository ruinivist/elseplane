// The Sync section observes workspace jobs; closing Settings never cancels a push.
import 'package:elseplane/publishing/git_repository_native.dart';
import 'package:elseplane/publishing/mirror_native.dart';
import 'package:elseplane/publishing/publisher_native.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class PublishingSettings extends StatelessWidget {
  const PublishingSettings({required this.publisher, super.key});

  final NativePublisher publisher;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: publisher,
    builder: (context, _) {
      final enabled = publisher.available;
      final label = BTheme.of(context).typo.label;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Library publishing', style: label),
          const SizedBox(height: 8),
          const Text('Mirror saved canvases and images to a folder. Git commits and pushes are manual.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: enabled && publisher.root != null
                    ? () => publisher.configure(null, useGit: false, confirm: (_, _) async => true)
                    : null,
                child: const Text('Off'),
              ),
              OutlinedButton(
                onPressed: enabled ? () => _choose(context, git: false) : null,
                child: const Text('Folder'),
              ),
              OutlinedButton(
                onPressed: enabled ? () => _choose(context, git: true) : null,
                child: const Text('Git repository'),
              ),
            ],
          ),
          if (publisher.output case final output?) ...[
            const SizedBox(height: 16),
            Text(
              publisher.paused
                  ? 'Needs attention'
                  : publisher.busy
                  ? 'Updating…'
                  : 'Up to date',
              style: label,
            ),
            SelectableText(output),
            if (publisher.destination case final destination?) Text(destination),
            if (publisher.problem case final problem?)
              Text(problem, style: BTheme.of(context).typo.body.copyWith(color: BTheme.of(context).colors.danger)),
            if (publisher.conflict case final conflict?) ...[
              Text(conflict.summary),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(onPressed: publisher.dismissConflict, child: const Text('Not now')),
                  TextButton(onPressed: () => _open(context, output), child: const Text('Open folder')),
                  TextButton(
                    onPressed: enabled ? () => _overwrite(context, conflict) : null,
                    style: controlStyle(BTheme.of(context), danger: true),
                    child: const Text('Overwrite mirror'),
                  ),
                ],
              ),
            ],
            if (publisher.paused) TextButton(onPressed: enabled ? publisher.retry : null, child: const Text('Retry')),
            if (publisher.git) ...[
              const SizedBox(height: 12),
              if (publisher.pushing)
                const Text('Pushing… You can close Settings.')
              else if (publisher.pending case final oid?) ...[
                Text('Push not confirmed for $oid'),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: enabled ? () => _forget(context, oid) : null,
                      child: const Text('Clear retry'),
                    ),
                    FilledButton(
                      onPressed: enabled && !publisher.paused ? publisher.retryPush : null,
                      child: const Text('Retry push'),
                    ),
                  ],
                ),
              ] else
                FilledButton(
                  onPressed: enabled && !publisher.paused
                      ? () => publisher.publish((preview) => _review(context, preview))
                      : null,
                  child: const Text('Commit & Push'),
                ),
            ],
          ],
          if (publisher.message case final message?) ...[
            const SizedBox(height: 12),
            Text(message),
          ],
        ],
      );
    },
  );

  Future<void> _choose(BuildContext context, {required bool git}) async {
    String? path;
    try {
      path = await getDirectoryPath(confirmButtonText: git ? 'Select repository' : 'Select folder');
    } on Object {
      publisher.report('Could not open the directory picker.');
      return;
    }
    if (path == null || !context.mounted) return;
    await publisher.configure(
      path,
      useGit: git,
      confirm: (output, target) async {
        if (!context.mounted) return false;
        return await _confirm(
          context,
          'Mirror the whole library?',
          'All saved canvases and referenced attachments, including future additions, will be copied to:\n\n$output'
              '${target == null ? '' : '\n\n$target\nOnly use a trusted repository. Git can run hooks and use your system credentials.'}',
          'Enable mirror',
        );
      },
    );
  }

  Future<void> _open(BuildContext context, String path) async {
    try {
      if (await launchUrl(Uri.directory(path))) return;
    } on Object {
      // Report the same failure when no application can open this URI.
    }
    if (context.mounted) publisher.report('Could not open $path.');
  }

  Future<void> _overwrite(BuildContext context, MirrorConflict conflict) async {
    final confirmed = await _confirm(
      context,
      'Overwrite mirror?',
      'External changes will be lost. Restore the saved library at ${publisher.output}:\n\n${conflict.summary}',
      'Overwrite mirror',
      danger: true,
    );
    if (confirmed && context.mounted) await publisher.retry(overwrite: conflict);
  }

  Future<void> _forget(BuildContext context, String oid) async {
    if (await _confirm(
          context,
          'Clear retry?',
          'Keep local commit $oid. Review the current branch again before publishing.',
          'Clear retry',
        ) &&
        context.mounted) {
      await publisher.forgetPush(oid);
    }
  }

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String body,
    String action, {
    bool danger = false,
  }) async =>
      await showScaleDialog<bool>(
        context: context,
        builder: (context) => SurfaceConfirmationDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              style: danger ? filledStyle(BTheme.of(context), danger: true) : null,
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<String?> _review(BuildContext context, GitPreview preview) async {
    if (!context.mounted) return null;
    final commit = preview.changes.isNotEmpty;
    final key = GlobalKey<FormState>();
    var message = 'Update Elseplane library';
    return await showScaleDialog<String>(
      context: context,
      builder: (context) => SurfaceConfirmationDialog(
        focusesContent: commit,
        title: Text(commit ? 'Commit & Push' : 'Push existing commits'),
        content: Form(
          key: key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${publisher.root}\n${publisher.destination}'),
              const SizedBox(height: 12),
              const Text('Pushing also publishes earlier unpushed commits on this branch.'),
              if (commit) ...[
                const SizedBox(height: 12),
                Text(preview.summary),
                const SizedBox(height: BSpacing.panel),
                ExcludeSemantics(child: Text('Commit message', style: BTheme.of(context).typo.label)),
                const SizedBox(height: BSpacing.tight),
                Semantics(
                  label: 'Commit message',
                  child: TextFormField(
                    autofocus: true,
                    initialValue: message,
                    onChanged: (value) => message = value.trim(),
                    validator: (value) => (value ?? '').trim().isEmpty ? 'Enter a commit message.' : null,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(context, message);
            },
            child: Text(commit ? 'Commit & Push' : 'Push'),
          ),
        ],
      ),
    );
  }
}
