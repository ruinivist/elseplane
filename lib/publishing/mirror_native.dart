// Writes a verified portable tree beneath the selected Linux directory.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:path/path.dart' as p;

const _dir = 'directory';
final _digest = RegExp(r'^[0-9a-f]{64}$');

Never _stop(String message) => throw Exception(message);

void _path(String name) {
  validateTransferPath(name);
  if (utf8.decode(utf8.encode(name)) != name ||
      name.contains('\uFFFD') ||
      name.split('/').any((s) => s.toLowerCase() == '.git' || utf8.encode(s).length > 255)) {
    _stop('Unsafe mirror name: $name');
  }
}

Map<String, String> _tree(Object? raw) {
  if (raw is! Map || raw.entries.any((e) => e.key is! String || e.value is! String)) _stop('Invalid mirror records.');
  final tree = Map<String, String>.from(raw);
  for (final entry in tree.entries) {
    _path(entry.key);
    if ((entry.value != _dir && !_digest.hasMatch(entry.value)) ||
        (entry.key.contains('/') && tree[p.dirname(entry.key)] != _dir)) {
      _stop('Invalid mirror entry: ${entry.key}');
    }
  }
  return tree;
}

Map<String, String> mirrorFiles(Map<String, dynamic> state) =>
    _tree(state['baseline'] ?? const {})..removeWhere((_, value) => value == _dir);

Set<String> mirrorDeletions(Map<String, dynamic> state) {
  final raw = state['removed'] ?? const <String>[];
  if (raw is! List || raw.any((e) => e is! String)) _stop('Invalid deletion records.');
  return Set<String>.from(raw)..forEach(_path);
}

void clearMirrorDeletions(Map<String, dynamic> state) => state.remove('removed');

final class MirrorConflict implements Exception {
  MirrorConflict._(this._destination, this._observed, this._desired, Set<String> conflicts)
    : paths = List.unmodifiable(
        ({
          ...conflicts,
          ..._observed.keys,
          ..._desired.keys,
        }..removeWhere((key) => !conflicts.contains(key) && _observed[key] == _desired[key])).toList()..sort(),
      );
  final List<String> paths;
  String get summary => paths
      .map((path) {
        final action = !_desired.containsKey(path)
            ? 'Delete'
            : !_observed.containsKey(path)
            ? 'Restore'
            : _desired[path] == _observed[path]
            ? 'Keep'
            : 'Replace';
        return '$action: $path';
      })
      .join('\n');
  final String _destination;
  final Map<String, String> _observed;
  final Map<String, String> _desired;
  bool _used = false;

  @override
  String toString() => 'The mirror changed outside Elseplane.';
}

