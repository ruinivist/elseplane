// Collects and validates the commit message for the current canvas.
// Opened by the GitHub workflow before publishing the captured canvas.

import 'package:elseplane/github/github_api.dart';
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
    builder: (context) => SurfaceDialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                child: Form(
                  key: formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Commit current canvas', style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 16),
                      Text('$repository · $branch'),
                      Text('To: $newPath'),
                      const SizedBox(height: 16),
                      ExcludeSemantics(
                        child: Text('Commit message', style: Theme.of(context).textTheme.labelLarge),
                      ),
                      const SizedBox(height: BSpacing.tight),
                      Semantics(
                        label: 'Commit message',
                        child: TextFormField(
                          key: const ValueKey('github-commit-message'),
                          autofocus: true,
                          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'[\r\v\f\u0085\u2028\u2029]'))],
                          validator: (value) =>
                              isValidGitHubCommitMessage(value ?? '') ? null : 'A commit message is required.',
                          onSaved: (value) => submittedValue = value ?? '',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: BSpacing.related,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  FilledButton(onPressed: () => submit(context), child: const Text('Commit')),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
