// Signs in to GitHub and sends its requests. The other GitHub files add their operations to GitHubApi.

import 'dart:async';
import 'dart:convert';

import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/sync/github/bounded_request.dart';
import 'package:http/http.dart' as http;

// ---------- Failures ----------

enum GitHubErrorKind {
  reconnect,
  rateLimited,
  permissionDenied,
  missingResource,
  emptyRepository,
  invalidData,
  conflict,
  network,
  server,
}

class GitHubApiException implements TransferException {
  const GitHubApiException(this.message, {required this.kind});

  @override
  final String message;
  final GitHubErrorKind kind;

  @override
  String toString() => message;
}

Never invalidGitHubData(String message) => throw GitHubApiException(message, kind: GitHubErrorKind.invalidData);

/// Reads the JSON body of [response], or fails with [error] if it holds anything but a [T].
T decodeGitHubJson<T>(http.Response response, String error) {
  try {
    if (jsonDecode(utf8.decode(response.bodyBytes)) case final T value) return value;
  } on FormatException {
    // Reported below.
  }
  invalidGitHubData(error);
}

// ---------- Requests and sign-in ----------

final class GitHubAccount {
  const GitHubAccount({required this.id, required this.login});

  final int id;
  final String login;
}

typedef GitHubSession = ({String token, GitHubAccount account, int reuseUntil});

/// Sends GitHub requests and keeps the session in memory only. Clients remain caller-owned.
final class GitHubApi {
  GitHubApi({
    required Uri mediatorUrl,
    required this._mediatorClient,
    required this._githubClient,
    this._now = DateTime.now,
  }) : _mediatorUrl = _validateMediatorUrl(mediatorUrl);

  final Uri _mediatorUrl;
  final http.Client _mediatorClient;
  final http.Client _githubClient;
  final DateTime Function() _now;
  Future<GitHubSession>? _pendingSession;
  GitHubSession? _cachedSession;

