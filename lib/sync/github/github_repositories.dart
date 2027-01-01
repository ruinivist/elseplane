// Finds the GitHub App installations and repositories an account can use, and checks the one it chooses.

import 'dart:async';

import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/github/github_share_link.dart' show isValidGitHubBranch, isValidGitHubRepositoryName;
import 'package:elseplane/sync/github/github_transfers.dart';
import 'package:http/http.dart' as http;

const Duration _discoveryTimeout = Duration(seconds: 60);

final class GitHubDefaultBranchChanged extends GitHubApiException {
  const GitHubDefaultBranchChanged()
    : super(
        'The repository default branch changed. Refresh and reselect the repository.',
        kind: GitHubErrorKind.invalidData,
      );
}

final class GitHubInstallation {
  const GitHubInstallation({
    required this.id,
    required this.accountLogin,
    required this.managementUri,
    required this.contentsPermission,
  });

  factory GitHubInstallation._parse(Map<String, dynamic> json) {
    if (json
        case {
          'id': final int id && > 0,
          'account': {'login': final String login},
          'permissions': {'contents': final String contents && ('read' || 'write')},
          'html_url': final String url,
        }
        when isValidGitHubRepositoryName(login)) {
      final personal = 'https://github.com/settings/installations/$id';
      final organization = 'https://github.com/organizations/$login/settings/installations/$id';
      if (url != personal && url.toLowerCase() != organization.toLowerCase()) {
        invalidGitHubData('GitHub returned an unsafe installation management URL');
      }
      return GitHubInstallation(
        id: id,
        accountLogin: login,
        managementUri: Uri.parse(url),
        contentsPermission: contents,
      );
    }
    invalidGitHubData('Invalid GitHub installation');
  }

  final int id;
  final String accountLogin;
  final Uri managementUri;
  final String contentsPermission;

  bool get canReadContents => contentsPermission == 'read' || contentsPermission == 'write';
  bool get canWriteContents => contentsPermission == 'write';

  Record get _details => (accountLogin, managementUri, contentsPermission);
}

final class GitHubRepository {
  const GitHubRepository({
    required this.installationId,
    required this.id,
    required this.owner,
    required this.name,
    required this.isPrivate,
    required this.defaultBranch,
    required this.canPull,
    required this.canPush,
    required this.archived,
    required this.disabled,
    this.visibility,
  });

  factory GitHubRepository._parse(Map<String, dynamic> json, int installationId) {
    if (json
        case {
          'id': final int id && > 0,
          'owner': {'login': final String owner},
          'name': final String name,
          'full_name': final String fullName,
          'private': final bool isPrivate,
          'default_branch': final String defaultBranch,
          'permissions': {'pull': final bool canPull, 'push': final bool canPush},
          'archived': final bool archived,
          'disabled': final bool disabled,
        }
        when isValidGitHubRepositoryName(owner) &&
            isValidGitHubRepositoryName(name) &&
            fullName == '$owner/$name' &&
            isValidGitHubBranch(defaultBranch)) {
      final visibility = json['visibility'];
      return GitHubRepository(
        installationId: installationId,
        id: id,
        owner: owner,
        name: name,
        isPrivate: isPrivate,
        visibility: visibility is String ? visibility : null,
        defaultBranch: defaultBranch,
        canPull: canPull,
        canPush: canPush,
        archived: archived,
        disabled: disabled,
      );
    }
    invalidGitHubData('Invalid GitHub repository');
  }

  final int installationId;
  final int id;
  final String owner;
  final String name;
  final bool isPrivate;
  final String? visibility;
  final String defaultBranch;
  final bool canPull;
  final bool canPush;
  final bool archived;
  final bool disabled;

  String get fullName => '$owner/$name';

  /// What must match when GitHub lists a repository twice. Two installations may share one.
  Record get _details => (owner, name, isPrivate, visibility, defaultBranch, canPull, canPush, archived, disabled);
}

