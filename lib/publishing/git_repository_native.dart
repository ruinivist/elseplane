// Runs system Git against the selected working tree, never the application directory.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

class GitTarget {
  const GitTarget({
    required this.branch,
    required this.remote,
    required this.targetBranch,
    required this.destinationHash,
    required this.head,
  });

  final String branch;
  final String remote;
  final String targetBranch;
  final String destinationHash;
  final String head;

  String get binding => jsonEncode([branch, remote, targetBranch, destinationHash]);
}

class GitPreview {
  GitPreview._(this.target, this.changes, this.outgoing, this._files, this._deletions, this._blobs);

  final GitTarget target;
  final List<String> changes;
  String get summary => changes.map((path) => _blobs.containsKey(path) ? 'Write: $path' : 'Delete: $path').join('\n');
  final bool outgoing;
  final Map<String, String> _files;
  final Set<String> _deletions;
  final Map<String, String> _blobs;
}

class _GitFailure implements Exception {
  const _GitFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

const _routing = _GitFailure('Use one remote upstream with a single matching push destination.');
const _changed = _GitFailure('The branch, destination or commit changed. Review the repository again.');
const _mirror = _GitFailure('The Elseplane files changed or contain unsafe entries. Check the mirror again.');
const _index = _GitFailure('Resolve staged changes, conflicts or unfinished Git operations before publishing.');

class GitRepository {
  GitRepository(this.root);
  final String root;

