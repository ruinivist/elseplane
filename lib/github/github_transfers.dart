// Reads a repository branch for an import and commits canvases to it.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/github/github_share_link.dart' show isValidGitHubBranch, isValidGitHubRepositoryName;
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/portable_paths.dart';
import 'package:http/http.dart' as http;

final class GitHubConflict extends GitHubApiException {
  const GitHubConflict(super.message, {this.path}) : super(kind: GitHubErrorKind.conflict);

  final String? path;
}

/// The commit exists, but GitHub did not confirm that the branch now points to it.
final class GitHubUnconfirmedCommit extends GitHubApiException {
  const GitHubUnconfirmedCommit({required this.url})
    : super('GitHub may have updated the branch.', kind: GitHubErrorKind.network);

  final String url;
}

/// Returns whether [message] contains non-whitespace content.
bool isValidGitHubCommitMessage(String message) => message.trim().isNotEmpty;

// ---------- Import and commit ----------

extension GitHubTransfers on GitHubApi {
  /// Captures the selected branch's tree. The source then reads each supported file on demand by its blob ID.
  Future<TransferSource> readRepository(GitHubDestination destination, {bool Function()? isCurrent}) async {
    final branch = await _openBranch(destination, isCurrent);
    final snapshot = await branch._snapshot();
    return _GitHubTransferSource(branch, snapshot.files, _transferEntries(snapshot.files.values));
  }

  /// Commits a prepared tree on top of the branch's current head, uploading only files the branch does not hold.
  /// Returns the new commit's ID, or null without writing when the branch already has every file.
  Future<String?> commitTransfer(GitHubDestination destination, TransferTree tree, {required String message}) async {
    if (!isValidGitHubCommitMessage(message)) invalidGitHubData('A commit message is required.');
    final branch = await _openBranch(destination);
    final current = await branch._snapshot();
    _checkOutputPaths(current.files, tree);

    final paths = tree.files.keys.toList()..sort();
    final blobIds = {for (final path in paths) path: _gitBlobId(tree.files[path]!)};
    if (paths.every((path) {
      final existing = current.files[path];
      return existing?.mode == '100644' && existing?.blobId == blobIds[path];
    })) {
      return null;
    }

    final storedBlobs = {
      for (final entry in current.files.values)
        if (entry.isRegularFile) entry.blobId,
    };
    final changes = <Map<String, String>>[];
    for (final path in paths) {
      final bytes = tree.files[path]!;
      var blobId = blobIds[path]!;
      String? text;
      if (!storedBlobs.contains(blobId)) {
        if (path.endsWith(canvasFileSuffix)) text = _utf8OrNull(bytes);
        if (text == null) {
          blobId = await branch._create('blob', {'content': base64.encode(bytes), 'encoding': 'base64'});
          storedBlobs.add(blobId.toLowerCase());
        }
      }
      changes.add({
        'path': path,
        'mode': '100644',
        'type': 'blob',
        if (text != null) 'content': text else 'sha': blobId,
      });
    }

    final treeSha = await branch._create('tree', {'base_tree': current.treeSha, 'tree': changes});
    final commitSha = await branch._create('commit', {
      'message': message,
      'tree': treeSha,
      'parents': [current.commitSha],
    });
    await branch._moveTo(commitSha);
    return commitSha;
  }

  Future<GitHubBranch> _openBranch(GitHubDestination destination, [bool Function()? isCurrent]) async {
    if (!isValidGitHubRepositoryName(destination.owner) ||
        !isValidGitHubRepositoryName(destination.repository) ||
        !isValidGitHubBranch(destination.branch)) {
      invalidGitHubData('Invalid GitHub repository destination');
    }
    final (:token, :account, reuseUntil: _) = await session();
    if (account.id != destination.accountId) {
      throw const GitHubApiException(
        'Reconnect the GitHub account used for this repository.',
        kind: GitHubErrorKind.reconnect,
      );
    }
    return GitHubBranch(this, destination, token, isCurrent: isCurrent);
  }
}

final class _GitHubTransferSource implements TransferSource {
  _GitHubTransferSource(this._branch, this._files, this._entries);

  final GitHubBranch _branch;
  final Map<String, _TreeEntry> _files;
  final List<TransferEntry> _entries;
  final _reads = <String, Future<Uint8List>>{};

  @override
  bool get canReadAgain => false;

  @override
  Future<List<TransferEntry>> entries() async => _entries;