final class Mirror {
  Mirror(this.root, this.supportPath);
  final String root;
  final String supportPath;
  String get _output => p.join(root, 'Elseplane');

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on FileSystemException catch (e) {
      _stop('Cannot access ${e.path ?? _output}. Check permissions and free space.');
    } on ProcessException {
      _stop('Cannot verify the publishing directory.');
    } on FormatException {
      _stop('Invalid mirror path or publishing records.');
    }
  }

  FileSystemEntityType _type(String path) => FileSystemEntity.typeSync(path, followLinks: false);

  Future<String> _id(String directory) async {
    final result = await Process.run('/usr/bin/stat', ['-c', '%d:%i', '--', directory]);
    if (result.exitCode != 0 ||
        _type(directory) != FileSystemEntityType.directory ||
        Directory(directory).resolveSymbolicLinksSync() != directory) {
      _stop('Missing or unsafe publishing directory: $directory');
    }
    return (result.stdout as String).trim();
  }

  Future<String> validate({String? identity, String? outputIdentity}) => _guard(() async {
    if (!Platform.isLinux ||
        !p.isAbsolute(root) ||
        p.normalize(root) != root ||
        p.split(root).any((s) => s.toLowerCase() == '.git')) {
      _stop('Unsupported publishing directory.');
    }
    final support = Directory(supportPath);
    final private = support.existsSync() ? support.resolveSymbolicLinksSync() : p.canonicalize(supportPath);
    if (p.equals(root, private) || p.isWithin(private, root) || p.isWithin(root, private)) {
      _stop('Choose a directory separate from private app data.');
    }
    final current = '$root:${await _id(root)}';
    if (identity != null && identity != current) _stop('The publishing directory was replaced.');
    if (outputIdentity != null || _type(_output) != FileSystemEntityType.notFound) {
      final outputId = await _id(_output);
      if (outputIdentity != null && outputIdentity != outputId) _stop('Mirror directory was replaced.');
      if (identity == null && !await Directory(_output).list(followLinks: false).isEmpty) {
        _stop('Choose an empty Elseplane folder.');
      }
    }
    return current;
  });

  void _parents(String path) {
    final parent = p.dirname(path);
    if (Directory(parent).resolveSymbolicLinksSync() != parent || _type(parent) != FileSystemEntityType.directory) {
      _stop('Unsafe mirror directory: $parent');
    }
  }

  Future<String?> _value(String path) async {
    _parents(path);
    final type = _type(path);
    if (type == FileSystemEntityType.notFound) return null;
    if (type == FileSystemEntityType.directory) return _dir;
    if (type != FileSystemEntityType.file) _stop('Unsafe mirror entry: $path');
    return (await sha256.bind(File(path).openRead()).single).toString();
  }

  // File.rename replaces a late arrival. Install without clobbering and
  // check the source too: GNU mv -n can exit successfully without moving it.
  Future<bool> _install(File source, String path) async {
    _parents(path);
    _parents(source.path);
    final result = await Process.run('/usr/bin/mv', ['-nT', '--', source.path, path]);
    return result.exitCode == 0 && _type(source.path) == FileSystemEntityType.notFound;
  }

  Future<void> _replace(String path, String? expected, Uint8List? bytes) async {
    _parents(path);
    final staging = Directory(p.dirname(path)).createTempSync('.elseplane-');
    final old = File(p.join(staging.path, 'previous'));
    final next = File(p.join(staging.path, 'next'));
    try {
      if (bytes != null) {
        final writer = next.openSync(mode: FileMode.writeOnly);
        try {
          await writer.writeFrom(bytes);
          await writer.flush();
        } finally {
          await writer.close();
        }
      }
      if (expected != null) {
        // Check the file we actually moved, not a handle opened before
        // another editor could have atomically replaced the pathname.
        _parents(path);
        _parents(old.path);
        File(path).renameSync(old.path);
        if (await _value(old.path) != expected) _stop('Mirror changed: $path');
      }
      if (bytes != null && !await _install(next, path)) _stop('Cannot install mirror file: $path');
      if (expected != null) old.deleteSync();
    } finally {
      if (_type(old.path) != FileSystemEntityType.notFound && !await _install(old, path)) {
        _stop('Mirror changed. Recover the previous file from ${old.path} before retrying.');
      }
      if (next.existsSync()) next.deleteSync();
      staging.deleteSync();
    }
  }

  Future<Map<String, String>> _scan() async {
    final tree = <String, String>{};
    Future<void> visit(String directory) async {
      if (Directory(directory).resolveSymbolicLinksSync() != directory) _stop('Unsafe mirror directory: $directory');
      await for (final item in Directory(directory).list(followLinks: false)) {
        final name = p.relative(item.path, from: _output);
        _path(name);
        final value = await _value(item.path);
        if (value == null || tree.containsKey(name)) _stop('Mirror changed: $name');
        tree[name] = value;
        if (value == _dir) await visit(item.path);
      }
    }

    await visit(_output);
    final paths = tree.keys.where((name) => tree[name] != _dir).map((name) => p.join(_output, name)).toList();
    for (var i = 0; i < paths.length; i += 64) {
      final batch = paths.skip(i).take(64).toList();
      final result = await Process.run('/usr/bin/stat', ['-c', '%h', '--', ...batch]);
      final counts = const LineSplitter().convert(result.stdout as String);
      if (result.exitCode != 0 || counts.length != batch.length) _stop('Cannot verify mirror files.');
      for (var j = 0; j < batch.length; j++) {
        if (counts[j] != '1') _stop('Linked mirror file: ${batch[j]}');
      }
    }
    return tree;
  }

  Future<void> refresh({
    required String identity,
    required Map<String, dynamic> state,
    required Future<void> Function() save,
    required Map<String, String> files,
    required Set<String> directories,
    required Future<Uint8List> Function(String) read,
    MirrorConflict? overwrite,
  }) => _guard(() async {
    final confirmed = overwrite != null && !overwrite._used;
    if (overwrite != null) overwrite._used = true;
    final desired = _tree({for (final name in directories) name: _dir, ...files});
    if (desired.length != files.length + directories.length || files.containsValue(_dir)) {
      _stop('Invalid mirror paths.');
    }
    final baseline = _tree(state['baseline'] ?? const {});
    final removed = mirrorDeletions(state);
    if (state['pending'] != null && state['pending'] is! Map) _stop('Invalid pending records.');
    final pending = state['pending'] as Map?;
    final before = pending == null ? baseline : _tree(pending['before']);
    final after = pending == null ? baseline : _tree(pending['after']);
    Future<void> persist(Map<String, dynamic> changes) async {
      final previous = {...state};
      state.addAll(changes);
      try {
        await save();
      } on Object {
        state
          ..clear()
          ..addAll(previous);
        _stop('Cannot save private publishing records.');
      }
    }

    await validate(identity: identity);
    if (state['outputId'] == null) {
      if (state['baseline'] != null || pending != null) _stop('Missing mirror identity.');
      if (_type(_output) == FileSystemEntityType.notFound) Directory(_output).createSync();
      if (!await Directory(_output).list(followLinks: false).isEmpty) _stop('Choose an empty Elseplane folder.');
    }
    final outputId = await _id(_output);
    Future<void> check() async {
      if ('$root:${await _id(root)}' != identity || await _id(_output) != outputId) {
        _stop('Publishing directory changed.');
      }
    }

    if (state['outputId'] != null && state['outputId'] != outputId) _stop('Mirror directory was replaced.');
    final observed = await _scan();
    if (state['baseline'] == null && pending == null && observed.isNotEmpty) _stop('Choose an empty Elseplane folder.');
    final names = {...baseline.keys, ...before.keys, ...after.keys, ...observed.keys, ...desired.keys};
    final conflicts = <String>{};
    for (final name in names) {
      final actual = observed[name];
      if (actual != after[name] && (actual != before[name] || actual != baseline[name])) conflicts.add(name);
      if (actual != null && desired[name] != null && (actual == _dir) != (desired[name] == _dir)) {
        _stop('File and directory collide: $name');
      }
      if (actual == null && _type(p.join(_output, name)) != FileSystemEntityType.notFound) {
        _stop('Ambiguous mirror path: $name');
      }
    }
    if ((conflicts.isNotEmpty || overwrite != null) &&
        !(confirmed &&
            overwrite._destination == outputId &&
            mapEquals(overwrite._observed, observed) &&
            mapEquals(overwrite._desired, desired))) {
      throw MirrorConflict._(outputId, observed, desired, conflicts);
    }
    Future<String> verify(String name, String? expected) async {
      final path = p.join(_output, name);
      if (await _value(path) != expected) _stop('Mirror changed: $name');
      _parents(path);
      return path;
    }

    if (state['baseline'] != null && pending == null && mapEquals(baseline, desired) && mapEquals(observed, desired)) {
      return;
    }
    await check();
    if (!mapEquals(observed, desired)) {
      await persist({
        'outputId': outputId,
        'pending': {'before': observed, 'after': desired},
      });
      await check();
      for (final name in desired.keys.where((key) => desired[key] == _dir).toList()..sort()) {
        if (observed[name] == null) Directory(await verify(name, null)).createSync();
      }
      for (final name in desired.keys.where((key) => desired[key] != _dir)) {
        if (observed[name] == desired[name]) continue;
        final bytes = await read(name);
        if (sha256.convert(bytes).toString() != desired[name]) _stop('Source changed: $name');
        await check();
        final target = await verify(name, observed[name]);
        await _replace(target, observed[name], bytes);
      }
      for (final name in observed.keys.toList()..sort((a, b) => b.compareTo(a))) {
        if (desired.containsKey(name)) continue;
        final path = await verify(name, observed[name]);
        if (observed[name] == _dir) {
          Directory(path).deleteSync();
        } else {
          await _replace(path, observed[name], null);
        }
      }
    }
    await check();
    if (!mapEquals(await _scan(), desired)) _stop('Mirror changed during verification.');
    removed
      ..addAll(baseline.keys.where((name) => baseline[name] != _dir))
      ..removeAll(desired.keys.where((name) => desired[name] != _dir));
    await persist({'outputId': outputId, 'baseline': desired, 'pending': null, 'removed': removed.toList()});
  });
}
