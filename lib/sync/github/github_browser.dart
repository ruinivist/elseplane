// Isolates browser-only GitHub navigation and cookie-enabled mediator setup.

import 'dart:convert';

import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/github/github_installation.dart';
import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

Uri currentGitHubBrowserLocation() => Uri.parse(web.window.location.href);

Future<({Uri mediatorUrl, String appSlug})> loadSelfHostedGitHubConfig(Uri location, http.Client client) async {
  if (location.scheme != 'https' || location.host.isEmpty || location.userInfo.isNotEmpty) {
    throw const FormatException('Self-hosted Sync requires HTTPS.');
  }
  final origin = Uri.parse(location.origin);
  final request = http.Request('GET', origin.resolve('/github-config.json'))..followRedirects = false;
  final response = await client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 5));
  if (response.statusCode != 200) {
    throw const FormatException('Self-hosted Sync configuration is unavailable.');
  }
  final config = jsonDecode(response.body);
  if (config is! Map<String, dynamic> || config['githubAppSlug'] is! String) {
    throw const FormatException('Self-hosted Sync requires a GitHub App slug.');
  }
  final slug = config['githubAppSlug'] as String;
  if (!isGitHubAppSlug(slug)) {
    throw const FormatException('Invalid self-hosted GitHub App slug.');
  }
  return (mediatorUrl: origin, appSlug: slug);
}

void leaveGitHubShareRoute() => web.window.history.replaceState(null, '', '/');

GitHubApi createBrowserGitHubApi(Uri mediatorUrl) {
  final mediatorClient = BrowserClient()..withCredentials = true;
  return GitHubApi(mediatorUrl: mediatorUrl, mediatorClient: mediatorClient, githubClient: http.Client());
}

void navigateGitHubAuthorization(Uri uri) {
  if (uri.scheme != 'https' ||
      uri.host.toLowerCase() != 'github.com' ||
      uri.path != '/login/oauth/authorize' ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443) {
    throw ArgumentError.value(uri, 'uri', 'Expected the GitHub OAuth authorization URL');
  }
  web.window.location.href = uri.toString();
}

bool consumeGitHubCompletion() {
  final current = currentGitHubBrowserLocation();
  final parameters = <String, dynamic>{
    for (final entry in current.queryParametersAll.entries) entry.key: entry.value,
  };
  final completionValues = parameters['github'];
  if (completionValues is! List<String> || !completionValues.contains('complete')) return false;
  final remaining = completionValues.where((value) => value != 'complete').toList();
  if (remaining.isEmpty) {
    parameters.remove('github');
  } else {
    parameters['github'] = remaining;
  }
  web.window.history.replaceState(
    null,
    '',
    current.replace(queryParameters: parameters).toString(),
  );
  return true;
}

void openGitHubLink(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.toLowerCase() != 'github.com' ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443) {
    throw ArgumentError.value(url, 'url', 'Expected an HTTPS GitHub URL');
  }
  web.window.open(uri.toString(), '_blank', 'noopener');
}
