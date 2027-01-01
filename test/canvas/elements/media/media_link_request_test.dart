import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/media_link.dart';
import 'package:elseplane/canvas/elements/media/media_link_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  final target = recognizeMediaLink('https://open.spotify.com/track/11dFghVXANMlKmJXsNCbNl')!;

  testWidgets('aborts a request stalled before response headers at the deadline', (tester) async {
    var aborted = false;
    final response = Completer<http.StreamedResponse>();
    final client = _AbortAwareClient((request) {
      unawaited(
        request.abortTrigger!.then((_) {
          aborted = true;
          response.completeError(http.RequestAbortedException(request.url));
        }),
      );
      return response.future;
    });

    await _expectDeadline(tester, MediaLinkPreviewLoader(client).load(target));
    expect(aborted, isTrue);
  });

  testWidgets('aborts a response stalled while streaming its body at the deadline', (tester) async {
    var aborted = false;
    final body = StreamController<List<int>>();
    final client = _AbortAwareClient((request) {
      unawaited(
        request.abortTrigger!.then((_) {
          aborted = true;
          body.addError(http.RequestAbortedException(request.url));
          unawaited(body.close());
        }),
      );
      return Future.value(http.StreamedResponse(body.stream, 200));
    });

    await _expectDeadline(tester, MediaLinkPreviewLoader(client).load(target));
    expect(aborted, isTrue);
  });

  testWidgets('times out at the deadline when the client ignores the abort', (tester) async {
    final client = _AbortAwareClient((_) => Completer<http.StreamedResponse>().future);
    await _expectDeadline(tester, MediaLinkPreviewLoader(client).load(target));
  });

  test('keeps bounded parsing and cancels an oversized streamed body', () async {
    final success = _AbortAwareClient(
      (_) async => http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'title': 'Track', 'provider_name': 'Spotify'}))),
        200,
      ),
    );
    addTearDown(success.close);
    expect((await MediaLinkPreviewLoader(success).load(target))?.title, 'Track');

    final bodyCanceled = Completer<void>();
    final requestAborted = Completer<void>();
    late final StreamController<List<int>> body;
    body = StreamController<List<int>>(
      onListen: () {
        body
          ..add(List.filled(mediaLinkMaximumResponseBytes, 0))
          ..add([0]);
        unawaited(body.close());
      },
      onCancel: bodyCanceled.complete,
    );
    final oversized = _AbortAwareClient((request) {
      unawaited(request.abortTrigger!.then((_) => requestAborted.complete()));
      return Future.value(http.StreamedResponse(body.stream, 200));
    });
    addTearDown(oversized.close);
    addTearDown(body.close);

    expect(await MediaLinkPreviewLoader(oversized).load(target), isNull);
    await bodyCanceled.future;
    await requestAborted.future;
  });
}

/// Expects [loading] to stay pending until the five-second deadline, then time out.
Future<void> _expectDeadline(WidgetTester tester, Future<Object?> loading) async {
  Object? error;
  unawaited(loading.then<void>((_) {}, onError: (Object value) => error = value));
  await tester.pump(const Duration(milliseconds: 4999));
  expect(error, isNull);
  await tester.pump(const Duration(milliseconds: 1));
  expect(error, isA<TimeoutException>());
}

class _AbortAwareClient extends http.BaseClient {
  _AbortAwareClient(this.respond);

  final Future<http.StreamedResponse> Function(http.AbortableRequest request) respond;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => respond(request as http.AbortableRequest);

  @override
  void close() {}
}
