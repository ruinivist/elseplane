import 'dart:js_interop';

import 'package:elseplane/app/platform_services.dart';
import 'package:elseplane/attachments/attachment_store_web.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/canvas_store_web.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/sync/github/github_browser.dart';
import 'package:elseplane/sync/github/github_share_link.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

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

Future<PlatformServices> initializePlatform() async {
  await BrowserContextMenu.disableContextMenu();
  return PlatformServices(
    library: IndexedDbCanvasStore(),
    attachments: PlatformAttachmentStore(),
    projectFiles: createCanvasProjectFiles(),
    createSync: await loadGitHubSync(),
    share: currentShareRoute(),
  );
}

ShareRoute? currentShareRoute({http.Client Function() createHttpClient = http.Client.new}) {
  final uri = currentGitHubBrowserLocation();
  if (!GitHubShareLink.matches(uri)) return null;
  return (uri: uri, createHttpClient: createHttpClient, leave: leaveGitHubShareRoute);
}
