// Owns the GitHub workflows for one Workspace lifetime.
// Connects the session and transfers to Sync settings and the canvas title.

import 'dart:async';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/github/github_commit_dialog.dart';
import 'package:elseplane/sync/github/github_controller.dart';
import 'package:elseplane/sync/github/github_installation.dart';
import 'package:elseplane/sync/github/github_repositories.dart';
import 'package:elseplane/sync/github/github_share_link.dart';
import 'package:elseplane/sync/github/github_transfers.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/widgets.dart';

// ---------- Workspace workflow ----------

class GitHubSync extends ChangeNotifier {
  GitHubSync({
    required GitHubApi api,
    required this.library,
    required this.attachments,
    required this.notifications,
    required this.whileBlocked,
    required this.mayLeave,
    required this.showImport,
    required String appSlug,
    required this.navigate,
    required this.consumeCompletion,
    required this.openLink,
  }) : session = GitHubController(api),
       installUri = gitHubAppInstallationUri(appSlug) {
    session.addListener(_sessionChanged);
  }

  final GitHubController session;
  final LibraryController library;
  final Attachments attachments;
  final NotificationController notifications;

  /// Blocks the canvas while an action runs.
  final Future<void> Function(Future<void> Function() action) whileBlocked;

  /// Whether nothing would be cut off by leaving the page. Otherwise tells the person why.
  final bool Function() mayLeave;

  /// Opens the import dialog and returns once it is closed. The dialog calls `open` for the source.
  final Future<void> Function(
    GitHubDestination destination,
    Future<TransferSource> Function(bool Function() isCurrent) open,
  )
  showImport;
  final Uri installUri;
  final void Function(Uri) navigate;
  final bool Function() consumeCompletion;
  final void Function(String) openLink;

  // ---------- State ----------

  var _disposed = false;
  var _refreshRequired = false;
  var _commitInProgress = false;
  String? _progress;
  String? message;
  var _importing = false;
  var _uncommitted = false;
  bool get uncommitted => _uncommitted;
  String? get progress => _progress;
  bool get busy => _progress != null || session.busy || _importing;
  bool get commitInProgress => _commitInProgress;
  GitHubDestination? get destination {
    final saved = library.library.githubDestination;
    return saved != null && saved.accountId == session.account?.id ? saved : null;
  }

  GitHubRepository? get repository {
    final saved = destination;
    return saved == null
        ? null
        : session.repositories
              .where(
                (repo) => repo.id == saved.repositoryId && repo.owner == saved.owner && repo.name == saved.repository,
              )
              .firstOrNull;
  }

  GitHubInstallation? _installation(GitHubRepository repo) =>
      session.installations.where((installation) => installation.id == repo.installationId).firstOrNull;

  bool get canSelect => !_refreshRequired && session.discoveryError == null && !session.discoveryLoading;

  GitHubRepository? get _readableRepository {
    final repo = repository;
    return canSelect &&
            repo != null &&
            repo.defaultBranch == destination?.branch &&
            repo.canPull &&
            _installation(repo)?.canReadContents == true
        ? repo
        : null;
  }

  bool get canImport => _readableRepository != null;

  bool get canCommit {
    final repo = _readableRepository;
    return repo != null && _installation(repo)!.canWriteContents && repo.canPush && !repo.archived && !repo.disabled;
  }

  bool get canCommitCurrent => uncommitted && canCommit;

  Uri? shareUriFor(String fileId) {
    if (_disposed) return null;
    final saved = destination;
    final repo = _readableRepository;
    if (saved == null || repo == null || repo.isPrivate || repo.visibility != 'public') return null;
    final baseline = library.library.find(fileId)?.githubBaseline;
    if (baseline == null || !baseline.destination.isSameBranch(saved)) return null;
    try {
      return GitHubShareLink(
        owner: saved.owner,
        repository: saved.repository,
        branch: saved.branch,
        canvasPath: baseline.path,
      ).uri;
    } on FormatException {
      return null;
    }
  }

