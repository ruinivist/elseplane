import 'dart:async';
import 'dart:convert';

import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/github/github_installation.dart';
import 'package:elseplane/sync/github/github_repositories.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _mediator = 'https://mediator.example';
final _start = DateTime.utc(2026);

String _resetAfter(Duration delay) => '${_start.add(delay).millisecondsSinceEpoch ~/ 1000}';

/// Each attempt asks the session service for a token before it calls GitHub.
const _twoAttempts = ['mediator.example', 'api.github.com', 'mediator.example', 'api.github.com'];

Matcher _fails(GitHubErrorKind kind) => throwsA(isA<GitHubApiException>().having((error) => error.kind, 'kind', kind));

http.Response _json(Object? value, {int status = 200, Map<String, String> headers = const {}}) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json', ...headers},
);

http.Response _user({Map<String, String> headers = const {}}) => _json({'id': 1, 'login': 'owner'}, headers: headers);

Map<String, Object?> _installation({int id = 10, String login = 'owner', String? url}) => {
  'id': id,
  'account': {'id': id + 100, 'login': login},
  'html_url': url ?? 'https://github.com/settings/installations/$id',
  'permissions': {'contents': 'write'},
};

Map<String, Object?> _repository({
  required int id,
  required String owner,
  required String name,
  String branch = 'main',
  bool canPull = true,
  bool canPush = true,
}) => {
  'id': id,
  'owner': {'login': owner},
  'name': name,
  'full_name': '$owner/$name',
  'private': true,
  'default_branch': branch,
  'permissions': {'pull': canPull, 'push': canPush},
  'archived': false,
  'disabled': false,
};

Future<http.Response> _defaultMediator(http.Request request) async {
  if (request.method != 'POST' || request.body != '{}') return _json({'error': 'not found'}, status: 404);
  if (request.url.path == '/oauth/github/start') {
    return _json({'authorization_url': 'https://github.com/login/oauth/authorize?client_id=app'});
  }
  if (request.url.path == '/session/logout') return http.Response('', 204);
  if (request.url.path == '/oauth/github/token') {
    return _json({'access_token': 'secret-token', 'token_type': 'Bearer', 'scope': ''});
  }
  return _json({'error': 'not found'}, status: 404);
}

GitHubApi _api({
  required Future<http.Response> Function(http.Request request) github,
  Future<http.Response> Function(http.Request request)? mediator,
  List<String>? hosts,
  DateTime Function() now = DateTime.now,
}) {
  http.Client recording(Future<http.Response> Function(http.Request request) respond) => MockClient((request) {
    hosts?.add(request.url.host);
    return respond(request);
  });
  return GitHubApi(
    mediatorUrl: Uri.parse(_mediator),
    mediatorClient: recording(mediator ?? _defaultMediator),
    githubClient: recording(github),
    now: now,
  );
}