  Future<Uri> startAuthorization() async {
    const error = 'Invalid authorization response';
    final response = await _askMediator('/oauth/github/start');
    final rawUrl = decodeGitHubJson<Map<String, dynamic>>(response, error)['authorization_url'];
    if (rawUrl is! String) invalidGitHubData(error);
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != 'github.com' ||
        uri.path != '/login/oauth/authorize' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443) {
      invalidGitHubData('Mediator returned an unsafe GitHub authorization URL');
    }
    return uri;
  }

  Future<void> logout() async {
    _cachedSession = null;
    _pendingSession = null;
    await _askMediator('/session/logout');
  }

  /// The signed-in account and its token. Callers that ask at the same time share one sign-in.
  Future<GitHubSession> session({Future<void>? cancelled}) async {
    final cached = _cachedSession;
    if (cached != null && _now().millisecondsSinceEpoch < cached.reuseUntil) return cached;
    _cachedSession = null;
    final pending = _pendingSession;
    if (pending != null) return await pending;
    final fetch = _pendingSession = _fetchSession(cancelled);
    try {
      final session = await fetch;
      if (identical(_pendingSession, fetch) && session.reuseUntil > _now().millisecondsSinceEpoch) {
        _cachedSession = session;
      }
      return session;
    } finally {
      if (identical(_pendingSession, fetch)) _pendingSession = null;
    }
  }

  Future<GitHubSession> _fetchSession(Future<void>? cancelled) async {
    const error = 'Invalid session response';
    final started = _now().millisecondsSinceEpoch;
    final response = await _askMediator('/oauth/github/token', cancelled: cancelled);
    final body = decodeGitHubJson<Map<String, dynamic>>(response, error);
    final token = body['access_token'];
    final tokenType = body['token_type'];
    final scope = body['scope'];
    final expiresIn = body['expires_in'];
    if (token is! String ||
        token.isEmpty ||
        (tokenType != null && (tokenType is! String || tokenType.toLowerCase() != 'bearer')) ||
        (scope != null && scope is! String) ||
        (expiresIn != null && (expiresIn is! int || expiresIn <= 0))) {
      invalidGitHubData(error);
    }
    const accountError = 'Invalid GitHub account response';
    final user = await send('GET', const ['user'], token: token, cancelled: cancelled);
    final account = decodeGitHubJson<Map<String, dynamic>>(user, accountError);
    final id = account['id'];
    final login = account['login'];
    if (id is! int || id <= 0 || login is! String || login.isEmpty) invalidGitHubData(accountError);
    return (
      token: token,
      account: GitHubAccount(id: id, login: login),
      reuseUntil: expiresIn is int && expiresIn > 60 ? started + (expiresIn - 60) * 1000 : 0,
    );
  }

  /// Sends one request to GitHub's API and throws a [GitHubApiException] unless it succeeds.
  ///
  /// [raw] asks for a file's own bytes. Completing [cancelled] throws an [http.RequestAbortedException].
  Future<http.Response> send(
    String method,
    List<String> path, {
    required String token,
    Map<String, String>? query,
    Object? body,
    bool raw = false,
    int maximumBytes = 32 * 1024 * 1024,
    Future<void>? cancelled,
  }) => _send(
    _githubClient,
    method,
    Uri(scheme: 'https', host: 'api.github.com', pathSegments: path, queryParameters: query),
    token: token,
    headers: {
      'Accept': raw ? 'application/vnd.github.raw+json' : 'application/vnd.github+json',
      'Authorization': 'Bearer $token',
      'X-GitHub-Api-Version': '2022-11-28',
      if (body != null) 'Content-Type': 'application/json',
    },
    body: body == null ? null : jsonEncode(body),
    followRedirects: !raw,
    maximumBytes: maximumBytes,
    cancelled: cancelled,
  );

  Future<http.Response> _askMediator(String path, {Future<void>? cancelled}) => _send(
    _mediatorClient,
    'POST',
    _mediatorUrl.replace(path: path),
    headers: const {'Content-Type': 'application/json', 'X-OAuth-Bridge': '1', 'Accept': 'application/json'},
    body: '{}',
    maximumBytes: 64 * 1024,
    cancelled: cancelled,
  );

  /// Sends a request to GitHub with [token], or to the mediator without one.
  Future<http.Response> _send(
    http.Client client,
    String method,
    Uri uri, {
    required Map<String, String> headers,
    required String? body,
    required int maximumBytes,
    required Future<void>? cancelled,
    String? token,
    bool followRedirects = true,
  }) async {
    final toMediator = token == null;
    final http.Response response;
    try {
      response = await sendBounded(
        client,
        method,
        uri,
        headers: headers,
        body: body,
        followRedirects: followRedirects,
        maximumBytes: maximumBytes,
        cancelled: cancelled,
      );
    } on http.RequestAbortedException {
      rethrow;
    } on ResponseTooLarge {
      invalidGitHubData('GitHub ${toMediator ? 'session service ' : ''}response is too large');
    } on Object {
      throw GitHubApiException(
        toMediator
            ? 'The GitHub session service could not be reached.'
            : 'GitHub could not be reached. Check your connection and try again.',
        kind: GitHubErrorKind.network,
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return response;
    if (response.statusCode == 401 && (toMediator || _cachedSession?.token == token)) _cachedSession = null;
    throw _failure(response, toMediator: toMediator);
  }

  GitHubApiException _failure(http.Response response, {required bool toMediator}) {
    final headers = response.headers;
    final rateLimited = headers['x-ratelimit-remaining'] == '0' || headers.containsKey('retry-after');
    final (kind, message) = switch (response.statusCode) {
      401 => (GitHubErrorKind.reconnect, 'Reconnect GitHub to continue.'),
      429 => (GitHubErrorKind.rateLimited, _rateLimitMessage(headers)),
      403 when rateLimited => (GitHubErrorKind.rateLimited, _rateLimitMessage(headers)),
      403 => (
        GitHubErrorKind.permissionDenied,
        'GitHub denied access. Check write permissions, organization restrictions, or branch protection.',
      ),
      404 => (GitHubErrorKind.missingResource, 'The GitHub repository, branch, or file was not found.'),
      409 || 422 => (GitHubErrorKind.conflict, 'GitHub rejected the repository update.'),
      >= 500 => (
        GitHubErrorKind.server,
        '${toMediator ? 'The GitHub session service' : 'GitHub'} is temporarily unavailable.',
      ),
      _ => (
        GitHubErrorKind.invalidData,
        toMediator ? 'The GitHub session request failed.' : 'GitHub rejected the request.',
      ),
    };
    return GitHubApiException(message, kind: kind);
  }

  String _rateLimitMessage(Map<String, String> headers) {
    var wait = int.tryParse((headers['retry-after'] ?? '').trim());
    if (wait == null || wait < 0) {
      final reset = int.tryParse((headers['x-ratelimit-reset'] ?? '').trim());
      if (reset == null) return 'GitHub rate limit reached. Try again in a minute.';
      wait = ((reset * 1000 - _now().millisecondsSinceEpoch) / 1000).ceil();
    }
    return 'GitHub rate limit reached. Try again${wait > 0 ? ' in $wait seconds' : ''}.';
  }

  static Uri _validateMediatorUrl(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw ArgumentError.value(
        uri,
        'mediatorUrl',
        'Must be an HTTPS service URL without credentials or query parameters',
      );
    }
    return uri;
  }
}
