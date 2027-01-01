import 'dart:js_interop';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachment_store_web.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/canvas_store_web.dart';
import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/github/github_browser.dart';
import 'package:elseplane/sync/github/github_installation.dart';
import 'package:elseplane/sync/github/github_share_link.dart';
import 'package:elseplane/sync/publishing/publisher.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

export 'package:elseplane/sync/github/github_browser.dart'
    show consumeGitHubCompletion, leaveGitHubShareRoute, navigateGitHubAuthorization, openGitHubLink;

IndexedDbCanvasStore createCanvasStore() => IndexedDbCanvasStore();
PlatformAttachmentStore createAttachmentStore() => PlatformAttachmentStore();
Future<void> closeLibrary(CanvasStore _, {bool startupFailed = false}) async {}
const Widget? syncNotice = null;

/// Recolors the page behind Flutter, which web/index.html styled for the theme the app started with.
void showPageTheme(String id) => web.document.documentElement!.setAttribute('data-theme', id);

class WorkspaceEvents {
  WorkspaceEvents(VoidCallback onHide, VoidCallback onReturn, VoidCallback onPointerChange, AppExitRequestCallback _) {
    _pointerChanged = ((web.Event _) => onPointerChange()).toJS;
    _visibilityChanged = ((web.Event _) {
      web.document.hidden ? onHide() : onReturn();
    }).toJS;
    _returned = ((web.Event _) => onReturn()).toJS;
    _touchOnly.addEventListener('change', _pointerChanged);
    web.document.addEventListener('visibilitychange', _visibilityChanged);
    for (final event in _returns) {
      web.window.addEventListener(event, _returned);
    }
  }
  final web.MediaQueryList _touchOnly = web.window.matchMedia('(any-hover: none) and (any-pointer: coarse)');
  late final JSFunction _pointerChanged;
  late final JSFunction _visibilityChanged;
  late final JSFunction _returned;

  /// The browser can also bring back a page it kept after someone left it.
  static const _returns = ['focus', 'pageshow'];
  bool get touchOnly => _touchOnly.matches;
  void dispose() {
    _touchOnly.removeEventListener('change', _pointerChanged);
    web.document.removeEventListener('visibilitychange', _visibilityChanged);
    for (final event in _returns) {
      web.window.removeEventListener(event, _returned);
    }
  }
}

Future<
  ({CanvasStore library, AttachmentStore attachments, Uri? mediatorUrl, String? appSlug, PublisherFactory? publisher})
>
initializePlatform() async {
  await BrowserContextMenu.disableContextMenu();
  final github = await _loadConfig();
  return (
    library: createCanvasStore(),
    attachments: createAttachmentStore(),
    mediatorUrl: github?.mediatorUrl,
    appSlug: github?.appSlug,
    publisher: null,
  );
}

Future<({Uri mediatorUrl, String appSlug})?> _loadConfig() async {
  if (!const bool.fromEnvironment('GITHUB_SAME_ORIGIN')) return null;
  final client = http.Client();
  try {
    return await loadSelfHostedGitHubConfig(currentGitHubBrowserLocation(), client);
  } on Exception {
    debugPrint('Self-hosted GitHub Sync configuration could not be loaded.');
    return null;
  } finally {
    client.close();
  }
}

Uri? initialShareRoute() {
  final route = currentGitHubBrowserLocation();
  return GitHubShareLink.matches(route) ? route : null;
}

({GitHubApi api, String slug})? configureGitHub(GitHubApi? api, Uri? mediatorUrl, String? slug) {
  if (api != null) return (api: api, slug: _requireGitHubAppSlug(slug));
  const configuredUrl = String.fromEnvironment('GITHUB_MEDIATOR_URL');
  if (mediatorUrl == null && configuredUrl.isEmpty) return null;
  final uri = mediatorUrl ?? Uri.tryParse(configuredUrl);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('GITHUB_MEDIATOR_URL must be an HTTPS service URL.');
  }
  final appSlug = _requireGitHubAppSlug(slug ?? const String.fromEnvironment('GITHUB_APP_SLUG'));
  return (api: createBrowserGitHubApi(uri), slug: appSlug);
}

String _requireGitHubAppSlug(String? slug) {
  if (slug == null || slug.isEmpty) {
    throw const FormatException('GITHUB_APP_SLUG must be configured when GitHub is enabled.');
  }
  gitHubAppInstallationUri(slug);
  return slug;
}
