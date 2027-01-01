// Coordinates the durable library, private publishing records and native jobs.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/publishing/git_repository_native.dart';
import 'package:elseplane/publishing/mirror_native.dart';
import 'package:elseplane/publishing/mirror_source.dart';
import 'package:elseplane/publishing/publisher.dart';
import 'package:elseplane/publishing/publishing_settings_native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

PublisherFactory nativePublisher(String supportPath) =>
    ({
      required library,
      required attachments,
      required beginTransfer,
      required endTransfer,
      required resumeInput,
      required report,
    }) => NativePublisher(
      supportPath: supportPath,
      library: library,
      attachments: attachments,
      beginTransfer: beginTransfer,
      endTransfer: endTransfer,
      resumeInput: resumeInput,
      report: report,
    );

class NativePublisher extends ChangeNotifier implements Publisher {
  NativePublisher({
    required this.supportPath,
    required this.library,
    required Attachments attachments,
    required this.beginTransfer,
    required this.endTransfer,
    required this.resumeInput,
    required this.report,
  }) : _source = MirrorSource(attachments) {
    library.addListener(_libraryChanged);
    ready = _run(_restore);
  }

  final String supportPath;
  final LibraryController library;
  final bool Function() beginTransfer;
  final VoidCallback endTransfer;
  final VoidCallback resumeInput;
  final ValueChanged<String> report;
  final MirrorSource _source;
  late final Future<void> ready;
  late final _file = File(p.join(supportPath, 'publishing.json'));
  final _images = <String>{};
  CanvasLibrary? _scheduled;
  var _records = <String, dynamic>{};
  Future<void> _writes = Future.value();
  var _disposed = false;
  var _requested = false;
  var _full = true;
  var _busy = false;
  var _pushing = false;
  var _paused = false;
  var _dismissed = false;
  var _restored = false;
  ({String text, bool error})? _message;
  String? _problem;
  MirrorConflict? _conflict;

  @override
  Widget get settings => PublishingSettings(publisher: this);
  String? get root => _records['active'] as String?;
  String? get output => root == null ? null : p.join(root!, 'Elseplane');
  Map<String, dynamic> get _entry => _records[root] as Map<String, dynamic>;
  Map<String, dynamic> get _mirror => _entry['mirror'] as Map<String, dynamic>;
  bool get git => root != null && _entry['binding'] != null;
  String? get destination => git ? _entry['label'] as String : null;
  String? get pending => git ? _entry['pending'] as String? : null;
  bool get busy => _busy;
  bool get pushing => _pushing;
  bool get paused => _paused;
  bool get available => _restored && !_busy && !_pushing;
  String? get message => _message?.text;
  bool get messageIsError => _message?.error ?? false;
  String? get problem => _problem;
  MirrorConflict? get conflict => _dismissed ? null : _conflict;

