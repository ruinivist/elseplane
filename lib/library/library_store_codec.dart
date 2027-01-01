// Encodes IndexedDB library records without involving browser APIs.

import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';

/// Changes to one kind of canvas record, keyed by canvas ID.
final class LibraryRecordWrites {
  const LibraryRecordWrites({required this.puts, required this.deletes, required this.existing});

  final Map<String, String> puts;
  final List<String> deletes;

  /// IDs stored before these writes.
  final Set<String> existing;

  bool get isEmpty => puts.isEmpty && deletes.isEmpty;
}

final class LibraryStoreWriteSet {
  const LibraryStoreWriteSet({
    required this.metadata,
    required this.documents,
    required this.committedDocuments,
  });

  /// The replacement metadata record, or null when metadata is unchanged.
  final String? metadata;
  final LibraryRecordWrites documents;
  final LibraryRecordWrites committedDocuments;

  bool get isEmpty => metadata == null && documents.isEmpty && committedDocuments.isEmpty;
}

abstract final class LibraryStoreCodec {
  static const metadataVersion = 2;

  static LibraryStoreWriteSet calculateWrites(CanvasLibrary? previous, CanvasLibrary next) {
    next.validate();
    return LibraryStoreWriteSet(
      metadata: previous == null || !_sameMetadata(previous, next) ? encodeMetadata(next) : null,
      documents: _recordWrites(previous, next, (file) => file.document),
      committedDocuments: _recordWrites(previous, next, (file) => file.githubBaseline?.document),
    );
  }

  static LibraryRecordWrites _recordWrites(
    CanvasLibrary? previous,
    CanvasLibrary next,
    CanvasDocument? Function(CanvasFile) read,
  ) {
    Map<String, CanvasDocument> records(CanvasLibrary? library) => {
      for (final file in library?.files ?? const <CanvasFile>[]) file.id: ?read(file),
    };
    final before = records(previous);
    final after = records(next);
    return LibraryRecordWrites(
      puts: Map.unmodifiable({
        for (final MapEntry(:key, value: document) in after.entries)
          if (!identical(before[key], document)) key: jsonEncode(document.toJson()),
      }),
      deletes: List.unmodifiable([
        for (final id in before.keys)
          if (!after.containsKey(id)) id,
      ]),
      existing: Set.unmodifiable(before.keys),
    );
  }

  /// Callers must validate [library] before encoding it.
  static String encodeMetadata(CanvasLibrary library) {
    return jsonEncode({
      'version': metadataVersion,
      'currentId': library.currentId,
      'githubDestination': library.githubDestination?.toJson(),
      'entries': [
        for (final file in library.files)
          {
            'id': file.id,
            'name': file.name,
            'parentId': file.parentId,
            'kind': file.isFolder ? 'folder' : 'canvas',
            if (file.githubBaseline != null) 'githubBaseline': file.githubBaseline!.toJson(),
          },
      ],
    });
  }

  /// Whether [stored] is the metadata of [library], apart from fields that loading ignores.
  static bool isMetadataOf(CanvasLibrary library, Object? stored) =>
      stored is String && jsonEncode(_readMetadata(stored)) == encodeMetadata(library);

  /// Drops what older baselines hold: the hashes of their attachments, or only a hash of their document.
  static Map<String, dynamic> _readMetadata(String source) {
    final metadata = _object(jsonDecode(source), 'library metadata');
    if (metadata['entries'] case final List<dynamic> entries) {
      for (final entry in entries.whereType<Map<String, dynamic>>()) {
        if (entry['githubBaseline'] case final Map<String, dynamic> baseline) {
          baseline.remove('attachments');
          if (baseline.containsKey('document')) entry.remove('githubBaseline');
        }
      }
    }
    return metadata;
  }

