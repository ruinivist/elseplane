// Supplies the pictures and PDFs of a shared canvas from its public repository.

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/project/portable_paths.dart';
import 'package:elseplane/sync/github/github_public_share_client.dart';
import 'package:elseplane/sync/github/github_share_link.dart';

/// Downloads a file the first time it is read, and keeps files in memory as long as the page is open.
///
/// A file that could not be downloaded fails every read until [retryFailed].
class GitHubShareAttachments extends AttachmentStore {
  GitHubShareAttachments(this._client, this._link, {required this.onFailure});

  static const _concurrentDownloads = 8;

  final GitHubPublicShareClient _client;
  final GitHubShareLink _link;

  /// Called for the first failure only, until [retryFailed].
  final void Function(String message) onFailure;

  /// Files that are downloading, here, or missing from the repository, which gives null.
  final _files = <String, Future<Uint8List?>>{};
  final _failed = <String, GitHubShareFailure>{};
  final _waiting = Queue<({String reference, Completer<Uint8List?> result})>();
  var _downloading = 0;

  @override
  Future<Uint8List?> readIfExists(String reference) async {
    if (_failed[reference] case final failure?) throw failure;
    return await _files.putIfAbsent(reference, () {
      final result = Completer<Uint8List?>();
      _waiting.add((reference: reference, result: result));
      _startDownloads();
      return result.future;
    });
  }

  @override
  Future<void> write(String reference, Uint8List bytes) async {
    validateAttachmentSize(bytes.length, 'Attachment exceeds $attachmentMaximumLabel.');
    _files[reference] = Future.value(bytes);
  }

  /// Downloads only what failed. [onArrived] gets each file that is here now, because its readers have given up on it.
  void retryFailed(void Function(String reference) onArrived) {
    final references = _failed.keys.toList();
    _failed.clear();
    for (final reference in references) {
      unawaited(
        readIfExists(reference).then(
          (bytes) {
            if (bytes != null) onArrived(reference);
          },
          // onFailure has reported it.
          onError: (Object _) {},
        ),
      );
    }
  }

  void _startDownloads() {
    while (_downloading < _concurrentDownloads && _waiting.isNotEmpty) {
      _downloading++;
      unawaited(_download(_waiting.removeFirst()));
    }
  }

  Future<void> _download(({String reference, Completer<Uint8List?> result}) file) async {
    try {
      final path = joinPath(parentPath(_link.canvasPath), file.reference);
      file.result.complete(await _client.loadAttachment(_link, path));
    } on Object catch (error) {
      final failure = error is GitHubShareFailure
          ? error
          : const GitHubShareFailure('GitHub could not serve the shared file.');
      final isFirst = _failed.isEmpty;
      // The files still waiting would likely fail too, so they wait for the retry as well.
      for (final (:reference, :result) in [file, ..._waiting]) {
        unawaited(_files.remove(reference));
        _failed[reference] = failure;
        result.completeError(failure);
      }
      _waiting.clear();
      if (isFirst) onFailure(failure.message);
    }
    _downloading--;
    _startDownloads();
  }
}
