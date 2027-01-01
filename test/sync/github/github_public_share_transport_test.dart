import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/sync/github/github_public_share_client.dart';
import 'package:elseplane/sync/github/github_share_attachments.dart';
import 'package:elseplane/sync/github/github_share_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../canvas/frame_fixture.dart';

const int _mib = 1024 * 1024;
const int _mb = 1000 * 1000;
final _link = GitHubShareLink(
  owner: 'Owner',
  repository: 'repo',
  branch: 'chore/tab-ref',
  canvasPath: 'Demo.canvas.json',
);
final TypeMatcher<GitHubShareFailure> _failure = isA<GitHubShareFailure>();

void main() {
  test('round trips literal special characters and an encoded branch', () {
    final link = GitHubShareLink(
      owner: 'Owner',
      repository: 'repo',
      branch: 'chore/tab-ref',
      canvasPath: 'Ünicode #?/Demo %2F.canvas.json',
    );
    expect(
      link.uri.toString(),
      'https://elseplane.ruiny.de/s/gh/Owner/repo/%C3%9Cnicode%20%23%3F/Demo%20%252F.canvas.json?branch=chore%2Ftab-ref',
    );
    final parsed = GitHubShareLink.parse(link.uri);
    expect(parsed.canvasName, 'Demo %2F');
    expect(parsed.canvasPath, link.canvasPath);
    expect(
      parsed.rawUri(parsed.canvasPath).toString(),
      'https://raw.githubusercontent.com/Owner/repo/refs%2Fheads%2Fchore%2Ftab-ref/%C3%9Cnicode%20%23%3F/Demo%20%252F.canvas.json',
    );
  });

  test('recognizes invalid descendants but rejects invalid branch and path input', () {
    expect(GitHubShareLink.matches(Uri.parse('/s/gh')), isTrue);
    expect(GitHubShareLink.matches(Uri.parse('/s/github')), isFalse);
    for (final suffix in [
      '',
      '/owner/repo/Demo.canvas.json',
      '/owner/repo/Demo.canvas.json?branch=',
      '/owner/repo/Demo.canvas.json?branch=main&branch=other',
      '/owner/repo/Demo.canvas.json?branch=a%2F%2Fb',
      '/owner/repo/a%2Fb/Demo.canvas.json?branch=main',
      '/owner/repo/a%5Cb/Demo.canvas.json?branch=main',
      '/owner/repo/a%0Ab/Demo.canvas.json?branch=main',
      '/owner/repo//Demo.canvas.json?branch=main',
      '/owner/repo/attachments/Demo.canvas.json?branch=main',
      '/owner/repo/.git/Demo.canvas.json?branch=main',
      '/owner/repo/%20.canvas.json?branch=main',
    ]) {
      final uri = Uri.parse('/s/gh$suffix');
      expect(GitHubShareLink.matches(uri), isTrue, reason: suffix);
      expect(() => GitHubShareLink.parse(uri), throwsFormatException, reason: suffix);
    }
  });

  test('fetches only the normalized canvas path and reports a missing file', () async {
    final link = GitHubShareLink.parse(Uri.parse('/s/gh/Owner/repo/Guides/%2e%2e/Demo.canvas.json?branch=main'));
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    addTearDown(client.dispose);
    final attempt = client.loadDocument(link);
    expect(
      httpClient.requests.single.request.url.toString(),
      'https://raw.githubusercontent.com/Owner/repo/refs%2Fheads%2Fmain/Demo.canvas.json',
    );
    httpClient.requests.single.reply(404);
    await expectLater(attempt, throwsA(_failure.having((error) => error.message, 'message', contains('not found'))));
    expect(httpClient.requests, hasLength(1));
  });

  test('downloads eight files at a time, stops at a failure and retries only what failed', () async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    addTearDown(client.dispose);
    final document = client.loadDocument(_link);
    expect(httpClient.requests.single.request.url, _link.rawUri(_link.canvasPath));
    final current = framedDocument;
    httpClient.requests.single.reply(200, [utf8.encode(jsonEncode(current.toJson()))]);
    expect(await document, current);

    final paths = List.generate(12, _path);
    final failures = <String>[];
    final files = GitHubShareAttachments(client, _link, onFailure: failures.add);
    final results = <String, Uint8List?>{};
    final failed = <String>[];
    Future<void> read(String path) async {
      try {
        results[path] = await files.readIfExists(path);
      } on GitHubShareFailure {
        failed.add(path);
      }
    }

    final reads = Future.wait([...paths, paths[1]].map(read));
    await pumpEventQueue();
    expect(httpClient.requests, hasLength(9));
    httpClient.requests[1].reply(302);
    httpClient.requests[2].reply(404);
    httpClient.requests[3].reply(503);
    for (final pending in httpClient.requests.skip(4)) {
      pending.reply(200, [
        [42],
      ]);
    }
    await reads;
    expect(failed, unorderedEquals([paths[0], paths[2], ...paths.skip(8)]));
    expect(failures, hasLength(1));
    expect(results.keys, unorderedEquals([paths[1], ...paths.sublist(3, 8)]));
    expect(results[paths[1]], isNull);
    expect(results[paths[3]], [42]);

    await expectLater(files.readIfExists(paths[0]), throwsA(_failure));
    expect(httpClient.requests, hasLength(9));
    final arrived = <String>[];
    files.retryFailed(arrived.add);
    await pumpEventQueue();
    final retried = httpClient.requests.skip(9).toList();
    expect(retried.map((pending) => pending.request.url), unorderedEquals(failed.map(_link.rawUri)));
    for (final pending in retried) {
      pending.reply(200, [
        [43],
      ]);
    }
    await pumpEventQueue();
    expect(arrived, unorderedEquals(failed));
    expect(await files.readIfExists(paths[0]), [43]);
    expect(httpClient.requests, hasLength(9 + retried.length));
    expect(failures, hasLength(1));
    for (final item in httpClient.requests) {
      expect(item.request.method, 'GET');
      expect(item.request.url.host, 'raw.githubusercontent.com');
      expect(item.request.headers, isEmpty);
      expect(item.request.followRedirects, isFalse);
    }
  });

  test('rejects an unsupported shared canvas schema', () async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    addTearDown(client.dispose);
    final document = CanvasDocument(background: CanvasBackgroundKind.plain, elements: []);
    final attempt = client.loadDocument(_link);
    httpClient.requests.single.reply(200, [
      utf8.encode(jsonEncode(document.toJson()..['version'] = CanvasDocument.version + 1)),
    ]);
    await expectLater(
      attempt,
      throwsA(
        _failure.having((error) => error.message, 'message', 'The shared canvas document is invalid or unsupported.'),
      ),
    );
    expect(httpClient.requests, hasLength(1));
  });

  test('rejects byte limits and releases bytes reserved by failed attachment bodies', () async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    addTearDown(client.dispose);
    final largeDocument = client.loadDocument(_link);
    httpClient.requests.last.response.complete(
      http.StreamedResponse(const Stream.empty(), 200, contentLength: 32 * _mib + 1),
    );
    await expectLater(largeDocument, throwsA(_failure));

    final largest = Uint8List(40 * _mb);
    final tooBig = client.loadAttachment(_link, _path(13));
    httpClient.requests.last.reply(200, [
      largest,
      [1],
    ]);
    await expectLater(tooBig, throwsA(_failure.having((error) => error.message, 'message', contains('file'))));

    for (var index = 0; index < 6; index++) {
      final attachment = client.loadAttachment(_link, _path(index));
      httpClient.requests.last.reply(200, [largest]);
      expect(await attachment, hasLength(largest.length));
    }

    final fitting = client.loadAttachment(_link, _path(13));
    final exceeding = client.loadAttachment(_link, _path(14));
    final pending = httpClient.requests[httpClient.requests.length - 2].openBody()
      ..add(Uint8List.sublistView(largest, 0, 6 * _mb));
    await Future<void>.delayed(Duration.zero);
    httpClient.requests.last.reply(200, [Uint8List.sublistView(largest, 0, 5 * _mb)]);
    await expectLater(
      exceeding,
      throwsA(_failure.having((error) => error.message, 'message', contains('250 MB'))),
    );
    await pending.close();
    expect(await fitting, hasLength(6 * _mb));
  });

  testWidgets('a download may take any time until it stalls, which aborts only that request', (tester) async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    addTearDown(client.dispose);
    Object? failure;
    unawaited(client.loadDocument(_link).then<void>((_) {}, onError: (Object error) => failure = error));
    await tester.pump(const Duration(seconds: 14));
    final pending = httpClient.requests.single.openBody();
    for (var index = 0; index < 5; index++) {
      pending.add(Uint8List(_mb));
      await tester.pump();
      await tester.pump(const Duration(seconds: 14));
      expect(failure, isNull);
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(failure, _failure.having((error) => error.message, 'message', contains('timed out')));
    expect(httpClient.requests.single.aborted, isTrue);
    expect(httpClient.closed, isFalse);
    unawaited(pending.close());
  });

  test('dispose aborts active downloads and ends waiting reads without new requests', () async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    final files = GitHubShareAttachments(client, _link, onFailure: (_) {});
    final rejected = [
      for (var index = 0; index < 9; index++) expectLater(files.readIfExists(_path(index)), throwsA(_failure)),
    ];
    await pumpEventQueue();
    final pending = httpClient.requests.first.openBody()..add([42]);
    await pumpEventQueue();
    client.dispose();
    await Future.wait(rejected);
    await httpClient.requests.first.request.abortTrigger!.timeout(const Duration(seconds: 2));
    expect(httpClient.closed, isTrue);
    await pending.close();
    await expectLater(client.loadDocument(_link), throwsA(_failure));
    expect(httpClient.requests, hasLength(8));
  });
}

String _path(int index) => 'attachments/00000000-0000-4000-8000-${index.toString().padLeft(12, '0')}.png';

class _TestClient extends http.BaseClient {
  final requests = <_Pending>[];
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final pending = _Pending(request as http.AbortableRequest);
    requests.add(pending);
    return pending.response.future;
  }

  @override
  void close() => closed = true;
}

class _Pending {
  _Pending(this.request) {
    unawaited(request.abortTrigger!.then((_) => aborted = true));
  }

  final http.AbortableRequest request;
  final response = Completer<http.StreamedResponse>();
  bool aborted = false;

  void reply(int status, [List<List<int>> chunks = const []]) {
    response.complete(http.StreamedResponse(Stream.fromIterable(chunks), status));
  }

  StreamController<List<int>> openBody() {
    final controller = StreamController<List<int>>();
    response.complete(http.StreamedResponse(controller.stream, 200));
    return controller;
  }
}