  @override
  Future<Uint8List> read(String path) async {
    final entry = _files[path];
    final size = entry?.size;
    final maximumBytes = switch (portableFileKind(path)) {
      PortableFileKind.canvas => canvasDocumentMaximumBytes,
      PortableFileKind.attachment => attachmentMaximumBytes,
      PortableFileKind.other => null,
    };
    if (entry == null || size == null || maximumBytes == null) invalidGitHubData('Unsupported GitHub transfer read');
    if (size > maximumBytes) invalidGitHubData('File exceeds its size limit: $path');
    return await _reads.putIfAbsent(entry.blobId, () => _branch._readBlob(entry, size));
  }
}

List<TransferEntry> _transferEntries(Iterable<_TreeEntry> files) {
  final result = <TransferEntry>[];
  final sizes = <String, int>{};
  for (final entry in files) {
    final size = entry.size;
    try {
      validatePortablePath(entry.path);
    } on FormatException {
      invalidGitHubData('Invalid GitHub tree path');
    }
    if (entry.isDirectory) {
      if (size != null && size != 0) invalidGitHubData('Invalid GitHub tree directory metadata');
      result.add(TransferEntry(path: entry.path, kind: TransferEntryKind.directory, size: size));
      continue;
    }
    if (!entry.isRegularFile) invalidGitHubData('Unsupported Git object: ${entry.path}');
    if (size == null) {
      if (!entry.path.split('/').contains('.git')) {
        invalidGitHubData('GitHub did not declare a size for ${entry.path}');
      }
    } else {
      if (size > canvasDocumentMaximumBytes) {
        invalidGitHubData("File exceeds GitHub's 100 MiB blob limit: ${entry.path}");
      }
      if (sizes.putIfAbsent(entry.blobId, () => size) != size) {
        invalidGitHubData('GitHub returned inconsistent sizes for the same blob');
      }
    }
    result.add(TransferEntry(path: entry.path, kind: TransferEntryKind.regularFile, size: size));
  }
  return List.unmodifiable(result);
}

/// Rejects a commit that would replace a folder with a file, or the other way around.
void _checkOutputPaths(Map<String, _TreeEntry> files, TransferTree tree) {
  final folders = {
    for (final path in tree.files.keys) ...[
      ...foldersAbove(path),
      if (path.endsWith(canvasFileSuffix)) joinPath(parentPath(path), 'attachments'),
    ],
  };
  for (final path in folders.toList()..sort()) {
    if (files[path]?.isDirectory == false) {
      throw GitHubConflict('A repository file blocks a required directory', path: path);
    }
  }
  for (final path in tree.files.keys.toList()..sort()) {
    if (files[path]?.isRegularFile == false) {
      throw GitHubConflict('A repository object occupies this output path', path: path);
    }
  }
}

