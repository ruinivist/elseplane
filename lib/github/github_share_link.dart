import 'package:elseplane/library/transfer/canvas_transfer.dart';

const _canvasSuffix = '.canvas.json';

final class GitHubShareLink {
  GitHubShareLink({
    required this.owner,
    required this.repository,
    required this.branch,
    required this.canvasPath,
  }) {
    if (!isValidGitHubRepositoryName(owner) ||
        !isValidGitHubRepositoryName(repository) ||
        !isValidGitHubBranch(branch)) {
      throw const FormatException('Invalid GitHub share destination');
    }
    validateTransferPath(canvasPath);
    if (!canvasPath.endsWith(_canvasSuffix) ||
        canvasName.trim().isEmpty ||
        canvasDirectory.split('/').any((segment) => segment == 'attachments' || segment == '.git')) {
      throw const FormatException('Invalid shared canvas path');
    }
  }

  factory GitHubShareLink.parse(Uri uri) {
    final segments = uri.pathSegments;
    final branches = uri.queryParametersAll['branch'];
    if (!matches(uri) ||
        segments.length < 5 ||
        branches == null ||
        branches.length != 1 ||
        segments.skip(2).any((segment) => segment.contains('/'))) {
      throw const FormatException('Invalid GitHub share link');
    }
    return GitHubShareLink(
      owner: segments[2],
      repository: segments[3],
      branch: branches.single,
      canvasPath: segments.skip(4).join('/'),
    );
  }

  static bool matches(Uri uri) => uri.path == '/s/gh' || uri.path.startsWith('/s/gh/');

  final String owner;
  final String repository;
  final String branch;
  final String canvasPath;

  String get canvasDirectory {
    final slash = canvasPath.lastIndexOf('/');
    return slash < 0 ? '' : canvasPath.substring(0, slash);
  }

  String get canvasName =>
      canvasPath.substring(canvasPath.lastIndexOf('/') + 1, canvasPath.length - _canvasSuffix.length);

  Uri get uri => Uri(
    scheme: 'https',
    host: 'elseplane.ruiny.de',
    pathSegments: ['s', 'gh', owner, repository, ...canvasPath.split('/')],
    queryParameters: {'branch': branch},
  );

  Uri rawUri(String rootRelativePath) {
    validateTransferPath(rootRelativePath);
    return Uri(
      scheme: 'https',
      host: 'raw.githubusercontent.com',
      pathSegments: [owner, repository, 'refs/heads/$branch', ...rootRelativePath.split('/')],
    );
  }
}

bool isValidGitHubRepositoryName(String name) =>
    RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(name) && name != '.' && name != '..';

bool isValidGitHubBranch(String branch) =>
    branch.isNotEmpty &&
    !branch.startsWith('/') &&
    !branch.endsWith('/') &&
    !branch.contains('@{') &&
    branch
        .split('/')
        .every(
          (segment) =>
              segment.isNotEmpty &&
              segment != '.' &&
              segment != '..' &&
              !segment.endsWith('.lock') &&
              !segment.contains(RegExp(r'[\x00-\x20\x7f~^:?*\\\[]')),
        );
