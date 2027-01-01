import 'dart:io';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachment_store_native.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/canvas_store_native.dart';
import 'package:elseplane/sync/github/github_api.dart';
import 'package:elseplane/sync/publishing/publisher.dart';
import 'package:elseplane/sync/publishing/publisher_native.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

CanvasStore createCanvasStore() => throw StateError('Native startup must supply a library store.');
AttachmentStore createAttachmentStore() => throw StateError('Native startup must supply an attachment store.');

// Attachment writes can outlive the library store. Keep the lock until process exit.
RandomAccessFile? _processLock;

Future<
  ({CanvasStore library, AttachmentStore attachments, Uri? mediatorUrl, String? appSlug, PublisherFactory? publisher})
>
initializePlatform() async {
  final root = await getApplicationSupportDirectory();
  final lock = await File(p.join(root.path, 'library.lock')).open(mode: FileMode.append);
  try {
    await lock.lock();
    final library = SqliteCanvasStore.open(p.join(root.path, 'library.sqlite3'));
    _processLock = lock;
    return (
      library: library,
      attachments: FileAttachmentStore(Directory(p.join(root.path, 'media'))),
      mediatorUrl: null,
      appSlug: null,
      publisher: Platform.isLinux ? nativePublisher(root.path) : null,
    );
  } on Object {
    await lock.close();
    rethrow;
  }
}

Future<void> closeLibrary(CanvasStore store, {bool startupFailed = false}) async {
  if (store is! SqliteCanvasStore) return;
  await store.close();
  if (startupFailed) {
    _processLock?.closeSync();
    _processLock = null;
  }
}

Uri? initialShareRoute() => null;
void leaveGitHubShareRoute() => throw UnsupportedError('No native share routes.');
({GitHubApi api, String slug})? configureGitHub(GitHubApi? api, Uri? mediatorUrl, String? slug) => null;
const void Function(Uri)? navigateGitHubAuthorization = null;
const bool Function()? consumeGitHubCompletion = null;
const void Function(String)? openGitHubLink = null;
void showPageTheme(String _) {}
const syncNotice = Text('GitHub Sync is not supported on Linux yet.');

class WorkspaceEvents {
  WorkspaceEvents(VoidCallback onHide, VoidCallback _, VoidCallback _, AppExitRequestCallback onExit)
    : _listener = AppLifecycleListener(onHide: onHide, onExitRequested: onExit);
  final AppLifecycleListener _listener;
  bool get touchOnly => false;
  void dispose() => _listener.dispose();
}