extension GitHubRepositories on GitHubApi {
  Future<({List<GitHubInstallation> installations, List<GitHubRepository> repositories})> discoverRepositories({
    void Function(GitHubAccount)? onAccount,
  }) async {
    final timedOut = Completer<void>();
    final deadline = Timer(_discoveryTimeout, timedOut.complete);
    try {
      final (:token, :account, reuseUntil: _) = await session(cancelled: timedOut.future);
      onAccount?.call(account);
      final installations = <int, GitHubInstallation>{};
      await for (final json in _list(
        const ['user', 'installations'],
        'installations',
        token: token,
        changed: 'GitHub installation pagination changed during discovery',
        cancelled: timedOut.future,
      )) {
        final installation = GitHubInstallation._parse(json);
        final known = installations.putIfAbsent(installation.id, () => installation);
        if (known._details != installation._details) {
          invalidGitHubData('GitHub returned inconsistent installation details');
        }
      }
      final sortedInstallations = installations.values.toList()
        ..sort((left, right) {
          final folded = left.accountLogin.toLowerCase().compareTo(right.accountLogin.toLowerCase());
          return folded != 0 ? folded : left.id.compareTo(right.id);
        });

      final repositories = <int, GitHubRepository>{};
      for (final installation in sortedInstallations) {
        await for (final json in _list(
          _repositoriesPath(installation.id),
          'repositories',
          token: token,
          changed: 'GitHub repository pagination changed during discovery',
          cancelled: timedOut.future,
        )) {
          final repository = GitHubRepository._parse(json, installation.id);
          final known = repositories.putIfAbsent(repository.id, () => repository);
          if (known._details != repository._details) {
            invalidGitHubData('GitHub returned inconsistent repository details');
          }
        }
      }
      final sortedRepositories = repositories.values.toList()
        ..sort((left, right) {
          final folded = left.fullName.toLowerCase().compareTo(right.fullName.toLowerCase());
          return folded != 0 ? folded : left.fullName.compareTo(right.fullName);
        });
      return (
        installations: List<GitHubInstallation>.unmodifiable(sortedInstallations),
        repositories: List<GitHubRepository>.unmodifiable(sortedRepositories),
      );
    } on http.RequestAbortedException {
      throw const GitHubApiException(
        'Repository discovery took too long. Refresh to try again.',
        kind: GitHubErrorKind.network,
      );
    } finally {
      deadline.cancel();
    }
  }

  /// Checks that [selected] is unchanged, readable and not empty before it is saved as the destination.
  Future<GitHubDestination> resolveRepository(GitHubRepository selected) async {
    final (:token, :account, reuseUntil: _) = await session();
    GitHubRepository? current;
    await for (final json in _list(
      _repositoriesPath(selected.installationId),
      'repositories',
      token: token,
      changed: 'GitHub repository pagination changed during verification',
    )) {
      final repository = GitHubRepository._parse(json, selected.installationId);
      if (repository.id != selected.id) continue;
      current = repository;
      break;
    }
    if (current == null) {
      throw const GitHubApiException(
        'This repository is no longer available through the selected GitHub App installation.',
        kind: GitHubErrorKind.permissionDenied,
      );
    }
    if (selected.fullName != current.fullName) {
      invalidGitHubData('Repository identity changed. Refresh and choose the repository again.');
    }
    if (selected.defaultBranch != current.defaultBranch) throw const GitHubDefaultBranchChanged();
    if (!current.canPull) {
      throw const GitHubApiException(
        'You do not have permission to read this repository.',
        kind: GitHubErrorKind.permissionDenied,
      );
    }
    final destination = GitHubDestination(
      accountId: account.id,
      repositoryId: current.id,
      owner: current.owner,
      repository: current.name,
      branch: current.defaultBranch,
    );
    await GitHubBranch(this, destination, token).head();
    return destination;
  }

  List<String> _repositoriesPath(int installationId) => ['user', 'installations', '$installationId', 'repositories'];

  /// Yields the items under [key] from every page, until they add up to the total that GitHub declares.
  ///
  /// It counts pages itself and never follows a link from a response, because each request carries the token. Fails
  /// with [changed] if the total changes between pages.
  Stream<Map<String, dynamic>> _list(
    List<String> path,
    String key, {
    required String token,
    required String changed,
    Future<void>? cancelled,
  }) async* {
    final error = 'Invalid GitHub $key response';
    int? total;
    var received = 0;
    for (var page = 1; total == null || received < total; page++) {
      final response = await send(
        'GET',
        path,
        token: token,
        query: {'per_page': '100', 'page': '$page'},
        cancelled: cancelled,
      );
      final body = decodeGitHubJson<Map<String, dynamic>>(response, error);
      final count = body['total_count'];
      final items = body[key];
      if (count is! int || items is! List || items.any((item) => item is! Map<String, dynamic>)) {
        invalidGitHubData(error);
      }
      if (count != (total ??= count)) invalidGitHubData(changed);
      received += items.length;
      if (received > count || (items.isEmpty && received < count)) {
        invalidGitHubData('GitHub returned incomplete pagination metadata');
      }
      yield* Stream.fromIterable(items.cast<Map<String, dynamic>>());
    }
  }
}
