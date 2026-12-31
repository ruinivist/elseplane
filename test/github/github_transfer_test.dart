import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../canvas/frame_fixture.dart';

const _mediatorUrl = 'https://mediator.example';
const _headSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _treeSha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _nextTreeSha = 'cccccccccccccccccccccccccccccccccccccccc';
const _documentSha = 'aed2973e4b8a7ff1b30ff5c4751e5a2b38989e74';
const _imageSha = '1ccd5817b2e1e7c3adefd77769a761a207e1bc91';
const _commitSha = 'ffffffffffffffffffffffffffffffffffffffff';
const _secondCommitSha = '1111111111111111111111111111111111111111';
const _imagePath = 'Folder/attachments/123e4567-e89b-42d3-a456-426614174000.png';
const _secondImagePath = 'Other/attachments/123e4567-e89b-42d3-a456-426614174000.png';

GitHubDestination _destination({String branch = 'main', int accountId = 1}) => GitHubDestination(
  accountId: accountId,
  repositoryId: 2,
  owner: 'owner',
  repository: 'repo',
  branch: branch,
);

final Matcher _invalidData = throwsA(
  isA<GitHubApiException>().having((error) => error.kind, 'kind', GitHubErrorKind.invalidData),
);

GitHubRepository _selectedRepository({String owner = 'owner', String name = 'repo', String branch = 'main'}) =>
    GitHubRepository(
      installationId: 10,
      id: 2,
      owner: owner,
      name: name,
      isPrivate: true,
      defaultBranch: branch,
      canPull: true,
      canPush: true,
      archived: false,
      disabled: false,
    );

http.Response _json(Object? value, {int status = 200}) => http.Response(
  jsonEncode(value),
  status,
  headers: const {'content-type': 'application/json'},
);

final class _StreamingClient extends http.BaseClient {
  _StreamingClient(this._send);

  final Future<http.StreamedResponse> Function(http.BaseRequest) _send;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _send(request);
}

http.Response _token(http.Request request) =>
    _json({'access_token': 'secret-token', 'token_type': 'Bearer', 'scope': '', 'expires_in': 3600});

http.Response _user() => _json({'id': 1, 'login': 'owner'});

http.Response _membership({int id = 2, String branch = 'main', bool canPull = true, String name = 'repo'}) => _json({
  'total_count': 1,
  'repositories': [
    {
      'id': id,
      'name': name,
      'full_name': 'owner/$name',
      'owner': {'login': 'owner'},
      'private': true,
      'default_branch': branch,
      'permissions': {'pull': canPull, 'push': true},
      'archived': false,
      'disabled': false,
    },
  ],
});

http.Response _ref([String sha = _headSha]) => _json({
  'object': {'type': 'commit', 'sha': sha},
});

List<Map<String, Object?>> _entries(List<({String path, String sha, String type, String mode, int? size})> entries) => [
  for (final entry in entries)
    {
      'path': entry.path,
      'sha': entry.sha,
      'type': entry.type,
      'mode': entry.mode,
      if (entry.size != null) 'size': entry.size,
    },
];

Map<String, Object?> _blobEntry(String path, String sha, int size) => {
  'path': path,
  'sha': sha,
  'type': 'blob',
  'mode': '100644',
  'size': size,
};

GitHubApi _api(Future<http.Response> Function(http.Request) github) => GitHubApi(
  mediatorUrl: Uri.parse(_mediatorUrl),
  mediatorClient: MockClient((request) async {
    if (request.url.path == '/oauth/github/token') return _token(request);
    return _json({'error': 'not found'}, status: 404);
  }),
  githubClient: MockClient(github),
);

/// Streams the response to the request whose path ends with [path], and answers the rest from [_snapshot].
({GitHubApi api, StreamController<List<int>> body, bool Function() aborted}) _streamingApi(
  String path,
  List<Map<String, Object?>> tree,
) {
  final body = StreamController<List<int>>();
  var aborted = false;
  final api = GitHubApi(
    mediatorUrl: Uri.parse(_mediatorUrl),
    mediatorClient: MockClient((request) async => _token(request)),
    githubClient: MockClient.streaming((request, _) async {
      if (request.url.path.endsWith(path)) {
        unawaited((request as http.AbortableRequest).abortTrigger!.then((_) => aborted = true));
        return http.StreamedResponse(body.stream, 200);
      }
      final response = _snapshot(http.Request(request.method, request.url), tree);
      return http.StreamedResponse(Stream.value(response.bodyBytes), response.statusCode, headers: response.headers);
    }),
  );
  return (api: api, body: body, aborted: () => aborted);
}