  String? get repositoryStatus {
    if (_refreshRequired || session.discoveryLoading || session.discoveryError != null) return null;
    final saved = destination;
    if (saved == null) {
      return session.repositories.isEmpty ? 'No repositories are available. Manage GitHub access to continue.' : null;
    }
    final repo = repository;
    if (repo == null) return 'Saved repository is unavailable. Choose another repository or manage GitHub access.';
    if (repo.defaultBranch != saved.branch) {
      return 'Default branch changed from ${saved.branch} to ${repo.defaultBranch}. Reselect the repository to confirm.';
    }
    if (!canImport) return 'This repository requires Contents read access. Manage GitHub access to continue.';
    if (!canCommit) return 'This repository is read-only. You can import canvases.';
    return null;
  }

  // ---------- Session and setup ----------

  bool restore() {
    var completed = false;
    try {
      completed = consumeCompletion();
    } on Object catch (error) {
      _report(_errorMessage(error));
    }
    unawaited(session.restoreSession());
    return completed;
  }

  Future<void> connect() => _run('Connecting to GitHub…', () async {
    final authorization = await session.run(session.api.startAuthorization);
    if (_disposed) return;
    // Leaving would lose an edit made during the save. The block ends before the page goes, because the browser can
    // bring the page back exactly as it was left.
    await whileBlocked(() async {
      try {
        await library.save();
      } on Object {
        return _report('Could not save canvas. GitHub authorization was not started.');
      }
      if (!_disposed && mayLeave()) navigate(authorization);
    });
  });

  Future<void> selectRepository(int id) => _run('Checking repository…', () async {
    if (!canSelect) return;
    final account = session.account;
    final repo = session.repositories.where((repo) => repo.id == id).firstOrNull;
    if (account == null || repo == null) {
      _report('Repository access could not be verified. Refresh and reselect the repository.');
      return;
    }
    if (!repo.canPull || _installation(repo)?.canReadContents != true) {
      _report('This repository requires Contents read access. Manage GitHub access to continue.');
      return;
    }
    final selected = await session.run(() => session.api.resolveRepository(repo));
    if (_disposed) return;
    if (session.account?.id != account.id || selected.accountId != account.id) {
      _report('GitHub account changed. Reconnect to select a repository.');
      return;
    }
    try {
      await library.setGitHubDestination(selected);
    } on Object {
      _report('Could not save the repository selection. Select it again to retry.');
    }
  });

  void manageAccess(Uri uri) => openLink(uri.toString());

  Future<void> refreshRepositories() => _run('Refreshing repositories…', () async {
    await session.refreshRepositories();
    if (session.discoveryError == null) _refreshRequired = false;
  });

  Future<void> logout() => _run('Logging out…', session.logout);

  // ---------- Transfers ----------

