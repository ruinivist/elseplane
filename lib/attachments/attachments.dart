// Keeps every picture and PDF under the reference that documents use for it.

import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

/// Stores bytes by reference, `attachments/<uuid>.<ext>`. A reference never gets different bytes.
class Attachments {
  Attachments(this._store);

  final AttachmentStore _store;
  final _added = StreamController<String>.broadcast();
  final _writing = <String, Future<void>>{};
  List<String>? _held;
  var _holders = 0;

  /// The reference of each file once it is stored, or once the [holdAdded] it was stored in has ended.
  Stream<String> get added => _added.stream;

  /// Null if there is no such file. An empty file counts as missing, because a browser write that fails leaves one.
  Future<Uint8List?> read(String reference) async {
    validateAttachmentReference(reference);
    final bytes = await _store.readIfExists(reference);
    return bytes == null || bytes.isEmpty ? null : bytes;
  }

  /// Stores a new file and returns its reference.
  Future<String> add(Uint8List bytes, String extension) async {
    final reference = 'attachments/${const Uuid().v4()}.$extension';
    validateAttachmentReference(reference);
    await _store.write(reference, bytes);
    announce(reference);
    return reference;
  }

  /// Stores a file that already has a reference and returns the reference to use. It differs from [reference] only if
  /// that one holds other bytes. Then it comes from [bytes], so adopting them again gives the same one.
  Future<String> adopt(String reference, Uint8List bytes) async {
    validateAttachmentReference(reference);
    if (await _put(reference, bytes)) return reference;
    final name = const Uuid().v4(config: V4Options(sha256.convert(bytes).bytes.sublist(0, 16), null));
    final renamed = 'attachments/$name.${reference.split('.').last}';
    if (await _put(renamed, bytes)) return renamed;
    throw StateError('Attachment holds other bytes: $renamed');
  }

  /// Tells listeners of [added] that a file they could not read is here.
  void announce(String reference) => (_held?.add ?? _added.add)(reference);

  /// Announces files stored during [action] only when it has finished or failed. An open canvas saves the shape of a
  /// picture that arrives, which an import would take for an edit. Actions that overlap are announced together.
  Future<T> holdAdded<T>(Future<T> Function() action) async {
    final held = _held ??= [];
    _holders++;
    try {
      return await action();
    } finally {
      if (--_holders == 0) {
        _held = null;
        held.forEach(_added.add);
      }
    }
  }

  /// Returns false if [reference] holds other bytes. Calls for one reference run one at a time.
  Future<bool> _put(String reference, Uint8List bytes) async {
    while (_writing[reference] != null) {
      await _writing[reference];
    }
    final done = Completer<void>();
    _writing[reference] = done.future;
    try {
      return await _store.withLock(reference, () async {
        final existing = await read(reference);
        if (existing != null) return listEquals(existing, bytes);
        await _store.write(reference, bytes);
        announce(reference);
        return true;
      });
    } finally {
      unawaited(_writing.remove(reference));
      done.complete();
    }
  }
}
