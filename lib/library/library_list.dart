// The saved file tree without the contents of its canvases, and its stored form.

import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/project/portable_paths.dart';

/// Where a canvas was on GitHub after its last confirmed commit or import.
typedef GitHubBaselinePath = ({GitHubDestination destination, String path});

final class LibraryEntry {
  const LibraryEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    this.parentId,
    this.githubBaseline,
  });

  factory LibraryEntry._fromJson(Object? source) {
    final json = _object(source, 'library entry');
    if (json.keys.any((key) => !const ['id', 'name', 'parentId', 'kind', 'githubBaseline'].contains(key))) {
      throw const FormatException('Invalid library entry fields');
    }
    return LibraryEntry(
      id: _string(json['id'], 'entry id'),
      name: _string(json['name'], 'entry name'),
      parentId: json['parentId'] == null ? null : _string(json['parentId'], 'parent id'),
      isFolder: switch (json['kind']) {
        'folder' => true,
        'canvas' => false,
        _ => throw const FormatException('Invalid library entry kind'),
      },
      githubBaseline: json.containsKey('githubBaseline') ? _baseline(json['githubBaseline']) : null,
    );
  }

  final String id;
  final String name;
  final String? parentId;
  final bool isFolder;
  final GitHubBaselinePath? githubBaseline;

  Map<String, Object?> _toJson() => {
    'id': id,
    'name': name,
    'parentId': parentId,
    'kind': isFolder ? 'folder' : 'canvas',
    if (githubBaseline case (:final destination, :final path)?)
      'githubBaseline': {'destination': destination.toJson(), 'path': path},
  };
}

final class LibraryList {
  LibraryList({required List<LibraryEntry> files, required this.currentId, this.githubDestination})
    : files = List.unmodifiable(files);

  factory LibraryList.fromJson(Object? source) {
    final json = _object(source, 'library metadata');
    const keys = ['version', 'currentId', 'githubDestination', 'entries'];
    if (json.length != keys.length || !keys.every(json.containsKey)) {
      throw const FormatException('Invalid library metadata fields');
    }
    if (json['version'] != _version) throw const FormatException('Invalid library metadata version');
    final entries = json['entries'];
    if (entries is! List) throw const FormatException('Library entries must be a list');
    final destination = json['githubDestination'];
    return LibraryList(
      files: entries.map(LibraryEntry._fromJson).toList(),
      currentId: _string(json['currentId'], 'currentId'),
      githubDestination: destination == null ? null : GitHubDestination.fromJson(destination),
    )..validate();
  }

  static const _version = 2;

  final List<LibraryEntry> files;

  /// The canvas that a new window opens.
  final String currentId;
  final GitHubDestination? githubDestination;

  Iterable<LibraryEntry> get canvases => files.where((file) => !file.isFolder);
  bool hasCanvas(String id) => canvases.any((file) => file.id == id);

  LibraryList select(String id) => LibraryList(files: files, currentId: id, githubDestination: githubDestination);

  Map<String, Object?> toJson() => {
    'version': _version,
    'currentId': currentId,
    'githubDestination': githubDestination?.toJson(),
    'entries': [for (final file in files) file._toJson()],
  };

  /// Checks the structure of a list read from or written to local storage.
  void validate() {
    final byId = {for (final file in files) file.id: file};
    if (byId.length != files.length || files.any((file) => file.id.isEmpty || file.name.trim().isEmpty)) {
      throw const FormatException('Invalid file name or id');
    }
    for (final file in files) {
      if (file.isFolder && file.githubBaseline != null) throw const FormatException('Folder has a GitHub baseline');
      final ancestors = {file.id};
      for (var parent = file.parentId; parent != null; parent = byId[parent]!.parentId) {
        if (!ancestors.add(parent)) throw const FormatException('Folder cycle');
        if (!(byId[parent]?.isFolder ?? false)) throw const FormatException('Invalid parent folder');
      }
    }
    if (!hasCanvas(currentId)) throw const FormatException('Current file must be a canvas');
  }
}

GitHubBaselinePath _baseline(Object? source) {
  final json = _object(source, 'GitHub baseline');
  final path = _string(json['path'], 'GitHub baseline path');
  validatePortablePath(path);
  if (!path.endsWith(canvasFileSuffix)) throw const FormatException('Invalid GitHub baseline canvas path');
  return (destination: GitHubDestination.fromJson(json['destination']), path: path);
}

Map<String, dynamic> _object(Object? value, String field) {
  if (value is! Map<String, dynamic>) throw FormatException('$field must be an object');
  return value;
}

String _string(Object? value, String field) {
  if (value is! String) throw FormatException('Invalid library $field');
  return value;
}