  Future<String> _git(
    List<String> args, {
    _GitFailure failure = const _GitFailure('Git failed. Check the repository and its permissions.'),
    bool optional = false,
  }) async {
    try {
      final process = await Process.start(
        'git',
        ['--literal-pathspecs', '--no-replace-objects', ...args],
        workingDirectory: root,
        includeParentEnvironment: false,
        environment: {
          for (final entry in Platform.environment.entries)
            if (!entry.key.startsWith('GIT_') || entry.key.startsWith('GIT_SSH') || entry.key == 'GIT_ASKPASS')
              entry.key: entry.value,
          'GIT_TERMINAL_PROMPT': '0',
          'GIT_NO_LAZY_FETCH': '1',
          'LC_ALL': 'C',
        },
      );
      final output = <int>[];
      final diagnostic = <int>[];
      const limit = 16 * 1024 * 1024;
      int? code;
      await Future.wait<void>([
        process.stdin.close(),
        process.exitCode.then<void>((value) => code = value),
        process.stdout.forEach((chunk) {
          if (output.length <= limit) output.addAll(chunk);
        }),
        process.stderr.forEach((chunk) {
          diagnostic.addAll(chunk.take(8192 - diagnostic.length));
        }),
      ]).timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          throw const _GitFailure('Git timed out. Check credentials and repository state before retrying.');
        },
      );
      if (optional && code == 1 && diagnostic.isEmpty) return '';
      if (code != 0) {
        final error = utf8.decode(diagnostic, allowMalformed: true).toLowerCase();
        if (error.contains('authentication') ||
            error.contains('permission denied (publickey') ||
            error.contains('terminal prompts disabled')) {
          throw const _GitFailure('Git authentication failed. Check your system credentials.');
        }
        if (error.contains('could not resolve') ||
            error.contains('failed to connect') ||
            error.contains('network is unreachable')) {
          throw const _GitFailure('Cannot reach the Git remote. Check your connection.');
        }
        if (error.contains('non-fast-forward') || error.contains('fetch first')) {
          throw const _GitFailure('Remote history changed. Reconcile it outside Elseplane.');
        }
        throw failure;
      }
      if (output.length > limit) throw const _GitFailure('Git returned too many entries to verify safely.');
      return utf8.decode(output).replaceFirst(RegExp(r'\n$'), '');
    } on ProcessException {
      throw const _GitFailure('Cannot start Git. Check the folder or install Git, or use Folder publishing.');
    } on IOException {
      throw failure;
    } on FormatException {
      throw failure;
    }
  }

  Future<String> _config(String key) => _git(['config', '--get-all', key], optional: true, failure: _routing);

  Future<GitTarget> inspect({bool initial = false}) async {
    const invalid = _GitFailure('Choose the root of a Git working tree with an existing commit.');
    if (await _git(['rev-parse', '--show-toplevel'], failure: invalid) != root) throw invalid;
    final branchRef = await _git([
      'symbolic-ref',
      'HEAD',
    ], failure: const _GitFailure('Check out a branch before publishing.'));
    const prefix = 'refs/heads/';
    if (!branchRef.startsWith(prefix)) throw _routing;
    final branch = branchRef.substring(prefix.length);
    final head = await _git(['rev-parse', '--verify', 'HEAD^{commit}'], failure: invalid);
    final remote = await _config('branch.$branch.remote');
    final merge = await _config('branch.$branch.merge');
    if (!RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$').hasMatch(remote) ||
        !merge.startsWith(prefix) ||
        merge.contains('\n')) {
      throw _routing;
    }
    final targetBranch = merge.substring(prefix.length);
    final tracking = await _git(['rev-parse', '--symbolic-full-name', '@{upstream}'], failure: _routing);
    if (tracking != 'refs/remotes/$remote/$targetBranch') throw _routing;
    for (final key in ['branch.$branch.pushRemote', 'remote.pushDefault']) {
      final override = await _config(key);
      if (override.isNotEmpty && override != remote) throw _routing;
    }
    final url = await _git(['remote', 'get-url', '--push', '--all', remote], failure: _routing);
    if (url.isEmpty ||
        url.contains('\n') ||
        url != await _git(['remote', 'get-url', '--all', remote], failure: _routing) ||
        (await _config('remote.$remote.push')).isNotEmpty ||
        await _git(['config', '--bool', '--get', 'remote.$remote.mirror'], optional: true) == 'true') {
      throw _routing;
    }
    if (initial && (await _git(['ls-tree', '-z', head, '--', 'Elseplane'])).isNotEmpty) {
      throw const _GitFailure('Git already tracks Elseplane. Choose an empty destination.');
    }
    if (initial) await _checkIndex(head);
    return GitTarget(
      branch: branch,
      remote: remote,
      targetBranch: targetBranch,
      destinationHash: sha256.convert(utf8.encode(url)).toString(),
      head: head,
    );
  }

  Future<void> _checkIndex(String head) async {
    final paths = await _git([
      'rev-parse',
      '--path-format=absolute',
      for (final name in [
        'MERGE_HEAD',
        'CHERRY_PICK_HEAD',
        'REVERT_HEAD',
        'BISECT_START',
        'rebase-merge',
        'rebase-apply',
        'sequencer',
      ]) ...['--git-path', name],
    ]);
    for (final path in paths.split('\n')) {
      if (FileSystemEntity.typeSync(path, followLinks: false) != FileSystemEntityType.notFound) throw _index;
    }
    if ((await _git([
      'diff',
      '--cached',
      '--name-only',
      '-z',
      '--ignore-submodules=none',
      head,
    ], failure: _index)).isNotEmpty) {
      throw _index;
    }
  }

  Future<Map<String, String>> _tree(String tree) async {
    final entries = await _git(['ls-tree', '-rz', tree, '--', 'Elseplane']);
    final blobs = <String, String>{};
    for (final entry in entries.split('\x00').where((s) => s.isNotEmpty)) {
      final tab = entry.indexOf('\t');
      if (!entry.startsWith('100644 blob ') || !entry.startsWith('Elseplane/', tab + 1)) throw _mirror;
      blobs[entry.substring(tab + 1)] = entry.substring('100644 blob '.length, tab);
    }
    return blobs;
  }

  Future<Map<String, String>> _scan(Map<String, String> files, Hash hash) async {
    final blobs = <String, String>{};
    try {
      final directory = Directory(p.join(root, 'Elseplane'));
      if (FileSystemEntity.typeSync(directory.path, followLinks: false) != FileSystemEntityType.directory) {
        throw _mirror;
      }
      await for (final entry in directory.list(recursive: true, followLinks: false)) {
        if (p.basename(entry.path).toLowerCase() == '.git') throw _mirror;
        if (entry is Directory) continue;
        final name = p.relative(entry.path, from: root);
        final digest = files[name.substring('Elseplane/'.length)];
        if (entry is! File || digest == null || entry.statSync().type != FileSystemEntityType.file) throw _mirror;
        final bytes = await entry.readAsBytes();
        if (sha256.convert(bytes).toString() != digest) throw _mirror;
        final blob = Stream<List<int>>.fromIterable([utf8.encode('blob ${bytes.length}\x00'), bytes]);
        blobs[name] = (await hash.bind(blob).single).toString();
      }
    } on FileSystemException {
      throw _mirror;
    }
    if (blobs.length != files.length) throw _mirror;
    return blobs;
  }

  Future<GitPreview> preview(Map<String, String> contents, Set<String> removed) async {
    final files = Map<String, String>.unmodifiable(contents);
    final deletions = Set<String>.unmodifiable(removed);
    final target = await inspect();
    await _checkIndex(target.head);
    final blobs = await _scan(files, target.head.length == 40 ? sha1 : sha256);
    final tracked = await _tree(target.head);
    if ((await _git(['ls-files', '-z', '--others', '--ignored', '--exclude-standard', '--', 'Elseplane'])).isNotEmpty) {
      throw const _GitFailure('Git ignores mirror files. Check the repository ignore rules.');
    }
    final changes = <String>[];
    for (final path in {...blobs.keys, ...tracked.keys}) {
      if (blobs[path] == tracked[path]) continue;
      if (!blobs.containsKey(path) && !deletions.contains(path.substring('Elseplane/'.length))) throw _mirror;
      changes.add(path);
    }
    changes.sort();
    final outgoing = await _git(['rev-list', '--count', '@{upstream}..${target.head}']) != '0';
    return GitPreview._(target, List.unmodifiable(changes), outgoing, files, deletions, blobs);
  }

  Future<Set<String>> unverifiedOutgoing(Set<String> rejected, Map<String, dynamic>? interrupted) async {
    if (rejected.isEmpty && interrupted == null) return {};
    final outgoing = await _git(['log', '--no-show-signature', '--format=%H %T %P', '@{upstream}..HEAD']);
    final blocked = <String>{};
    for (final line in const LineSplitter().convert(outgoing)) {
      final fields = line.split(' ');
      if (rejected.contains(fields.first) ||
          (interrupted != null &&
              fields[2] == interrupted['parent'] &&
              (fields.length != 3 || fields[1] != interrupted['tree']))) {
        blocked.add(fields.first);
      }
    }
    return blocked;
  }

  Future<void> revalidate(GitPreview preview) async {
    final current = await this.preview(preview._files, preview._deletions);
    final target = preview.target;
    if (current.target.binding != target.binding ||
        current.target.head != target.head ||
        !listEquals(current.changes, preview.changes) ||
        current.outgoing != preview.outgoing) {
      throw _changed;
    }
  }

  Future<String> commit(GitPreview preview, String message, {Future<void> Function(String)? beforeCommit}) async {
    if (message.trim().isEmpty || message.contains('\x00') || preview.changes.isEmpty) {
      throw const _GitFailure('A commit requires changes and a nonblank message.');
    }
    await revalidate(preview);
    final target = preview.target;
    try {
      for (var i = 0; i < preview.changes.length; i += 100) {
        await _git(['add', '--', ...preview.changes.skip(i).take(100)]);
      }
      final tree = await _git(['write-tree']);
      final staged = await _git([
        'diff-tree',
        '-r',
        '--no-renames',
        '--ignore-submodules=none',
        '--name-only',
        '-z',
        target.head,
        tree,
      ]);
      if (!setEquals(staged.split('\x00').toSet()..remove(''), preview.changes.toSet()) ||
          !mapEquals(await _tree(tree), preview._blobs)) {
        throw const _GitFailure('Staged files differ from the preview. Check Git filters and line endings.');
      }
      final checked = await inspect();
      if (checked.binding != target.binding || checked.head != target.head) throw _changed;
      await beforeCommit?.call(tree);
      if (tree != await _git(['write-tree'])) throw _index;
      await _git([
        'commit',
        '-m',
        message,
      ], failure: const _GitFailure('Commit failed. Check identity, signing and hooks.'));
      final oid = await _git(['rev-parse', 'HEAD']);
      if (await _git(['show', '-s', '--no-show-signature', '--format=%T %P', oid]) != '$tree ${target.head}') {
        throw _GitFailure('Local commit $oid differs from the preview. Inspect it before publishing.');
      }
      return oid;
    } on _GitFailure catch (error) {
      throw _GitFailure('$error Check the index for staged changes.');
    }
  }

  Future<void> push(GitTarget target, String oid) async {
    final current = await inspect();
    if (current.binding != target.binding || current.head != oid) throw _changed;
    final ref = 'refs/heads/${current.targetBranch}';
    final tip = await _git([
      'ls-remote',
      '--refs',
      current.remote,
      ref,
    ], failure: const _GitFailure('Cannot verify the remote branch. Check connectivity and credentials.'));
    if (tip == '$oid\t$ref') return;
    if (!tip.endsWith('\t$ref') || tip.contains('\n')) throw _routing;
    await _git([
      'merge-base',
      '--is-ancestor',
      tip.split('\t').first,
      oid,
    ], failure: const _GitFailure('Remote history changed. Reconcile it outside Elseplane.'));
    final checked = await inspect();
    if (checked.binding != target.binding || checked.head != oid) throw _changed;
    await _git([
      'push',
      '--no-follow-tags',
      '--recurse-submodules=no',
      current.remote,
      '$oid:$ref',
    ], failure: const _GitFailure('Git rejected the push or could not confirm it.'));
  }
}