  /// GitHub stays busy until the import dialog is closed.
  Future<void> import() async {
    final saved = destination;
    if (_disposed || busy || !canImport || saved == null) return;
    _importing = true;
    notifyListeners();
    try {
      await showImport(
        saved,
        (isCurrent) => session.watch(() => session.api.readRepository(saved, isCurrent: isCurrent)),
      );
    } finally {
      _importing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> commit(BuildContext context) async {
    if (_commitInProgress) {
      notifications.show('Wait for the current commit to finish, then try again.');
      return;
    }
    if (!canCommitCurrent) return;
    NotificationOperation? notification;
    await _run(
      'Committing canvas…',
      () async {
        final repo = _readableRepository!;
        final saved = destination!;
        final (claim, id, path, seen) = (library.claim, library.openId, library.openPath, library.captureDocument());
        final message = await showGitHubCommitDialog(
          context,
          repository: repo.fullName,
          branch: saved.branch,
          newPath: path,
        );
        if (_disposed || message == null) return;
        // Another window may have taken the canvas and given it back with other content behind the dialog.
        final unchanged =
            await library.look() &&
            library.state == OpenCanvasState.open &&
            library.openId == id &&
            (library.claim == claim || library.document.hasSameContentAs(seen));
        if (_disposed) return;
        if (!unchanged) {
          notifications.show(
            'Nothing was committed, because this canvas may have changed in another window. Check it and commit again.',
            severity: NotificationSeverity.warning,
          );
          return;
        }
        // This window may have finished an upload meanwhile.
        final document = library.captureDocument();
        final progress = notification = notifications.begin('Committing canvas…');
        final tree = await encodeTransfer(singleTransferCanvas(path, document), attachments);
        if (_disposed) return;
        final result = await session.run(
          () => session.api.commitTransfer(saved, tree, message: message),
        );
        if (_disposed) return;
        final outcome = result == null ? 'Already up to date on GitHub.' : 'Canvas committed to GitHub.';
        var feedback = outcome;
        var severity = NotificationSeverity.success;
        try {
          await library.saveGitHubBaseline(id, (destination: saved, path: path), document);
        } on Object {
          feedback = '$outcome Could not save its local sync baseline.';
          severity = NotificationSeverity.warning;
        }
        if (context.mounted) {
          progress.complete(
            feedback,
            severity: severity,
          );
        }
      },
      commitOnly: true,
      onError: (error) {
        if (!context.mounted || _disposed) return;
        final String text;
        final NotificationSeverity severity;
        final NotificationAction? action;
        if (error is GitHubUnconfirmedCommit) {
          text = 'The branch update may have succeeded. Submitting again may create a duplicate commit.';
          severity = NotificationSeverity.warning;
          action = NotificationAction(label: 'Check GitHub', onPressed: () => openLink(error.url));
        } else {
          text = _errorMessage(error);
          severity = NotificationSeverity.error;
          action = null;
        }
        if (notification case final progress?) {
          progress.complete(text, severity: severity, action: action);
        } else {
          notifications.show(text, severity: severity, action: action);
        }
      },
    );
  }

  Future<void> _run(
    String progress,
    Future<void> Function() operation, {
    bool commitOnly = false,
    void Function(Object)? onError,
  }) async {
    if (_disposed || busy) return;
    if (commitOnly) _commitInProgress = true;
    _progress = progress;
    message = null;
    notifyListeners();
    try {
      await operation();
    } on Object catch (error) {
      if (_disposed) return;
      if (error is GitHubDefaultBranchChanged) _refreshRequired = true;
      if (onError == null || error is GitHubDefaultBranchChanged) _report(_errorMessage(error));
      onError?.call(error);
    } finally {
      if (commitOnly) _commitInProgress = false;
      _progress = null;
      if (!_disposed) notifyListeners();
    }
  }

  void _report(String text) {
    if (_disposed) return;
    message = text;
    notifyListeners();
  }

  String _errorMessage(Object error) => switch (error) {
    GitHubApiException(:final message) => message,
    FormatException(:final message) => message,
    StateError(:final message) => message,
    _ => 'GitHub could not complete this action. Check your connection and try again.',
  };

  // ---------- Canvas baseline ----------

  void _sessionChanged() {
    updateCanvas();
    notifyListeners();
  }

  /// Runs on every document change, so it must stay cheap while a canvas is being dragged.
  void updateCanvas() {
    if (_disposed) return;
    final saved = destination;
    if (saved == null) {
      _setUncommitted(false);
      return;
    }
    final baseline = library.library.find(library.openId)?.githubBaseline;
    final committed = library.committed;
    // A reference never gets different bytes, so equal documents show the same pictures.
    _setUncommitted(
      baseline == null ||
          committed == null ||
          !baseline.destination.isSameBranch(saved) ||
          baseline.path != library.openPath ||
          !library.document.hasSameContentAs(committed),
    );
  }

  void _setUncommitted(bool value) {
    if (_uncommitted == value) return;
    _uncommitted = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    session.dispose();
    super.dispose();
  }
}