void main() {
  test('GitHub App installation URL validates the configured slug', () {
    expect(
      gitHubAppInstallationUri('elseplane-app'),
      Uri.parse('https://github.com/apps/elseplane-app/installations/new'),
    );
    for (final slug in ['', 'Elseplane', '../elseplane', 'app/name', 'app?x=1', '-app', 'app-']) {
      expect(() => gitHubAppInstallationUri(slug), throwsArgumentError, reason: slug);
    }
  });

  group('OAuth and account', () {
    test('shares concurrent verification and only reuses tokens outside the 60 second buffer', () async {
      for (final expiry in [null, 1, 60, 3600]) {
        var tokens = 0;
        final authorizations = <String?>[];
        final api = _api(
          mediator: (_) async => _json({'access_token': 'token-${++tokens}', 'expires_in': ?expiry}),
          github: (request) async {
            authorizations.add(request.headers['Authorization']);
            return _user();
          },
        );
        await Future.wait([api.session(), api.session()]);
        expect(tokens, 1);
        await api.session();
        expect(tokens, expiry == 3600 ? 1 : 2);
        expect(authorizations, ['Bearer token-1', if (expiry != 3600) 'Bearer token-2']);
      }
    });

    test('renews when the remaining lifetime reaches the safety margin', () async {
      var tokens = 0;
      var now = _start;
      final api = _api(
        mediator: (_) async => _json({'access_token': 'token-${++tokens}', 'expires_in': 61}),
        github: (_) async => _user(),
        now: () => now,
      );
      await api.session();
      now = _start.add(const Duration(milliseconds: 999));
      await api.session();
      expect(tokens, 1);
      now = _start.add(const Duration(seconds: 1));
      await api.session();
      expect(tokens, 2);
    });

    test('logout and GitHub or mediator 401 discard a reusable token', () async {
      var tokens = 0;
      final api = _api(
        mediator: (request) async => switch (request.url.path) {
          '/session/logout' => http.Response('', 204),
          '/oauth/github/start' => http.Response('', 401),
          _ => _json({'access_token': 'token-${++tokens}', 'expires_in': 3600}),
        },
        github: (request) async => request.url.path == '/user' ? _user() : http.Response('', 401),
      );
      final reconnect = _fails(GitHubErrorKind.reconnect);
      await api.session();
      await api.logout();
      await api.session();
      expect(tokens, 2);
      await expectLater(api.discoverRepositories(), reconnect);
      expect(tokens, 2);
      await api.session();
      expect(tokens, 3);
      await expectLater(api.startAuthorization(), reconnect);
      await api.session();
      expect(tokens, 4);
    });

    test('stale GitHub 401 does not clear a newer cached session', () async {
      var tokens = 0;
      final started = Completer<void>();
      final staleInstallations = Completer<http.Response>();
      final api = _api(
        mediator: (request) async => switch (request.url.path) {
          '/session/logout' => http.Response('', 204),
          _ => _json({'access_token': 'token-${++tokens}', 'expires_in': 3600}),
        },
        github: (request) async {
          if (request.url.path == '/user') return _user();
          if (request.url.path == '/user/installations' && request.headers['Authorization'] == 'Bearer token-1') {
            if (!started.isCompleted) started.complete();
            return await staleInstallations.future;
          }
          return _json({'total_count': 0, 'installations': <Object?>[]});
        },
      );
      final staleDiscovery = api.discoverRepositories();
      await started.future;
      await api.logout();
      await api.session();
      expect(tokens, 2);

      staleInstallations.complete(http.Response('', 401));
      await expectLater(
        staleDiscovery,
        _fails(GitHubErrorKind.reconnect),
      );
      await api.session();
      expect(tokens, 2);
    });

    test('uses mediator POST contract, validates GitHub user and accepts optional expiry', () async {
      final mediatorRequests = <http.Request>[];
      final githubRequests = <http.Request>[];
      final api = _api(
        mediator: (request) async {
          mediatorRequests.add(request);
          return await _defaultMediator(request);
        },
        github: (request) async {
          githubRequests.add(request);
          return _user();
        },
      );

      final authorization = await api.startAuthorization();
      final account = (await api.session()).account;

      expect(authorization.host, 'github.com');
      expect(account.id, 1);
      expect(account.login, 'owner');
      expect(mediatorRequests, hasLength(2));
      for (final request in mediatorRequests) {
        expect(request.method, 'POST');
        expect(request.body, '{}');
        expect(request.headers['Content-Type'], 'application/json');
        expect(request.headers['X-OAuth-Bridge'], '1');
        expect(request.url.host, 'mediator.example');
      }
      expect(githubRequests.single.headers['Authorization'], 'Bearer secret-token');
      expect(githubRequests.single.headers.containsKey('Cookie'), isFalse);
    });

    test('rejects unsafe authorization urls and accepts empty or omitted scopes', () async {
      final unsafe = _api(
        mediator: (request) async => _json({'authorization_url': 'https://github.com.evil.test/login/oauth/authorize'}),
        github: (_) async => _user(),
      );
      await expectLater(unsafe.startAuthorization(), _fails(GitHubErrorKind.invalidData));

      for (final response in [
        _api(
          mediator: (_) async => _json({'access_token': 'secret-token', 'scope': ''}),
          github: (_) async => _user(),
        ),
        _api(
          mediator: (_) async => _json({'access_token': 'secret-token'}),
          github: (_) async => _user(headers: const {'x-oauth-scopes': ''}),
        ),
      ]) {
        expect((await response.session()).account.id, 1);
      }

      final malformed = _api(
        mediator: (_) async => _json({'access_token': 'secret-token', 'scope': 1}),
        github: (_) async => _user(),
      );
      await expectLater(
        malformed.session(),
        _fails(GitHubErrorKind.invalidData),
      );
    });

    test('repository resolution verifies selected installation membership and default branch', () async {
      const selected = GitHubRepository(
        installationId: 10,
        id: 2,
        owner: 'owner',
        name: 'repo',
        isPrivate: true,
        defaultBranch: 'main',
        canPull: true,
        canPush: true,
        archived: false,
        disabled: false,
      );
      final api = _api(
        github: (request) async {
          if (request.url.path == '/user') return _user();
          if (request.url.path == '/user/installations/10/repositories') {
            expect(request.url.queryParameters, {'per_page': '100', 'page': '1'});
            return _json({
              'total_count': 1,
              'repositories': [_repository(id: 2, owner: 'owner', name: 'repo')],
            });
          }
          if (request.url.path == '/repos/owner/repo/git/ref/heads/main') {
            return _json({
              'object': {'type': 'commit', 'sha': 'a' * 40},
            });
          }
          return _json({'message': 'not found'}, status: 404);
        },
      );
      final destination = await api.resolveRepository(selected);
      expect(destination.branch, 'main');
      expect(destination.repositoryId, 2);
    });

    test('logout accepts empty 204 and non-JSON failures stay sanitized', () async {
      var logoutBody = '';
      final api = _api(
        mediator: (request) async {
          if (request.url.path == '/session/logout') {
            logoutBody = request.body;
            return http.Response('', 204);
          }
          return http.Response('<html>token=secret-token</html>', 502);
        },
        github: (_) async => _user(),
      );
      await api.logout();
      expect(logoutBody, '{}');
      await expectLater(
        api.session(),
        throwsA(isA<GitHubApiException>().having((e) => e.toString(), 'message', isNot(contains('secret-token')))),
      );
    });
  });

  group('repository discovery', () {
    test('loads every installation and repository page, deduplicates, and sorts results', () async {
      final requests = <http.Request>[];
      var tokenRequests = 0;
      final api = _api(
        mediator: (request) async {
          if (request.url.path == '/oauth/github/token') tokenRequests++;
          return await _defaultMediator(request);
        },
        github: (request) async {
          requests.add(request);
          if (request.url.path == '/user') return _user();
          if (request.url.path == '/user/installations') {
            if (request.url.queryParameters['page'] == '1') {
              return _json(
                {
                  'total_count': 2,
                  'installations': [_installation()],
                },
                headers: {'link': '<https://api.github.com/user/installations?per_page=100&page=2>; rel="next"'},
              );
            }
            return _json({
              'total_count': 2,
              'installations': [
                _installation(
                  id: 20,
                  login: 'team',
                  url: 'https://github.com/organizations/team/settings/installations/20',
                ),
              ],
            });
          }
          if (request.url.path == '/user/installations/10/repositories') {
            if (request.url.queryParameters['page'] == '1') {
              return _json(
                {
                  'total_count': 3,
                  'repositories': [_repository(id: 2, owner: 'owner', name: 'zeta')],
                },
                headers: {
                  'link': '<https://api.github.com/user/installations/10/repositories?per_page=100&page=2>; rel="next"',
                },
              );
            }
            return _json({
              'total_count': 3,
              'repositories': [
                _repository(id: 2, owner: 'owner', name: 'zeta'),
                _repository(id: 3, owner: 'owner', name: 'alpha'),
              ],
            });
          }
          if (request.url.path == '/user/installations/20/repositories') {
            return _json({
              'total_count': 1,
              'repositories': [_repository(id: 4, owner: 'team', name: 'beta')],
            });
          }
          return _json({'error': 'unexpected request'}, status: 404);
        },
      );

      final result = await api.discoverRepositories();

      expect(tokenRequests, 1);
      expect(result.installations.map((item) => item.id), [10, 20]);
      expect(result.installations.last.managementUri.path, '/organizations/team/settings/installations/20');
      expect(result.installations.first.canWriteContents, isTrue);
      expect(result.repositories.map((item) => item.fullName), ['owner/alpha', 'owner/zeta', 'team/beta']);
      expect(result.repositories.map((item) => item.id), [3, 2, 4]);
      expect(() => result.repositories.add(result.repositories.first), throwsUnsupportedError);
      expect(requests, hasLength(6));
      for (final request in requests.where((request) => request.url.path != '/user')) {
        expect(request.url.host, 'api.github.com');
        expect(request.url.queryParameters['per_page'], '100');
        expect(request.headers['Authorization'], 'Bearer secret-token');
      }
    });

    test('never follows a pagination link from a response', () async {
      final requests = <Uri>[];
      final api = _api(
        github: (request) async {
          requests.add(request.url);
          if (request.url.path == '/user') return _user();
          if (request.url.path == '/user/installations') {
            return _json(
              {
                'total_count': 2,
                'installations': [_installation(id: request.url.queryParameters['page'] == '1' ? 10 : 20)],
              },
              headers: {'link': '<https://evil.example/user/installations?per_page=100&page=2>; rel="next"'},
            );
          }
          return _json({'total_count': 0, 'repositories': <Object?>[]});
        },
      );

      final result = await api.discoverRepositories();
      expect(result.installations.map((installation) => installation.id), [10, 20]);
      expect(requests.map((url) => url.host).toSet(), {'api.github.com'});
    });

    test('fails when a list ends early or changes between pages', () async {
      for (final secondPage in [
        {'total_count': 2, 'installations': <Object?>[]},
        {
          'total_count': 3,
          'installations': [_installation(id: 20)],
        },
      ]) {
        final api = _api(
          github: (request) async => switch (request.url.queryParameters['page']) {
            null => _user(),
            '1' => _json({
              'total_count': 2,
              'installations': [_installation()],
            }),
            _ => _json(secondPage),
          },
        );
        await expectLater(api.discoverRepositories(), _fails(GitHubErrorKind.invalidData));
      }
    });

    testWidgets('stops a discovery that takes longer than a minute', (tester) async {
      var page = 0;
      final api = _api(
        github: (request) async {
          if (request.url.path == '/user') return _user();
          await Future<void>.delayed(const Duration(seconds: 14));
          return _json({
            'total_count': 100,
            'installations': [_installation(id: ++page)],
          });
        },
      );
      Object? failure;
      unawaited(api.discoverRepositories().then<void>((_) {}, onError: (Object error) => failure = error));
      await tester.pump();
      for (var second = 0; second < 59; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(failure, isNull);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(failure, isA<GitHubApiException>().having((error) => error.message, 'message', contains('took too long')));
      await tester.pump(const Duration(minutes: 1));
      expect(page, 5);
    });

    test('fails closed on malformed pages and later-page errors', () async {
      for (final failSecondPage in [false, true]) {
        final api = _api(
          github: (request) async {
            if (request.url.path == '/user') return _user();
            if (request.url.path == '/user/installations') {
              return _json({
                'total_count': 1,
                'installations': [_installation()],
              });
            }
            if (request.url.path == '/user/installations/10/repositories') {
              if (failSecondPage && request.url.queryParameters['page'] == '2') {
                return _json({'error': 'temporary'}, status: 500);
              }
              if (request.url.queryParameters['page'] == '1') {
                return _json(
                  {
                    'total_count': failSecondPage ? 2 : 1,
                    'repositories': [
                      if (failSecondPage)
                        _repository(id: 2, owner: 'owner', name: 'repo')
                      else
                        {..._repository(id: 2, owner: 'owner', name: 'repo'), 'permissions': 'bad'},
                    ],
                  },
                  headers: failSecondPage
                      ? {
                          'link': '<https://api.github.com/user/installations/10/repositories?per_page=100&page=2>; rel="next"',
                        }
                      : const {},
                );
              }
            }
            return _json({'error': 'unexpected request'}, status: 404);
          },
        );
        await expectLater(
          api.discoverRepositories(),
          _fails(failSecondPage ? GitHubErrorKind.server : GitHubErrorKind.invalidData),
        );
      }
    });
  });

  group('GitHub failures', () {
    test('403 scope and reset headers do not override permission denial', () async {
      final hosts = <String>[];
      final api = _api(
        hosts: hosts,
        github: (_) async => _json(
          {'message': 'forbidden'},
          status: 403,
          headers: {
            'x-ratelimit-remaining': '10',
            'x-ratelimit-reset': _resetAfter(const Duration(minutes: 1)),
            'x-accepted-oauth-scopes': 'repo',
            'x-oauth-scopes': '',
          },
        ),
        now: () => _start,
      );

      for (var attempt = 0; attempt < 2; attempt++) {
        await expectLater(
          api.session(),
          throwsA(
            isA<GitHubApiException>()
                .having((error) => error.kind, 'kind', GitHubErrorKind.permissionDenied)
                .having((error) => error.toString(), 'message', contains('permissions')),
          ),
        );
      }
      expect(hosts, _twoAttempts);
    });

    test('403 with exhausted rate limit uses reset timing', () async {
      final api = _api(
        github: (_) async => _json(
          {'message': 'rate limited'},
          status: 403,
          headers: {'x-ratelimit-remaining': '0', 'x-ratelimit-reset': _resetAfter(const Duration(seconds: 30))},
        ),
        now: () => _start,
      );

      await expectLater(
        api.session(),
        throwsA(
          isA<GitHubApiException>()
              .having((error) => error.kind, 'kind', GitHubErrorKind.rateLimited)
              .having((error) => error.toString(), 'message', contains('Try again in 30 seconds')),
        ),
      );
    });

    test('a later explicit request reaches GitHub after a rate limit', () async {
      final hosts = <String>[];
      final api = _api(
        hosts: hosts,
        github: (_) async => hosts.length > 2
            ? _user()
            : _json({'message': 'rate limited'}, status: 429, headers: {'retry-after': '60'}),
      );

      await expectLater(
        api.session(),
        throwsA(
          isA<GitHubApiException>()
              .having((error) => error.kind, 'kind', GitHubErrorKind.rateLimited)
              .having((error) => error.message, 'message', contains('Try again in 60 seconds')),
        ),
      );
      expect((await api.session()).account.id, 1);
      expect(hosts, _twoAttempts);
    });

    test('uses a 60-second default when rate-limit timing is absent', () async {
      final api = _api(github: (_) async => _json({'message': 'rate limited'}, status: 429));

      await expectLater(
        api.session(),
        throwsA(
          isA<GitHubApiException>()
              .having((error) => error.kind, 'kind', GitHubErrorKind.rateLimited)
              .having((error) => error.message, 'message', contains('Try again in a minute')),
        ),
      );
    });

    test('allows a manual request after retry-after zero', () async {
      final hosts = <String>[];
      final api = _api(
        hosts: hosts,
        github: (_) async =>
            hosts.length > 2 ? _user() : _json({'message': 'rate limited'}, status: 429, headers: {'retry-after': '0'}),
      );

      await expectLater(
        api.session(),
        throwsA(
          isA<GitHubApiException>()
              .having((error) => error.kind, 'kind', GitHubErrorKind.rateLimited)
              .having((error) => error.message, 'message', 'GitHub rate limit reached. Try again.'),
        ),
      );
      expect((await api.session()).account.id, 1);
      expect(hosts, _twoAttempts);
    });
  });
}
