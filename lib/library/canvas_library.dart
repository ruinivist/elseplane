// The saved file tree, its rules and its stored form. The store keeps the contents of the canvases.

import 'dart:convert';

import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/project/portable_paths.dart';
import 'package:uuid/uuid.dart';

// ---------- Entries ----------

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
    if (!json.containsKey('parentId')) throw const FormatException('Library entry without a parent id');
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
  final GitHubBaseline? githubBaseline;

  LibraryEntry copyWith({String? name, GitHubBaseline? githubBaseline}) => LibraryEntry(
    id: id,
    name: name ?? this.name,
    isFolder: isFolder,
    parentId: parentId,
    githubBaseline: githubBaseline ?? this.githubBaseline,
  );

  Map<String, Object?> _toJson() => {
    'id': id,
    'name': name,
    'parentId': parentId,
    'kind': isFolder ? 'folder' : 'canvas',
    if (githubBaseline case (:final destination, :final path)?)
      'githubBaseline': {'destination': destination.toJson(), 'path': path},
  };
}

// ---------- Library ----------

final class CanvasLibrary {
  CanvasLibrary({required List<LibraryEntry> files, required this.currentId, this.githubDestination})
    : files = List.unmodifiable(files);

  /// One canvas, as on first launch.
  factory CanvasLibrary.initial() {
    final canvas = LibraryEntry(id: const Uuid().v4(), name: 'Untitled', isFolder: false);
    return CanvasLibrary(files: [canvas], currentId: canvas.id);
  }

  factory CanvasLibrary.fromJson(Object? source) {
    final json = _object(source, 'library metadata');
    const keys = ['version', 'currentId', 'githubDestination', 'entries'];
    if (json.length != keys.length || !keys.every(json.containsKey)) {
      throw const FormatException('Invalid library metadata fields');
    }
    if (json['version'] != _version) throw const FormatException('Invalid library metadata version');
    final entries = json['entries'];
    if (entries is! List) throw const FormatException('Library entries must be a list');
    final destination = json['githubDestination'];
    return CanvasLibrary(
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
  LibraryEntry? find(String id) => files.where((file) => file.id == id).firstOrNull;

  /// Throws if another window deleted it.
  LibraryEntry file(String id) => find(id) ?? (throw const FormatException('This no longer exists.'));

  bool isSameAs(CanvasLibrary other) => jsonEncode(toJson()) == jsonEncode(other.toJson());

  // ---------- Paths ----------

  /// The file and the folders above it, outermost first.
  List<LibraryEntry> path(String id) {
    final entry = file(id);
    return [if (entry.parentId != null) ...path(entry.parentId!), entry];
  }

  /// The IDs of a file and of everything in it, or nothing if it is gone.
  Set<String> idsWithin(String id) => {
    for (final entry in files)
      if (path(entry.id).any((part) => part.id == id)) entry.id,
  };

  /// Where an export holds the canvas.
  String canvasPath(String id) => '${_namePath(id)}$canvasFileSuffix';
  String _namePath(String id) => path(id).map((entry) => entry.name).join('/');

  /// The ID of every canvas by its path in an export.
  Map<String, String> get canvasPaths => {for (final file in canvases) canvasPath(file.id): file.id};

  /// The ID of every folder by its path in an export.
  Map<String, String> get folderPaths => {
    for (final file in files)
      if (file.isFolder) _namePath(file.id): file.id,
  };

  // ---------- Changes ----------

  CanvasLibrary copyWith({List<LibraryEntry>? files, String? currentId, GitHubDestination? githubDestination}) =>
      CanvasLibrary(
        files: files ?? this.files,
        currentId: currentId ?? this.currentId,
        githubDestination: githubDestination ?? this.githubDestination,
      );

  CanvasLibrary add(LibraryEntry entry) => copyWith(files: [...files, entry]);

  CanvasLibrary replace(LibraryEntry replacement) => copyWith(
    files: [
      for (final entry in files)
        if (entry.id == replacement.id) replacement else entry,
    ],
  );

  CanvasLibrary move(String id, {required String? parentId, String? beforeId}) {
    final source = file(id);
    if (parentId != null) {
      final parent = file(parentId);
      if (!parent.isFolder) throw const FormatException('Choose a folder');
      if (path(parentId).any((entry) => entry.id == id)) {
        throw const FormatException('Cannot move a folder into itself');
      }
    }
    final error = nameError(source.name, parentId, exceptId: id, isFolder: source.isFolder);
    if (error != null) throw FormatException(error);
    if (beforeId != null && (beforeId == id || file(beforeId).parentId != parentId)) {
      throw const FormatException('Invalid destination');
    }

    final siblings = files.where((entry) => entry.parentId == parentId && entry.id != id).toList();
    final siblingIndex = beforeId == null ? siblings.length : siblings.indexWhere((entry) => entry.id == beforeId);
    if (source.parentId == parentId &&
        files.where((entry) => entry.parentId == parentId).toList().indexOf(source) == siblingIndex) {
      return this;
    }

    final moved = LibraryEntry(
      id: source.id,
      name: source.name,
      isFolder: source.isFolder,
      parentId: parentId,
      githubBaseline: source.githubBaseline,
    );
    final next = files.where((entry) => entry.id != id).toList();
    final insertAt = beforeId == null ? next.length : next.indexWhere((entry) => entry.id == beforeId);
    next.insert(insertAt, moved);
    return copyWith(files: next);
  }

  // ---------- Names ----------

  /// Why an entry cannot have [name] in this folder. Pass [exceptId] to rename or move that entry.
  String? nameError(String name, String? parentId, {bool isFolder = false, String? exceptId}) {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return 'Enter a name';
    if (name.contains('/') || name.contains(r'\')) return 'Names cannot contain slashes';
    if (files.any((file) => file.parentId == parentId && file.id != exceptId && file.name == trimmedName)) {
      return 'This name is already in use';
    }
    final named = LibraryEntry(id: exceptId ?? '', name: trimmedName, isFolder: isFolder, parentId: parentId);
    try {
      copyWith(files: [...files.where((entry) => entry.id != exceptId), named]).validatePaths();
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  /// [name], or else `name 2`, `name 3` and so on, whichever nothing in this folder has.
  String freeName(String name, [String? parentId]) {
    var free = name;
    // A folder may also be called `name.canvas.json`, which is the path of the canvas.
    bool isTaken(LibraryEntry file) =>
        file.parentId == parentId && {free, '$free$canvasFileSuffix'}.contains(file.name);
    for (var suffix = 2; files.any(isTaken); suffix++) {
      free = '$name $suffix';
    }
    return free;
  }

  /// Checks the names and that every file and folder can be exported. [validate] covers the structure.
  ///
  /// This is stricter than a portable tree: siblings need different names even when one is a canvas and the other a
  /// folder, and each name must be a valid path by itself, so `A/Plan: B` is refused.
  void validatePaths() {
    final siblingNames = <(String?, String)>{};
    for (final entry in files) {
      if (entry.name.trim().isEmpty) throw const FormatException('Empty library name');
      if (entry.name.contains('/')) throw FormatException('Invalid library name: ${entry.name}');
      validatePortablePath(entry.name);
      if (!siblingNames.add((entry.parentId, entry.name))) {
        throw FormatException('Duplicate sibling name: ${entry.name}');
      }
    }
    checkLibraryTree(files: canvasPaths.keys, folders: folderPaths.keys);
  }

  // ---------- Stored form ----------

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

GitHubBaseline _baseline(Object? source) {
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
