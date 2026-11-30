import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/github/github_public_share_client.dart';
import 'package:elseplane/github/github_share_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const int _mib = 1024 * 1024;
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
    expect(parsed.canvasDirectory, 'Ünicode #?');
    expect(parsed.canvasName, 'Demo %2F');
    expect(parsed.canvasPath, link.canvasPath);
    expect(
      parsed.rawUri(parsed.canvasPath).toString(),
      'https://raw.githubusercontent.com/Owner/repo/refs%2Fheads%2Fchore%2Ftab-ref/%C3%9Cnicode%20%23%3F/Demo%20%252F.canvas.json',
    );
    expect(GitHubShareLink.parse(_link.uri).canvasDirectory, '');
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

  test('requests the document first, then stops scheduling on failure and settles active images', () async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    addTearDown(client.dispose);
    final document = client.loadDocument(_link);
    expect(httpClient.requests.single.request.url, _link.rawUri(_link.canvasPath));
    final current = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        TextElementData(
          id: 'title',
          position: Offset.zero,
          width: 200,
          height: null,
          markdown: '# Title',
          style: const TextNodeStyle(fontFamily: 'Inter'),
        ),
      ],
      outline: [CanvasOutlineNode(elementId: 'title')],
    );
    httpClient.requests.single.reply(200, [utf8.encode(jsonEncode(current.toJson()))]);
    expect(await document, current);

    final paths = List.generate(12, _path);
    final results = <String, Uint8List?>{};
    final attempt = client.loadAttachments(_link, [...paths, paths.first], (path, bytes) => results[path] = bytes);
    final rejected = expectLater(attempt, throwsA(_failure));
    var finished = false;
    unawaited(rejected.then((_) => finished = true));
    expect(httpClient.requests, hasLength(9));
    httpClient.requests[1].reply(302);
    await Future<void>.delayed(Duration.zero);
    expect(finished, isFalse);
    httpClient.requests[2].reply(404);
    for (final pending in httpClient.requests.skip(3)) {
      pending.reply(200, [
        [42],
      ]);
    }
    await rejected;
    expect(httpClient.requests, hasLength(9));
    expect(results.keys, unorderedEquals(paths.sublist(1, 8)));
    expect(results[paths[1]], isNull);
    expect(results[paths[2]], [42]);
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

    final tenMib = Uint8List(10 * _mib);
    for (var index = 0; index < 13; index++) {
      final attachment = client.loadAttachments(_link, [
        _path(index),
      ], (_, bytes) => expect(bytes, hasLength(tenMib.length)));
      httpClient.requests.last.reply(200, [tenMib]);
      await attachment;
    }

    final tooBig = client.loadAttachments(_link, [_path(13)], (_, _) => fail('Oversized body produced a result'));
    httpClient.requests.last.reply(200, [
      tenMib,
      [1],
    ]);
    await expectLater(tooBig, throwsA(_failure.having((error) => error.message, 'message', contains('file'))));

    final received = <String>[];
    final pair = client.loadAttachments(_link, [_path(13), _path(14)], (path, _) => received.add(path));
    final pending = httpClient.requests[httpClient.requests.length - 2].openBody()
      ..add(Uint8List.sublistView(tenMib, 0, 6 * _mib));
    await Future<void>.delayed(Duration.zero);
    httpClient.requests.last.reply(200, [Uint8List.sublistView(tenMib, 0, 5 * _mib)]);
    final exceeded = expectLater(
      pair,
      throwsA(_failure.having((error) => error.message, 'message', contains('140 MiB'))),
    );
    await Future<void>.delayed(Duration.zero);
    await pending.close();
    await exceeded;
    expect(received, [_path(13)]);
  });

  testWidgets('deadline covers stalled bodies and aborts only the timed out request', (tester) async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    addTearDown(client.dispose);
    final attempt = client.loadDocument(_link);
    var settled = false;
    final rejected = expectLater(
      attempt,
      throwsA(_failure.having((error) => error.message, 'message', contains('timed out'))),
    ).then((_) => settled = true);
    await tester.pump(const Duration(seconds: 10));
    final pending = httpClient.requests.single.openBody()..add([42]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(settled, isTrue);
    await rejected;
    expect(httpClient.requests.single.aborted, isTrue);
    expect(httpClient.closed, isFalse);
    unawaited(pending.close());
  });

  test('dispose aborts active bodies and prevents late callbacks or new reads', () async {
    final httpClient = _TestClient();
    final client = GitHubPublicShareClient(httpClient);
    final attempt = client.loadAttachments(_link, [_path(0)], (_, _) => fail('Disposed client emitted a result'));
    final rejected = expectLater(attempt, throwsA(_failure));
    final pending = httpClient.requests.single.openBody()..add([42]);
    await Future<void>.delayed(Duration.zero);
    client.dispose();
    await rejected;
    await httpClient.requests.single.request.abortTrigger!.timeout(const Duration(seconds: 2));
    expect(httpClient.closed, isTrue);
    await pending.close();
    await expectLater(client.loadDocument(_link), throwsA(_failure));
    expect(httpClient.requests, hasLength(1));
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
