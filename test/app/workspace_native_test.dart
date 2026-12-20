@TestOn('vm')
library;

import 'package:elseplane/app/app.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/github/github_sync_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../canvas/test_helpers.dart';

void main() {
  testWidgets('Linux shows the Sync notice without configuring GitHub or offering actions', (tester) async {
    await tester.pumpWidget(
      ElseplaneApp(
        libraryStore: TestLibraryStore(),
        attachmentStore: TestAttachmentStore(),
        githubMediatorUrl: Uri.parse('https://mediator.example'),
        githubAppSlug: 'test-app',
        consumeGitHubCompletion: () => fail('Unexpected GitHub completion check'),
        createShareHttpClient: () => fail('Unexpected share client'),
      ),
    );
    await tester.pumpAndSettle();
    final page = tester.widget<CanvasPage>(find.byType(CanvasPage));
    expect(page.onTitleAction, isNull);
    expect(page.showTitleActionWithoutHover, isFalse);
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(find.text('GitHub Sync is not supported on Linux yet.'), findsOneWidget);
    expect(find.byType(GitHubSyncSettings), findsNothing);
    for (final action in ['Sign in with GitHub', 'Repository', 'Import from GitHub', 'Commit', 'Copy share link']) {
      expect(find.text(action), findsNothing);
    }
  });
}