String? _utf8OrNull(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

// ---------- Git objects ----------

/// The ID Git gives a file with these [bytes].
String _gitBlobId(Uint8List bytes) {
  late final Digest digest;
  sha1.startChunkedConversion(ChunkedConversionSink<Digest>.withCallback((values) => digest = values.single))
    ..add(ascii.encode('blob ${bytes.length}\x00'))
    ..add(bytes)
    ..close();
  return digest.toString();
}

final _shaPattern = RegExp(r'^[0-9a-f]{40}$', caseSensitive: false);

String _requireSha(Object? value, String error) =>
    value is String && _shaPattern.hasMatch(value) ? value : invalidGitHubData(error);

final class _TreeEntry {
  _TreeEntry({required this.path, required this.sha, required this.type, required this.mode, this.size});

  final String path;
  final String sha;
  final String type;
  final String mode;
  final int? size;

  String get blobId => sha.toLowerCase();
  bool get isRegularFile => type == 'blob' && (mode == '100644' || mode == '100755');
  bool get isDirectory => type == 'tree' && mode == '040000';
}

typedef _Snapshot = ({String commitSha, String treeSha, Map<String, _TreeEntry> files});

/// One branch on GitHub, used with one token. Every request stops with an [http.RequestAbortedException] once
/// [isCurrent] returns false.
final class GitHubBranch {
  GitHubBranch(this._api, this._destination, this._token, {this.isCurrent});

  final GitHubApi _api;
  final GitHubDestination _destination;
  final String _token;
  final bool Function()? isCurrent;

  /// The commit the branch points to. Fails with its own message if the repository has no commits.
  Future<String> head() async {
    final http.Response response;
    try {
      response = await _send('GET', ['git', 'ref', 'heads', ..._destination.branch.split('/')]);
    } on GitHubApiException catch (error) {
      if (error.kind != GitHubErrorKind.missingResource && error.kind != GitHubErrorKind.conflict) rethrow;
      throw await _missingBranch();
    }
    const error = 'Invalid GitHub branch response';
    if (decodeGitHubJson<Map<String, dynamic>>(response, error) case {'object': {'type': 'commit', 'sha': final sha}}) {
      return _requireSha(sha, error);
    }
    invalidGitHubData('GitHub branch does not point to a commit');
  }

  Future<GitHubApiException> _missingBranch() async {
    final response = await _send('GET', const ['branches'], query: const {'per_page': '1'});
    final branches = decodeGitHubJson<List<dynamic>>(response, 'Invalid GitHub branches response');
    return branches.isEmpty
        ? const GitHubApiException(
            'This repository is empty. Add a README on GitHub, then refresh.',
            kind: GitHubErrorKind.emptyRepository,
          )
        : const GitHubConflict(
            'The repository default branch is unavailable. Refresh and choose the repository again.',
          );
  }

  Future<_Snapshot> _snapshot() async {
    const error = 'Invalid GitHub tree response';
    final commitSha = await head();
    final response = await _send('GET', ['git', 'trees', commitSha], query: const {'recursive': '1'});
    final tree = decodeGitHubJson<Map<String, dynamic>>(response, error);
    final treeSha = _requireSha(tree['sha'], error);
    final entries = tree['tree'];
    if (tree['truncated'] is! bool || entries is! List) invalidGitHubData(error);
    if (tree['truncated'] == true) {
      invalidGitHubData('This repository is too large to browse because its Git tree is truncated');
    }
    final files = <String, _TreeEntry>{};
    for (final entry in entries) {
      if (entry
          case {
            'path': final String path && != '',
            'sha': final String sha,
            'type': final String type,
            'mode': final String mode,
          }
          when _shaPattern.hasMatch(sha)) {
        final size = entry['size'];
        if (size is! int? || (size != null && size < 0)) invalidGitHubData('Invalid GitHub tree entry');
        if (files.containsKey(path)) invalidGitHubData('GitHub returned duplicate tree paths');
        files[path] = _TreeEntry(path: path, sha: sha, type: type, mode: mode, size: size);
      } else {
        invalidGitHubData('Invalid GitHub tree entry');
      }
    }
    return (commitSha: commitSha, treeSha: treeSha, files: files);
  }

  Future<Uint8List> _readBlob(_TreeEntry entry, int size) async {
    final response = await _send('GET', ['git', 'blobs', entry.sha], raw: true, maximumBytes: size);
    final bytes = response.bodyBytes;
    if (bytes.length != size) invalidGitHubData('GitHub blob size does not match its tree entry');
    if (_gitBlobId(bytes) != entry.blobId) invalidGitHubData('GitHub blob content does not match its Git ID');
    return bytes.asUnmodifiableView();
  }

  /// Creates a Git blob, tree or commit and returns its ID.
  Future<String> _create(String kind, Map<String, Object?> body) async {
    final error = 'Invalid GitHub $kind response';
    final response = await _send('POST', ['git', '${kind}s'], body: body);
    return _requireSha(decodeGitHubJson<Map<String, dynamic>>(response, error)['sha'], error);
  }

  Future<void> _moveTo(String commitSha) async {
    try {
      await _send(
        'PATCH',
        ['git', 'refs', 'heads', ..._destination.branch.split('/')],
        body: {'sha': commitSha, 'force': false},
      );
    } on GitHubApiException catch (error) {
      switch (error.kind) {
        case GitHubErrorKind.network || GitHubErrorKind.server:
          throw GitHubUnconfirmedCommit(
            url: 'https://github.com/${_destination.owner}/${_destination.repository}/commit/$commitSha',
          );
        case GitHubErrorKind.conflict:
          throw const GitHubConflict(
            'The branch changed or rejected this commit. Choose the repository again before trying again.',
          );
        case _:
          rethrow;
      }
    }
  }

  Future<http.Response> _send(
    String method,
    List<String> path, {
    Map<String, String>? query,
    Object? body,
    bool raw = false,
    int maximumBytes = 32 * 1024 * 1024,
  }) async {
    _checkCurrent();
    final response = await _api.send(
      method,
      ['repos', _destination.owner, _destination.repository, ...path],
      token: _token,
      query: query,
      body: body,
      raw: raw,
      maximumBytes: maximumBytes,
    );
    _checkCurrent();
    return response;
  }

  void _checkCurrent() {
    if (isCurrent?.call() == false) throw http.RequestAbortedException();
  }
}
