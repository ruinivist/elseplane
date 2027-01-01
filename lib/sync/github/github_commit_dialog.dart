// Collects and validates the commit message for the current canvas.
// Opened by the GitHub workflow before publishing the captured canvas.

import 'package:elseplane/sync/github/github_transfers.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

// ---------- Commit dialog ----------

Future<String?> showGitHubCommitDialog(
  BuildContext context, {
  required String repository,
  required String branch,
  required String newPath,
}) async {
  final formKey = GlobalKey<FormState>();
  String? submittedValue;
  void submit(BuildContext context) {
    final form = formKey.currentState!;
    if (!form.validate()) return;
    form.save();
    Navigator.pop(context, submittedValue);
  }

  return await showScaleDialog<String>(
    context: context,
    builder: (context) => SurfaceConfirmationDialog(
      focusesContent: true,
      title: const Text('Commit current canvas'),
      content: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$repository · $branch'),
            Text('To: $newPath'),
            const SizedBox(height: BSpacing.group),
            ExcludeSemantics(child: Text('Commit message', style: BTheme.of(context).typo.label)),
            const SizedBox(height: BSpacing.tight),
            Semantics(
              label: 'Commit message',
              child: TextFormField(
                key: const ValueKey('github-commit-message'),
                autofocus: true,
                inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\r\v\f\u0085\u2028\u2029]'))],
                validator: (value) => isValidGitHubCommitMessage(value ?? '') ? null : 'A commit message is required.',
                onSaved: (value) => submittedValue = value ?? '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => submit(context), child: const Text('Commit')),
      ],
    ),
  );
}