/// Answers the account, branch and tree lookups that start every transfer.
http.Response _snapshot(http.Request request, [List<Map<String, Object?>> tree = const []]) {
  if (request.url.path == '/user') return _user();
  if (request.url.path.endsWith('/git/ref/heads/main')) return _ref();
  if (request.url.path.endsWith('/git/trees/$_headSha')) {
    return _json({'sha': _treeSha, 'truncated': false, 'tree': tree});
  }
  return _json({'error': 'unexpected request'}, status: 404);
}

TransferTree _tree({bool withImage = true}) => TransferTree(
  files: {
    'Folder/Map.canvas.json': Uint8List.fromList([1, 2, 3]),
    if (withImage) _imagePath: Uint8List.fromList([4, 5]),
  },
  directories: const {'Folder'},
);

void main() {
  group('GitHub repository source', () {
    test('captures one head and lazily reads supported content by captured SHA', () async {
      final requests = <String>[];
      final blobReads = <String>[];
      final rawRequests = <http.Request>[];
      var currentHead = _headSha;
      const document = [1, 2, 3];
      final api = _api((request) async {
        requests.add('${request.method} ${request.url.path}');
        if (request.url.path == '/user') return _user();
        if (request.url.path.endsWith('/git/ref/heads/main')) return _ref(currentHead);
        if (request.url.path.endsWith('/git/trees/$_headSha')) {
          return _json({
            'sha': _treeSha,
            'truncated': false,
            'tree': _entries([
              (path: 'Folder/Map.canvas.json', sha: _documentSha, type: 'blob', mode: '100644', size: 3),
              (path: _imagePath, sha: _imageSha, type: 'blob', mode: '100644', size: 2),
              (path: 'README.md', sha: _commitSha, type: 'blob', mode: '100644', size: 4),
              (path: 'Folder', sha: _treeSha, type: 'tree', mode: '040000', size: null),
              (path: 'Folder/attachments', sha: _nextTreeSha, type: 'tree', mode: '040000', size: null),
            ]),
          });
        }
        if (request.url.path.contains('/git/blobs/')) {
          final sha = request.url.path.split('/').last;
          blobReads.add(sha);
          rawRequests.add(request);
          return http.Response.bytes(document, 200, headers: const {'content-type': 'application/octet-stream'});
        }
        return _json({'error': 'unexpected request'}, status: 404);
      });

      await api.account();
      requests.clear();
      final source = await api.readRepository(_destination());
      currentHead = _secondCommitSha;
      final entries = await source.entries();
      expect(entries.map((entry) => (entry.path, entry.kind, entry.size)), [
        ('Folder/Map.canvas.json', TransferEntryKind.regularFile, 3),
        (_imagePath, TransferEntryKind.regularFile, 2),
        ('README.md', TransferEntryKind.regularFile, 4),
        ('Folder', TransferEntryKind.directory, null),
        ('Folder/attachments', TransferEntryKind.directory, null),
      ]);
      expect(
        () => entries.add(TransferEntry(path: 'other', kind: TransferEntryKind.regularFile)),
        throwsUnsupportedError,
      );
      final documentBytes = await source.read('Folder/Map.canvas.json');
      expect(documentBytes, document);
      expect(() => documentBytes[0] = 9, throwsUnsupportedError);
      await expectLater(source.read('README.md'), _invalidData);
      expect(blobReads, [_documentSha]);
      expect(rawRequests.single.headers['Accept'], 'application/vnd.github.raw+json');
      expect(rawRequests.single.headers['Authorization'], 'Bearer secret-token');
      expect(rawRequests.single.headers['X-GitHub-Api-Version'], '2022-11-28');
      expect(rawRequests.single.followRedirects, isFalse);
      expect(requests, [
        'GET /repos/owner/repo/git/ref/heads/main',
        'GET /repos/owner/repo/git/trees/$_headSha',
        'GET /repos/owner/repo/git/blobs/$_documentSha',
      ]);
    });

    test('rejects invalid destinations and a different account before branch access', () async {
      final requests = <String>[];
      final api = _api((request) async {
        requests.add(request.url.path);
        return _user();
      });
      for (final destination in [_destination(branch: '..'), _destination(accountId: 9)]) {
        final kind = destination.accountId == 9 ? GitHubErrorKind.reconnect : GitHubErrorKind.invalidData;
        final failure = throwsA(isA<GitHubApiException>().having((error) => error.kind, 'kind', kind));
        await expectLater(api.readRepository(destination), failure);
        await expectLater(api.commitTransfer(destination, _tree(), message: 'save'), failure);
      }
      expect(requests, ['/user']);
    });

    test('selection rejects missing membership, renamed repositories and changed branches', () async {
      for (final (response, explanation) in [
        (_membership(id: 9), 'no longer available'),
        (_membership(name: 'renamed'), 'Repository identity changed'),
        (_membership(branch: 'next'), 'default branch changed'),
        (_membership(canPull: false), 'do not have permission to read'),
      ]) {
        final requests = <String>[];
        final api = _api((request) async {
          requests.add(request.url.path);
          return request.url.path == '/user' ? _user() : response;
        });
        await expectLater(
          api.resolveRepository(_selectedRepository()),
          throwsA(isA<GitHubApiException>().having((error) => error.message, 'message', contains(explanation))),
        );
        expect(requests, ['/user', '/user/installations/10/repositories']);
      }
    });

    test('confirms empty repositories through an empty bounded branches response only', () async {
      for (final action in ['resolve', 'read', 'commit']) {
        var writes = 0;
        final api = _api((request) async {
          if (request.url.path == '/user') return _user();
          if (request.url.path == '/user/installations/10/repositories') return _membership();
          if (request.url.path.endsWith('/git/ref/heads/main')) return _json({'message': 'not found'}, status: 404);
          if (request.url.path == '/repos/owner/repo/branches') {
            expect(request.url.queryParameters, {'per_page': '1'});
            return _json(<Object?>[]);
          }
          if (request.method == 'POST' || request.method == 'PATCH') writes++;
          return _json({'message': 'unexpected request'}, status: 404);
        });
        final operation = switch (action) {
          'resolve' => api.resolveRepository(_selectedRepository()),
          'read' => api.readRepository(_destination()),
          _ => api.commitTransfer(_destination(), _tree(), message: 'docs: save transfer'),
        };
        await expectLater(
          operation,
          throwsA(
            isA<GitHubApiException>()
                .having((error) => error.kind, 'kind', GitHubErrorKind.emptyRepository)
                .having(
                  (error) => error.message,
                  'message',
                  'This repository is empty. Add a README on GitHub, then refresh.',
                ),
          ),
        );
        expect(writes, 0);
      }
    });

    test('does not infer emptiness from generic branch failures or a populated branches response', () async {
      for (final branchStatus in [403, 404]) {
        final api = _api((request) async {
          if (request.url.path == '/user') return _user();
          if (request.url.path.endsWith('/git/ref/heads/main')) return _json({'message': 'not found'}, status: 404);
          if (request.url.path == '/repos/owner/repo/branches') {
            return _json({'message': 'failure'}, status: branchStatus);
          }
          return _json({'error': 'unexpected request'}, status: 404);
        });
        await expectLater(
          api.readRepository(_destination()),
          throwsA(
            isA<GitHubApiException>().having(
              (error) => error.kind,
              'kind',
              branchStatus == 403 ? GitHubErrorKind.permissionDenied : GitHubErrorKind.missingResource,
            ),
          ),
        );
      }

      final populated = _api((request) async {
        if (request.url.path == '/user') return _user();
        if (request.url.path.endsWith('/git/ref/heads/main')) return _json({'message': 'not found'}, status: 409);
        if (request.url.path == '/repos/owner/repo/branches') {
          return _json([
            {'name': 'other'},
          ]);
        }
        return _json({'error': 'unexpected request'}, status: 404);
      });
      await expectLater(
        populated.readRepository(_destination()),
        throwsA(isA<GitHubApiException>().having((error) => error.kind, 'kind', GitHubErrorKind.conflict)),
      );
    });

    test('shares one raw immutable read for normalized blob aliases', () async {
      const bytes = [4, 5];
      final blobReads = <String>[];
      final api = _api((request) async {
        if (request.url.path.contains('/git/blobs/')) {
          blobReads.add(request.url.path.split('/').last);
          return http.Response.bytes(bytes, 200);
        }
        return _snapshot(
          request,
          _entries([
            (path: _imagePath, sha: _imageSha.toUpperCase(), type: 'blob', mode: '100644', size: 2),
            (path: _secondImagePath, sha: _imageSha, type: 'blob', mode: '100644', size: 2),
            (path: '.git/config', sha: _imageSha, type: 'blob', mode: '100644', size: null),
          ]),
        );
      });
      final source = await api.readRepository(_destination());
      final results = await Future.wait([source.read(_imagePath), source.read(_secondImagePath)]);

      expect(results, [bytes, bytes]);
      expect(identical(results[0], results[1]), isTrue);
      expect(() => results.first[0] = 9, throwsUnsupportedError);
      expect(blobReads, [_imageSha.toUpperCase()]);
    });

    test('rejects inconsistent known sizes for a blob before any blob GET', () async {
      var blobReads = 0;
      final api = _api((request) async {
        if (request.url.path.contains('/git/blobs/')) blobReads++;
        return _snapshot(request, [
          _blobEntry('Map.canvas.json', _documentSha, 3),
          _blobEntry('Copy.canvas.json', _documentSha.toUpperCase(), 4),
        ]);
      });

      await expectLater(
        api.readRepository(_destination()),
        _invalidData,
      );
      expect(blobReads, 0);
    });

    test('rejects oversized, short, and wrong-content raw blob responses', () async {
      for (final failure in [
        (name: 'oversized', bytes: <int>[1, 2, 3, 4]),
        (name: 'short', bytes: <int>[1, 2]),
        (name: 'wrong-content', bytes: <int>[3, 2, 1]),
      ]) {
        final api = _api((request) async {
          if (request.url.path.endsWith('/git/blobs/$_documentSha')) {
            return http.Response.bytes(failure.bytes, 200);
          }
          return _snapshot(request, [_blobEntry('Map.canvas.json', _documentSha, 3)]);
        });
        final source = await api.readRepository(_destination());

        await expectLater(
          source.read('Map.canvas.json'),
          _invalidData,
          reason: failure.name,
        );
      }
    });

    test('classifies a nonempty zero-byte 429 without waiting for body cleanup', () async {
      var cleanupCalled = false;
      final normalClient = MockClient(
        (request) async => _snapshot(request, [_blobEntry('Map.canvas.json', _documentSha, 0)]),
      );
      final client = _StreamingClient((request) async {
        if (request.url.path.endsWith('/git/blobs/$_documentSha')) {
          late final StreamController<List<int>> body;
          body = StreamController<List<int>>(
            onListen: () => body.add([1]),
            onCancel: () {
              cleanupCalled = true;
              return Future<void>.error(StateError('cleanup failed'));
            },
          );
          return http.StreamedResponse(
            body.stream,
            429,
            request: request,
            headers: const {'retry-after': '9'},
          );
        }
        return await normalClient.send(request);
      });
      final api = GitHubApi(
        mediatorUrl: Uri.parse(_mediatorUrl),
        mediatorClient: MockClient((request) async {
          if (request.url.path == '/oauth/github/token') return _token(request);
          return _json({'error': 'not found'}, status: 404);
        }),
        githubClient: client,
      );
      final source = await api.readRepository(_destination());

      await expectLater(
        source.read('Map.canvas.json'),
        throwsA(
          isA<GitHubApiException>()
              .having((error) => error.kind, 'kind', GitHubErrorKind.rateLimited)
              .having((error) => error.retryAfter, 'retryAfter', const Duration(seconds: 9)),
        ),
      );
      expect(cleanupCalled, isTrue);
    });

    test('rejects unsafe tree paths and oversized declared images before blob reads', () async {
      for (final entry in [
        for (final path in [
          '/Map.canvas.json',
          'Folder//Map.canvas.json',
          '../Map.canvas.json',
          r'Folder\Map.canvas.json',
        ])
          _blobEntry(path, _documentSha, 1),
        _blobEntry(_imagePath, _imageSha, attachmentMaximumBytes + 1),
      ]) {
        var blobReads = 0;
        final api = _api((request) async {
          if (request.url.path.contains('/git/blobs/')) blobReads++;
          return _snapshot(request, [entry]);
        });

        await expectLater(api.readRepository(_destination()), _invalidData, reason: '${entry['path']}');
        expect(blobReads, 0, reason: '${entry['path']}');
      }
    });

    test('rejects truncated and unsupported tree metadata before blob reads', () async {
      for (final body in [
        {'truncated': false, 'tree': <Object?>[]},
        {'sha': _treeSha, 'truncated': true, 'tree': <Map<String, Object?>>[]},
        {
          'sha': _treeSha,
          'truncated': false,
          'tree': _entries([
            (path: 'link.canvas.json', sha: _documentSha, type: 'blob', mode: '120000', size: 1),
          ]),
        },
      ]) {
        var blobReads = 0;
        final api = _api((request) async {
          if (request.url.path.endsWith('/git/trees/$_headSha')) return _json(body);
          if (request.url.path.contains('/git/blobs/')) blobReads++;
          return _snapshot(request);
        });
        await expectLater(api.readRepository(_destination()), _invalidData);
        expect(blobReads, 0);
      }
    });

    test('accepts a repository far larger than any single file', () async {
      final api = _api(
        (request) async => _snapshot(request, [
          for (var index = 0; index < 20; index++)
            _blobEntry('archive-$index.bin', index.toRadixString(16).padLeft(40, '0'), 90 * 1000 * 1000),
        ]),
      );
      final source = await api.readRepository(_destination());
      expect(await source.entries(), hasLength(20));
    });
  });

  group('GitHub download timeouts', () {
    for (final (label, path) in [('tree listing', '/git/trees/$_headSha'), ('file', '/git/blobs/$_imageSha')]) {
      testWidgets('a slow $label may take longer than 15 seconds until it stalls', (tester) async {
        final (:api, :body, :aborted) = _streamingApi(path, [_blobEntry(_imagePath, _imageSha, 1000)]);
        Object? failure;
        unawaited(
          api
              .readRepository(_destination())
              .then((source) => source.read(_imagePath))
              .then<void>((_) {}, onError: (Object error) => failure = error),
        );
        for (var index = 0; index < 4; index++) {
          await tester.pump();
          body.add([32]);
          await tester.pump();
          await tester.pump(const Duration(seconds: 14));
          expect(failure, isNull);
          expect(aborted(), isFalse);
        }
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(failure, isA<GitHubApiException>().having((error) => error.kind, 'kind', GitHubErrorKind.network));
        expect(aborted(), isTrue);
        unawaited(body.close());
      });
    }
  });

  group('GitHub transfer commit', () {
    testWidgets('gives a large upload longer than a stalled small request', (tester) async {
      Future<GitHubCommitResult?> commit(int imageBytes) => _api((request) async {
        if (request.method == 'GET') return _snapshot(request);
        if (request.url.path.endsWith('/git/blobs')) await Future<void>.delayed(const Duration(seconds: 30));
        return _json({'sha': _commitSha});
      }).commitTransfer(_destination(), TransferTree(files: {_imagePath: Uint8List(imageBytes)}), message: 'save');

      GitHubCommitResult? result;
      unawaited(commit(3 * 1000 * 1000).then((value) => result = value));
      Object? failure;
      unawaited(commit(10).then<void>((_) {}, onError: (Object error) => failure = error));
      await tester.pump();
      await tester.pump(const Duration(seconds: 16));
      expect(failure, isA<GitHubApiException>().having((error) => error.kind, 'kind', GitHubErrorKind.network));
      expect(result, isNull);
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(result, isNotNull);
    });

    const documentBlobId = 'aed2973e4b8a7ff1b30ff5c4751e5a2b38989e74';
    const imageBlobId = '1ccd5817b2e1e7c3adefd77769a761a207e1bc91';

    for (final (label, mode, unchanged) in [
      ('nothing when the branch already has every file', '100644', true),
      ('when only a file mode differs', '100755', false),
    ]) {
      test('writes $label', () async {
        final writes = <String>[];
        final api = _api((request) async {
          if (request.method == 'GET') {
            return _snapshot(
              request,
              _entries([
                (path: 'Folder', sha: _treeSha, type: 'tree', mode: '040000', size: null),
                (path: 'Folder/attachments', sha: _nextTreeSha, type: 'tree', mode: '040000', size: null),
                (path: 'Folder/Map.canvas.json', sha: documentBlobId, type: 'blob', mode: mode, size: 3),
                (path: _imagePath, sha: imageBlobId.toUpperCase(), type: 'blob', mode: '100644', size: 2),
              ]),
            );
          }
          writes.add(request.method);
          return _json({'sha': _commitSha});
        });
        final result = await api.commitTransfer(_destination(), _tree(), message: 'save');
        expect(result, unchanged ? isNull : isNotNull);
        expect(writes, unchanged ? isEmpty : ['POST', 'POST', 'PATCH']);
      });
    }

    for (final exactCopy in [false, true]) {
      test('publishes ${exactCopy ? 'an exact copy without uploads' : 'a text edit without blob uploads'}', () async {
        final requestOrder = <String>[];
        final blobBodies = <Map<String, dynamic>>[];
        final message = '  Release: Save MixedCase Canvas\n${List.filled(80, 'x').join()}  ';
        late Map<String, dynamic> treeBody;
        late Map<String, dynamic> commitBody;
        late Map<String, dynamic> refBody;
        final api = _api((request) async {
          requestOrder.add('${request.method} ${request.url.path}');
          if (request.url.path.endsWith('/git/trees/$_headSha')) expect(request.url.query, 'recursive=1');
          if (request.url.path.contains('/git/blobs/')) {
            fail('Commit must not read existing blob content');
          }
          if (request.method == 'GET') {
            return _snapshot(
              request,
              _entries([
                (path: 'README.md', sha: _commitSha, type: 'blob', mode: '100644', size: 12),
                (path: 'Folder', sha: _treeSha, type: 'tree', mode: '040000', size: null),
                (path: 'Folder/attachments', sha: _nextTreeSha, type: 'tree', mode: '040000', size: null),
                (
                  path: exactCopy ? 'Original.canvas.json' : 'Folder/Map.canvas.json',
                  sha: exactCopy ? documentBlobId : '7b54d3b14da13cb4f132fe0ce5063b4ba72df77e',
                  type: 'blob',
                  mode: '100644',
                  size: 3,
                ),
                (path: _imagePath, sha: imageBlobId.toUpperCase(), type: 'blob', mode: '100644', size: 2),
              ]),
            );
          }
          if (request.method == 'POST' && request.url.path.endsWith('/git/blobs')) {
            blobBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
            return _json({'sha': documentBlobId});
          }
          if (request.method == 'POST' && request.url.path.endsWith('/git/trees')) {
            treeBody = jsonDecode(request.body) as Map<String, dynamic>;
            return _json({'sha': _nextTreeSha});
          }
          if (request.method == 'POST' && request.url.path.endsWith('/git/commits')) {
            commitBody = jsonDecode(request.body) as Map<String, dynamic>;
            return _json({'sha': _commitSha, 'html_url': 'https://github.com/owner/repo/commit/$_commitSha'});
          }
          if (request.method == 'PATCH') {
            refBody = jsonDecode(request.body) as Map<String, dynamic>;
            return _json({'ref': 'refs/heads/main'});
          }
          return _json({'error': 'unexpected request'}, status: 404);
        });

        await api.account();
        requestOrder.clear();
        final result = await api.commitTransfer(
          _destination(),
          _tree(),
          message: message,
        );

        expect(result!.commitSha, _commitSha);
        expect(result.url, 'https://github.com/owner/repo/commit/$_commitSha');
        expect(blobBodies, isEmpty);
        expect(treeBody['base_tree'], _treeSha);
        expect(treeBody['tree'], [
          {
            'path': 'Folder/Map.canvas.json',
            'mode': '100644',
            'type': 'blob',
            if (exactCopy) 'sha': documentBlobId else 'content': String.fromCharCodes([1, 2, 3]),
          },
          {'path': _imagePath, 'mode': '100644', 'type': 'blob', 'sha': imageBlobId},
        ]);
        expect(commitBody['message'], message);
        expect(commitBody['parents'], [_headSha]);
        expect(refBody, {'sha': _commitSha, 'force': false});
        expect(requestOrder, [
          'GET /repos/owner/repo/git/ref/heads/main',
          'GET /repos/owner/repo/git/trees/$_headSha',
          'POST /repos/owner/repo/git/trees',
          'POST /repos/owner/repo/git/commits',
          'PATCH /repos/owner/repo/git/refs/heads/main',
        ]);
      });
    }

    test('inlines text and uploads identical new images once, preserving invalid UTF-8 as bytes', () async {
      final uploads = <Object?>[];
      final document = jsonEncode(framedDocument.toJson());
      late Map<String, dynamic> tree;
      final api = _api((request) async {
        if (request.method == 'GET') return _snapshot(request);
        if (request.url.path.endsWith('/git/blobs')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          uploads.add(base64Decode(body['content'] as String));
          return _json({'sha': uploads.length == 1 ? _imageSha : _documentSha});
        }
        if (request.url.path.endsWith('/git/trees')) tree = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({'sha': _commitSha});
      });
      await api.commitTransfer(
        _destination(),
        TransferTree(
          files: {
            'Folder/Map.canvas.json': utf8.encode(document),
            _imagePath: Uint8List.fromList([4, 5]),
            _secondImagePath: Uint8List.fromList([4, 5]),
            'Z.canvas.json': Uint8List.fromList([255]),
          },
        ),
        message: 'save',
      );
      expect(uploads, [
        [4, 5],
        [255],
      ]);
      expect(tree['tree'], [
        {'path': 'Folder/Map.canvas.json', 'mode': '100644', 'type': 'blob', 'content': document},
        for (final path in [_imagePath, _secondImagePath])
          {'path': path, 'mode': '100644', 'type': 'blob', 'sha': _imageSha},
        {'path': 'Z.canvas.json', 'mode': '100644', 'type': 'blob', 'sha': _documentSha},
      ]);
    });

    test('rejects blank messages before making network requests', () async {
      var mediatorRequests = 0;
      var githubRequests = 0;
      final api = GitHubApi(
        mediatorUrl: Uri.parse(_mediatorUrl),
        mediatorClient: MockClient((request) async {
          mediatorRequests++;
          return _token(request);
        }),
        githubClient: MockClient((request) async {
          githubRequests++;
          return _snapshot(request);
        }),
      );

      for (final message in ['', ' \n\t ']) {
        await expectLater(
          api.commitTransfer(_destination(), _tree(), message: message),
          throwsA(
            isA<GitHubApiException>().having(
              (error) => error.message,
              'message',
              'A commit message is required.',
            ),
          ),
        );
      }
      expect(mediatorRequests, 0);
      expect(githubRequests, 0);
    });

    test('rejects conflicting output and reserved attachments paths before upload', () async {
      for (final entry in [
        _blobEntry('Folder', _documentSha, 4),
        {
          'path': 'Folder/Map.canvas.json',
          'sha': _treeSha,
          'type': 'tree',
          'mode': '040000',
        },
        _blobEntry('Folder/attachments', _documentSha, 4),
      ]) {
        var blobPosts = 0;
        final conflictPath = entry['path']! as String;
        final api = _api((request) async {
          if (request.method == 'GET') return _snapshot(request, [entry]);
          if (request.url.path.endsWith('/git/blobs')) blobPosts++;
          return _json({'sha': _commitSha});
        });

        await expectLater(
          api.commitTransfer(_destination(), _tree(), message: 'docs: save transfer'),
          throwsA(isA<GitHubConflict>().having((error) => error.path, 'path', conflictPath)),
        );
        expect(blobPosts, 0);
      }
    });

    test('reports uncertain branch updates with the commit link', () async {
      var blobPosts = 0;
      final api = _api((request) async {
        if (request.method == 'GET') return _snapshot(request);
        if (request.method == 'PATCH') return _json({'error': 'temporary'}, status: 500);
        if (request.url.path.endsWith('/git/blobs')) {
          blobPosts++;
          return _json({'sha': _imageSha});
        }
        return _json({'sha': request.url.path.endsWith('/git/trees') ? _nextTreeSha : _secondCommitSha});
      });

      await expectLater(
        api.commitTransfer(_destination(), _tree(), message: 'docs: save transfer'),
        throwsA(
          isA<GitHubUnconfirmedCommit>()
              .having((error) => error.sha, 'sha', _secondCommitSha)
              .having((error) => error.url, 'url', contains('/commit/$_secondCommitSha')),
        ),
      );
      expect(blobPosts, 1);
    });

    test('rejects non-transfer output before session or repository requests', () async {
      var requests = 0;
      final api = _api((request) async {
        requests++;
        return _snapshot(request);
      });
      await expectLater(
        api.commitTransfer(
          _destination(),
          TransferTree(
            files: {
              'README.md': Uint8List.fromList([1]),
            },
          ),
          message: 'docs: save transfer',
        ),
        _invalidData,
      );
      expect(requests, 0);
    });
  });
}