  static CanvasLibrary decodeRecords(
    String metadataRecord,
    Map<String, String> documentRecords,
    Map<String, String> committedDocumentRecords,
  ) {
    final metadata = _readMetadata(metadataRecord);
    _checkExactKeys(metadata, const [
      'version',
      'currentId',
      'githubDestination',
      'entries',
    ]);
    if (metadata['version'] is! int || metadata['version'] != metadataVersion) {
      throw const FormatException('Invalid library metadata version');
    }
    final currentId = _string(metadata['currentId'], 'currentId');
    final rawEntries = metadata['entries'];
    if (rawEntries is! List) throw const FormatException('Library entries must be a list');

    final entries = <_LibraryEntry>[];
    final canvasIds = <String>{};
    final committedIds = <String>{};
    for (final rawEntry in rawEntries) {
      final entry = _object(rawEntry, 'library entry');
      _checkKeys(entry, const ['id', 'name', 'parentId', 'kind'], const ['githubBaseline']);
      final id = _string(entry['id'], 'entry id');
      final name = _string(entry['name'], 'entry name');
      final rawParentId = entry['parentId'];
      if (rawParentId != null && rawParentId is! String) {
        throw const FormatException('Invalid library parent id');
      }
      final kind = entry['kind'];
      if (kind != 'canvas' && kind != 'folder') throw const FormatException('Invalid library entry kind');
      final rawBaseline = entry['githubBaseline'];
      if (entry.containsKey('githubBaseline') && rawBaseline == null) {
        throw const FormatException('Invalid GitHub baseline');
      }
      final committed = committedDocumentRecords[id];
      final baseline = rawBaseline == null
          ? null
          : GitHubBaseline.fromJson(rawBaseline, document: committed == null ? null : _decodeDocument(committed));
      if (baseline != null) committedIds.add(id);
      if (kind == 'folder' && baseline != null) {
        throw const FormatException('Folder has a GitHub baseline');
      }
      if (kind == 'canvas') canvasIds.add(id);
      entries.add(
        _LibraryEntry(
          id,
          name,
          rawParentId as String?,
          isCanvas: kind == 'canvas',
          githubBaseline: baseline,
        ),
      );
    }
    if (canvasIds.length != entries.where((entry) => entry.isCanvas).length ||
        !canvasIds.containsAll(documentRecords.keys) ||
        !documentRecords.keys.toSet().containsAll(canvasIds)) {
      throw const FormatException('Library canvas records do not match metadata');
    }
    if (!committedIds.containsAll(committedDocumentRecords.keys)) {
      throw const FormatException('Library committed records do not match metadata');
    }

    final files = [
      for (final entry in entries)
        CanvasFile(
          id: entry.id,
          name: entry.name,
          parentId: entry.parentId,
          document: entry.isCanvas ? _decodeDocument(documentRecords[entry.id]!) : null,
          githubBaseline: entry.githubBaseline,
        ),
    ];
    final destination = metadata['githubDestination'];
    final library = CanvasLibrary(
      files: files,
      currentId: currentId,
      githubDestination: destination == null ? null : GitHubDestination.fromJson(destination),
    )..validate();
    return library;
  }

  static CanvasDocument _decodeDocument(String source) => CanvasDocument.fromJson(jsonDecode(source));

  static bool _sameMetadata(CanvasLibrary left, CanvasLibrary right) {
    if (left.currentId != right.currentId ||
        !_sameDestination(left.githubDestination, right.githubDestination) ||
        left.files.length != right.files.length) {
      return false;
    }
    for (var index = 0; index < left.files.length; index++) {
      final a = left.files[index];
      final b = right.files[index];
      if (a.id != b.id ||
          a.name != b.name ||
          a.parentId != b.parentId ||
          a.isFolder != b.isFolder ||
          !_sameBaseline(a.githubBaseline, b.githubBaseline)) {
        return false;
      }
    }
    return true;
  }

  static bool _sameDestination(GitHubDestination? left, GitHubDestination? right) =>
      identical(left, right) ||
      left != null &&
          right != null &&
          left.accountId == right.accountId &&
          left.repositoryId == right.repositoryId &&
          left.owner == right.owner &&
          left.repository == right.repository &&
          left.branch == right.branch;

  static bool _sameBaseline(GitHubBaseline? left, GitHubBaseline? right) =>
      identical(left, right) ||
      left != null && right != null && _sameDestination(left.destination, right.destination) && left.path == right.path;
}

final class _LibraryEntry {
  const _LibraryEntry(
    this.id,
    this.name,
    this.parentId, {
    required this.isCanvas,
    required this.githubBaseline,
  });

  final String id;
  final String name;
  final String? parentId;
  final bool isCanvas;
  final GitHubBaseline? githubBaseline;
}

Map<String, dynamic> _object(Object? value, String field) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw FormatException('$field must be an object with string keys');
  }
  return value.cast<String, dynamic>();
}

void _checkExactKeys(Map<String, dynamic> value, List<String> keys) {
  if (value.length != keys.length || value.keys.any((key) => !keys.contains(key))) {
    throw const FormatException('Invalid library metadata fields');
  }
}

void _checkKeys(Map<String, dynamic> value, List<String> requiredKeys, [List<String> optional = const []]) {
  final allowed = {...requiredKeys, ...optional};
  if (requiredKeys.any((key) => !value.containsKey(key)) || value.keys.any((key) => !allowed.contains(key))) {
    throw const FormatException('Invalid library entry fields');
  }
}

String _string(Object? value, String field) {
  if (value is! String) throw FormatException('Invalid library $field');
  return value;
}
