// Builds GitHub sync from its workflow and its settings. github_browser.dart supplies the browser's part.

import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/github/github_sync.dart';
import 'package:elseplane/sync/github/github_sync_settings.dart';
import 'package:elseplane/sync/sync.dart';

Sync createGitHubSync(
  SyncHost host, {
  required GitHubApi api,
  required String appSlug,
  required void Function(Uri) navigate,
  required bool Function() consumeCompletion,
  required void Function(String) openLink,
}) {
  final sync = GitHubSync(
    host: host,
    api: api,
    appSlug: appSlug,
    navigate: navigate,
    consumeCompletion: consumeCompletion,
    openLink: openLink,
  );
  return Sync(
    changes: sync,
    start: sync.restore,
    settings: GitHubSyncSettings(sync: sync),
    title: () => sync.title,
    shareUriFor: sync.shareUriFor,
    dispose: sync.dispose,
  );
}