  void _update() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    library.removeListener(_libraryChanged);
    super.dispose();
  }

  Future<void> _restore() async {
    final kind = FileSystemEntity.typeSync(_file.path, followLinks: false);
    if (kind != FileSystemEntityType.notFound) {
      if (kind != FileSystemEntityType.file) throw const FormatException('Invalid publishing state file.');
      final data = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      final body = data['body'] as String;
      if (data['sha256'] != sha256.convert(utf8.encode(body)).toString()) {
        throw const FormatException('Damaged publishing records. No files were changed.');
      }
      final records = jsonDecode(body) as Map<String, dynamic>;
      final active = records['active'] as String?;
      if (active != null && (!p.isAbsolute(active) || records[active] is! Map<String, dynamic>)) {
        throw const FormatException('Invalid publishing destination.');
      }
      _records = records;
    }
    _restored = true;
    if (root != null) await _refresh();
  }

  // A push can finish while the mirror is writing its recovery journal.
  Future<void> _save() {
    final body = jsonEncode(_records);
    final result = _writes.then((_) async {
      final temp = File('${_file.path}.${const Uuid().v4()}.tmp');
      await temp.create(exclusive: true);
      try {
        await temp.writeAsString(
          jsonEncode({'body': body, 'sha256': sha256.convert(utf8.encode(body)).toString()}),
          flush: true,
        );
        await temp.rename(_file.path);
      } finally {
        if (temp.existsSync()) await temp.delete();
      }
    });
    _writes = result.catchError((Object _) {});
    return result;
  }

  void _libraryChanged() {
    if (root == null || !library.hasDurableLibrary) return;
    final saved = library.library;
    if (identical(_scheduled, saved) || listEquals(_scheduled?.files, saved.files)) return;
    _scheduled = saved;
    _schedule();
  }

  @override
  void attachmentsChanged(Set<String> references) {
    if (root == null) return;
    _images.addAll(references);
    _schedule();
  }

  void _schedule() {
    _requested = true;
    if (!_busy && !_paused && !_disposed) unawaited(_run(_refresh));
  }

  void _fail(String text) {
    _message = (text: text, error: true);
    if (!_disposed) report(text);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || _disposed) return;
    _busy = true;
    _update();
    try {
      await action();
    } on Object catch (error) {
      _fail(_describe(error));
    } finally {
      _busy = false;
      _update();
      if (_requested && root != null && !_paused && !_disposed) _schedule();
    }
  }

  String _describe(Object error) => switch (error) {
    FileSystemException() => 'Cannot access ${error.path ?? 'publishing files'}. Check storage and permissions.',
    FormatException() => error.message,
    Exception() => error.toString().replaceFirst('Exception: ', ''),
    _ => 'Could not complete publishing. Check the destination and retry.',
  };

  Future<void> _refresh({MirrorConflict? overwrite}) async {
    _requested = false;
    if (!library.hasDurableLibrary || root == null || _disposed) return;
    final saved = _scheduled = library.library;
    final images = {..._images};
    _images.clear();
    try {
      await _source.prepare(saved, images, full: _full);
      if (_disposed || _requested) return;
      await Mirror(root!, supportPath).refresh(
        identity: _entry['identity'] as String,
        state: _mirror,
        save: _save,
        files: _source.files,
        directories: _source.directories,
        read: _source.read,
        overwrite: overwrite,
      );
      _full = false;
      _paused = false;
      _conflict = null;
      _problem = null;
    } on Object catch (error) {
      _full = true;
      if (_requested && error is! MirrorConflict) return;
      _paused = true;
      _dismissed = false;
      _conflict = error is MirrorConflict ? error : null;
      _problem = error is MirrorConflict ? 'External changes detected.' : _describe(error);
      if (!_disposed) report('Mirror paused. $_problem Check Settings → Sync.');
    }
  }

  Future<void> configure(
    String? path, {
    required bool useGit,
    required Future<bool> Function(String output, String? target) confirm,
  }) => _run(() async {
    if (_pushing || !_restored) return;
    _message = null;
    final next = {..._records, 'active': path};
    if (path != null) {
      if (!p.isAbsolute(path) || path != p.normalize(path)) {
        throw const FormatException('Select an absolute folder path.');
      }
      for (final other in _records.keys.where(p.isAbsolute)) {
        if (other == path) continue;
        final output = p.join(path, 'Elseplane');
        final previous = p.join(other, 'Elseplane');
        if (p.isWithin(previous, output) || p.isWithin(output, previous)) {
          throw const FormatException('Choose a folder outside existing mirrors.');
        }
      }
      final existing = _records[path] as Map<String, dynamic>?;
      final identity = await Mirror(path, supportPath).validate(identity: existing?['identity'] as String?);
      final target = useGit ? await GitRepository(path).inspect(initial: existing == null) : null;
      final label = target == null ? null : '${target.branch} → ${target.remote}/${target.targetBranch}';
      if (_disposed || !await confirm(p.join(path, 'Elseplane'), label)) return;
      next[path] = <String, dynamic>{
        'identity': identity,
        'mirror': existing?['mirror'] ?? <String, dynamic>{},
        'label': label,
        'binding': target?.binding,
        if (existing?['rejected'] != null) 'rejected': existing!['rejected'],
        if (existing?['verifying'] != null) 'verifying': existing!['verifying'],
        if (target != null && target.binding == existing?['binding']) 'pending': existing?['pending'],
      };
    }
    final previous = _records;
    _records = next;
    try {
      await _save();
    } on Object {
      _records = previous;
      rethrow;
    }
    _full = true;
    _scheduled = null;
    _problem = null;
    _conflict = null;
    _paused = false;
    await _refresh();
  });

  void dismissConflict() {
    _dismissed = true;
    _update();
  }

  Future<void> retry({MirrorConflict? overwrite}) => _run(() async {
    if (overwrite != null && overwrite != _conflict) return;
    _message = null;
    _full = true;
    await _refresh(overwrite: overwrite);
  });

  Future<void> publish(Future<String?> Function(GitPreview preview) confirm) async {
    if (!available || !git || _paused || pending != null) return;
    var push = false;
    await _run(() async {
      if (!beginTransfer()) return;
      try {
        _message = null;
        await library.flush();
        if (!library.hasDurableLibrary) {
          _message = (text: 'Nothing to publish.', error: false);
          return;
        }
        resumeInput();
        _full = true;
        await _refresh();
        if (_paused || _disposed) return;
        if (_requested) throw const FormatException('Library changed. Review the latest version and retry.');
        final repo = GitRepository(root!);
        final preview = await repo.preview(mirrorFiles(_mirror), mirrorDeletions(_mirror));
        _checkBinding(preview.target);
        await _checkOutgoing(repo);
        if (preview.changes.isEmpty && !preview.outgoing) {
          _message = (text: 'Nothing to publish.', error: false);
          return;
        }
        final text = await confirm(preview);
        if (text == null || _disposed) return;
        if (_images.isNotEmpty) throw const FormatException('Images changed. Review the latest version and retry.');
        await _validateCheckout();
        final String oid;
        if (preview.changes.isEmpty) {
          await repo.revalidate(preview);
          oid = preview.target.head;
        } else {
          try {
            oid = await repo.commit(
              preview,
              text,
              beforeCommit: (tree) async {
                _entry['verifying'] = {'parent': preview.target.head, 'tree': tree};
                await _save();
              },
            );
          } on Object {
            if (_entry['verifying'] != null) await _recordRejections(repo);
            rethrow;
          }
          _entry.remove('verifying');
        }
        clearMirrorDeletions(_mirror);
        _entry['pending'] = oid;
        await _save();
        push = true;
      } finally {
        endTransfer();
      }
    });
    if (push) await _push();
  }

  void _checkBinding(GitTarget target) {
    if (target.binding != _entry['binding']) {
      throw const FormatException('Branch or upstream changed. Check the repository in Settings.');
    }
  }

  Future<String> _validateCheckout() => Mirror(root!, supportPath).validate(
    identity: _entry['identity'] as String,
    outputIdentity: _mirror['outputId'] as String,
  );

  Future<Set<String>> _recordRejections(GitRepository repo) async {
    final rejected = Set<String>.from(_entry['rejected'] as List? ?? const []);
    final verifying = _entry['verifying'] as Map<String, dynamic>?;
    final blocked = await repo.unverifiedOutgoing(rejected, verifying);
    if (verifying != null) {
      _entry['rejected'] = {...rejected, ...blocked}.toList();
      _entry.remove('verifying');
      await _save();
    }
    return blocked;
  }

  Future<void> _checkOutgoing(GitRepository repo) async {
    final blocked = await _recordRejections(repo);
    if (blocked.isNotEmpty) {
      throw FormatException(
        'Unverified commit ${blocked.first} is still in outgoing history. Reconcile it in Git first.',
      );
    }
  }

  Future<void> forgetPush(String oid) => _run(() async {
    if (_pushing || pending != oid) return;
    _entry.remove('pending');
    try {
      await _save();
      _message = (text: 'Retry cleared. The local commit is unchanged.', error: false);
    } on Object {
      _entry['pending'] = oid;
      rethrow;
    }
  });

  Future<void> retryPush() async {
    if (!available || _paused || pending == null) return;
    await _run(_refresh);
    if (!_paused && !_busy) await _push();
  }

  Future<void> _push() async {
    final oid = pending;
    if (oid == null || _pushing || _disposed || _paused) return;
    _pushing = true;
    _message = null;
    _update();
    try {
      await _validateCheckout();
      final repo = GitRepository(root!);
      final target = await repo.inspect();
      _checkBinding(target);
      if (target.head != oid) throw const FormatException('HEAD changed. Check the local commit before pushing.');
      await repo.push(target, oid);
      _entry.remove('pending');
      await _save();
      _message = (text: 'Pushed $oid.', error: false);
    } on Object catch (error) {
      _fail('Local commit $oid. ${_describe(error)}');
    } finally {
      _pushing = false;
      _update();
    }
  }
}
