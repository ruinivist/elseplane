import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/github/bounded_request.dart';
import 'package:elseplane/github/github_share_link.dart';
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
  final _disposed = Completer<void>();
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
      while (!_disposed.isCompleted && failure == null && paths.moveNext()) {
        final path = paths.current;
        try {
          final bytes = await _read(link.rawUri(path), attachmentMaximumBytes, allowMissing: true);
          if (!_disposed.isCompleted) await onResult(path, bytes);
        } on GitHubShareFailure catch (error) {
          failure ??= error;
        } on FormatException {
          failure ??= const GitHubShareFailure('The shared canvas has an invalid attachment path.');
        }
      }
    }

    await Future.wait(List.generate(_attachmentConcurrency, (_) => worker()));
    if (_disposed.isCompleted) throw _canceled;
    if (failure != null) throw failure!;
  }

  Future<Uint8List?> _read(Uri uri, int maximumBytes, {required bool allowMissing}) async {
    if (_disposed.isCompleted) throw _canceled;
    var received = 0;
    var complete = false;
    try {
      final response = await sendBounded(
        _client,
        'GET',
        uri,
        followRedirects: false,
        maximumBytes: maximumBytes,
        trustsDeclaredLength: true,
        cancelled: _disposed.future,
        onBytes: (count) {
          if (count > _canvasMaximumBytes - _totalBytes) {
            throw const GitHubShareFailure('The shared canvas exceeds the 250 MB download size limit.');
          }
          received += count;
          _totalBytes += count;
        },
      );
      if (_disposed.isCompleted) throw _canceled;
      switch (response.statusCode) {
        case 200:
          complete = true;
          return response.bodyBytes;
        case 404 when allowMissing:
          return null;
        case 404:
          throw const GitHubShareFailure('The shared canvas was not found.');
        case 429:
          throw const GitHubShareFailure('GitHub is rate limiting these requests. Try again later.');
        case _:
          throw const GitHubShareFailure('GitHub could not serve the shared file.');
      }
    } on http.RequestAbortedException {
      throw _canceled;
    } on http.ClientException {
      throw const GitHubShareFailure('A network error interrupted the shared canvas download.');
    } on TimeoutException {
      throw const GitHubShareFailure('The shared canvas request timed out.');
    } on ResponseTooLarge {
      throw const GitHubShareFailure('A shared file exceeds its download size limit.');
    } finally {
      if (!complete) _totalBytes -= received;
    }
  }

  void dispose() {
    if (_disposed.isCompleted) return;
    _disposed.complete();
    _client.close();
  }
}
