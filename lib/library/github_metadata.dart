// Defines immutable, non-secret GitHub metadata stored with a library.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/project/portable_paths.dart';

final class GitHubDestination {
  const GitHubDestination({
    required this.accountId,
    required this.repositoryId,
    required this.owner,
    required this.repository,
    required this.branch,
  });

  factory GitHubDestination.fromJson(Object? source) {
    final json = _object(source, 'GitHub destination');
    _checkKeys(json, const ['accountId', 'repositoryId', 'owner', 'repository', 'branch']);
    final accountId = json['accountId'];
    final repositoryId = json['repositoryId'];
    if (accountId is! int || accountId <= 0 || repositoryId is! int || repositoryId <= 0) {
      throw const FormatException('Invalid GitHub account or repository id');
    }
    return GitHubDestination(
      accountId: accountId,
      repositoryId: repositoryId,
      owner: _string(json['owner'], 'owner'),
      repository: _string(json['repository'], 'repository'),
      branch: _string(json['branch'], 'branch'),
    );
  }

  final int accountId;
  final int repositoryId;
  final String owner;
  final String repository;
  final String branch;

  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'repositoryId': repositoryId,
    'owner': owner,
    'repository': repository,
    'branch': branch,
  };
}

/// One canvas exactly as GitHub has it, after the last confirmed commit or import.
final class GitHubBaseline {
  const GitHubBaseline(this.destination, this.path, this.document);

  /// Reads the metadata half of a baseline. Its [document] has its own storage record.
  factory GitHubBaseline.fromJson(Object? source, {required CanvasDocument? document}) {
    final json = _object(source, 'GitHub baseline');
    _checkKeys(json, const ['destination', 'path']);
    if (document == null) throw const FormatException('GitHub baseline does not match its document record');
    final path = _string(json['path'], 'path');
    validatePortablePath(path);
    if (!path.endsWith(canvasFileSuffix)) throw const FormatException('Invalid GitHub baseline canvas path');
    return GitHubBaseline(GitHubDestination.fromJson(json['destination']), path, document);
  }

  final GitHubDestination destination;
  final String path;
  final CanvasDocument document;

  bool isFor(GitHubDestination other) =>
      destination.accountId == other.accountId &&
      destination.repositoryId == other.repositoryId &&
      destination.branch == other.branch;

  /// Whether a canvas at [currentPath] holds what GitHub has, apart from its view. A reference never gets different
  /// bytes, so equal documents show the same pictures.
  bool matchesCanvas(String currentPath, CanvasDocument current) =>
      path == currentPath && current.hasSameContentAs(document);

  Map<String, Object?> toJson() => {'destination': destination.toJson(), 'path': path};
}

Map<String, dynamic> _object(Object? source, String field) {
  if (source is! Map || source.keys.any((key) => key is! String)) {
    throw FormatException('$field must be an object with string keys');
  }
  return source.cast<String, dynamic>();
}

void _checkKeys(Map<String, dynamic> json, List<String> keys) {
  if (json.length != keys.length || json.keys.any((key) => !keys.contains(key))) {
    throw const FormatException('Invalid GitHub metadata fields');
  }
}

String _string(Object? value, String field) {
  if (value is! String || value.isEmpty) throw FormatException('Invalid GitHub metadata $field');
  return value;
}
