// Sends one GitHub request with a limit on its time and its response size.

import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// The longest wait for a response, or for more data once a download has started.
const _stalledAfter = Duration(seconds: 15);

/// An upload shows no progress, so it gets time for its size on a slow connection.
const int _slowestUploadBytesPerSecond = 100 * 1000;

final class ResponseTooLarge implements Exception {
  const ResponseTooLarge();
}

/// Returns the response with its whole body, or with an empty one if the status is not a success.
///
/// Throws [ResponseTooLarge], a [TimeoutException], or an [http.RequestAbortedException] once [cancelled] completes.
/// Whatever ends the request early also aborts it. [onBytes] sees the size of each part and may throw.
///
/// Set [trustsDeclaredLength] to reject a large file before reading it. The declared length of a compressed response
/// can exceed its content, so this only suits a generous [maximumBytes].
Future<http.Response> sendBounded(
  http.Client client,
  String method,
  Uri uri, {
  required int maximumBytes,
  Map<String, String> headers = const {},
  String? body,
  bool followRedirects = true,
  bool trustsDeclaredLength = false,
  Future<void>? cancelled,
  void Function(int count)? onBytes,
}) async {
  final abort = Completer<void>();
  final request = http.AbortableRequest(method, uri, abortTrigger: abort.future)
    ..followRedirects = followRedirects
    ..headers.addAll(headers);
  if (body != null) request.body = body;

  final stopped = Completer<Never>();
  void stop(Object error) {
    if (!stopped.isCompleted) stopped.completeError(error);
  }

  Timer stopAfter(Duration wait) => Timer(wait, () => stop(TimeoutException('GitHub stopped responding', wait)));

  unawaited(cancelled?.then((_) => stop(http.RequestAbortedException(uri))));
  var timer = stopAfter(_stalledAfter + Duration(seconds: request.contentLength ~/ _slowestUploadBytesPerSecond));
  StreamSubscription<List<int>>? download;
  var complete = false;
  try {
    final response = await Future.any([client.send(request), stopped.future]);
    final output = BytesBuilder(copy: false);
    timer.cancel();
    timer = stopAfter(_stalledAfter);
    download = response.stream.listen((chunk) {
      if (stopped.isCompleted) return;
      timer.cancel();
      timer = stopAfter(_stalledAfter);
      try {
        if (chunk.length > maximumBytes - output.length) throw const ResponseTooLarge();
        onBytes?.call(chunk.length);
        output.add(chunk);
      } on Object catch (error) {
        stop(error);
      }
    });
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (trustsDeclaredLength && (response.contentLength ?? 0) > maximumBytes) throw const ResponseTooLarge();
      await Future.any([download.asFuture<void>(), stopped.future]);
      complete = true;
    }
    return http.Response.bytes(output.takeBytes(), response.statusCode, headers: response.headers);
  } finally {
    timer.cancel();
    if (!complete) {
      unawaited(download?.cancel().catchError((Object _) {}));
      abort.complete();
    }
  }
}
