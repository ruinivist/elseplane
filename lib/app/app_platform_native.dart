import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:flutter/widgets.dart';

LibraryStore createLibraryStore() => throw StateError('Native startup must supply a library store.');
AttachmentStore createAttachmentStore() => throw StateError('Native startup must supply an attachment store.');

Future<({Uri mediatorUrl, String appSlug})?> initializePlatform() async => null;
Uri? initialShareRoute() => null;
void leaveGitHubShareRoute() => throw UnsupportedError('No native share routes.');
({GitHubApi api, String slug})? configureGitHub(GitHubApi? api, Uri? mediatorUrl, String? slug) => null;
const void Function(Uri)? navigateGitHubAuthorization = null;
const bool Function()? consumeGitHubCompletion = null;
const void Function(String)? openGitHubLink = null;
const syncNotice = Text('GitHub Sync is not supported on Linux yet.');

class WorkspaceEvents {
  WorkspaceEvents(VoidCallback onHide, VoidCallback _) : _listener = AppLifecycleListener(onHide: onHide);
  final AppLifecycleListener _listener;
  bool get touchOnly => false;
  void dispose() => _listener.dispose();
}
