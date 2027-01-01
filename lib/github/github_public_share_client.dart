import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/github/github_share_link.dart';
import 'package:elseplane/github/transfer_timeout.dart';
import 'package:http/http.dart' as http;

final class GitHubShareFailure implements Exception {
  const GitHubShareFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

final class GitHubPublicShareClient {
  GitHubPublicShareClient(this._client);

  static const int _documentMaximumBytes = 32 * 1024 * 1024;
  static const int _canvasMaximumBytes = 250 * 1000 * 1000;
  static const _attachmentConcurrency = 8;
  static const GitHubShareFailure _canceled = GitHubShareFailure('The shared canvas request was canceled.');

  final http.Client _client;
  final _active = <void Function()>{};
  var _disposed = false;
  var _totalBytes = 0;

  Future<CanvasDocument> loadDocument(GitHubShareLink link) async {
    final bytes = (await _read(link.rawUri(link.canvasPath), _documentMaximumBytes, allowMissing: false))!;
    try {
      return CanvasDocument.fromJson(jsonDecode(utf8.decode(bytes)));
    } on FormatException {
      _totalBytes -= bytes.length;
      throw const GitHubShareFailure('The shared canvas document is invalid or unsupported.');
    }
  }

  Future<void> loadAttachments(
    GitHubShareLink link,
    Iterable<String> fullPaths,
    FutureOr<void> Function(String, Uint8List?) onResult,
  ) async {
    final paths = fullPaths.toSet().iterator;
    GitHubShareFailure? failure;

    Future<void> worker() async {
      while (!_disposed && failure == null && paths.moveNext()) {
        final path = paths.current;
        try {
          final bytes = await _read(link.rawUri(path), attachmentMaximumBytes, allowMissing: true);
          if (!_disposed) await onResult(path, bytes);
        } on GitHubShareFailure catch (error) {
          failure ??= error;
        } on FormatException {
          failure ??= const GitHubShareFailure('The shared canvas has an invalid attachment path.');
        }
      }
    }

    await Future.wait(List.generate(_attachmentConcurrency, (_) => worker()));
    if (_disposed) throw _canceled;
    if (failure != null) throw failure!;
  }

  Future<Uint8List?> _read(Uri uri, int maximumBytes, {required bool allowMissing}) async {
    if (_disposed) throw _canceled;
    final abort = Completer<void>();
    final canceled = Completer<GitHubShareFailure>();
    void cancel() {
      if (!canceled.isCompleted) canceled.complete(_canceled);
    }

    final output = BytesBuilder(copy: false);
    Timer startTimer() => Timer(stalledAfter, () {
      if (!canceled.isCompleted) canceled.complete(const GitHubShareFailure('The shared canvas request timed out.'));
    });
    var timer = startTimer();
    _active.add(cancel);
    StreamSubscription<List<int>>? subscription;
    var complete = false;
    try {
      final request = http.AbortableRequest('GET', uri, abortTrigger: abort.future)..followRedirects = false;
      final response = await Future.any([
        _client.send(request),
        canceled.future.then<http.StreamedResponse>((failure) => throw failure),
      ]);
      if (response.statusCode == 404) {
        if (allowMissing) return null;
        throw const GitHubShareFailure('The shared canvas was not found.');
      }
      if (response.statusCode == 429) {
        throw const GitHubShareFailure('GitHub is rate limiting these requests. Try again later.');
      }
      if (response.statusCode != 200) {
        throw const GitHubShareFailure('GitHub could not serve the shared file.');
      }
      const fileTooLarge = GitHubShareFailure('A shared file exceeds its download size limit.');
      if ((response.contentLength ?? 0) > maximumBytes) throw fileTooLarge;

      final body = Completer<void>();
      subscription = response.stream.listen(
        (chunk) {
          if (body.isCompleted || canceled.isCompleted) return;
          timer.cancel();
          timer = startTimer();
          if (chunk.length > maximumBytes - output.length) {
            body.completeError(fileTooLarge);
          } else if (chunk.length > _canvasMaximumBytes - _totalBytes) {
            body.completeError(const GitHubShareFailure('The shared canvas exceeds the 250 MB download size limit.'));
          } else {
            output.add(chunk);
            _totalBytes += chunk.length;
          }
        },
        onError: (Object error, StackTrace stack) {
          if (!body.isCompleted) body.completeError(error, stack);
        },
        onDone: () {
          if (!body.isCompleted) body.complete();
        },
      );
      await Future.any([
        body.future,
        canceled.future.then<void>((failure) => throw failure),
      ]);
      if (_disposed) throw _canceled;
      final bytes = output.takeBytes();
      complete = true;
      return bytes;
    } on http.ClientException {
      throw const GitHubShareFailure('A network error interrupted the shared canvas download.');
    } finally {
      timer.cancel();
      _active.remove(cancel);
      if (!complete) {
        _totalBytes -= output.length;
        abort.complete();
        if (subscription != null) unawaited(subscription.cancel().catchError((Object _) {}));
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final cancel in _active) {
      cancel();
    }
    _client.close();
  }
}
