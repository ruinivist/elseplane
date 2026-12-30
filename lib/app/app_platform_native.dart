import 'dart:io';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachment_store_native.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/library_store_native.dart';
import 'package:elseplane/publishing/publisher.dart';
import 'package:elseplane/publishing/publisher_native.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

LibraryStore createLibraryStore() => throw StateError('Native startup must supply a library store.');
AttachmentStore createAttachmentStore() => throw StateError('Native startup must supply an attachment store.');

// Attachment cleanup can outlive the document queue. Keep the lock until process exit.
RandomAccessFile? _processLock;

Future<
  ({LibraryStore library, AttachmentStore attachments, Uri? mediatorUrl, String? appSlug, PublisherFactory? publisher})
>
initializePlatform() async {
  final root = await getApplicationSupportDirectory();
  final lock = await File(p.join(root.path, 'library.lock')).open(mode: FileMode.append);
  try {
    await lock.lock();
    final library = SqliteLibraryStore.open(p.join(root.path, 'library.sqlite3'));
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

void closeLibrary(LibraryStore store, {bool startupFailed = false}) {
  if (store is! SqliteLibraryStore) return;
  store.close();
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
  WorkspaceEvents(VoidCallback onHide, VoidCallback _, AppExitRequestCallback onExit)
    : _listener = AppLifecycleListener(onHide: onHide, onExitRequested: onExit);
  final AppLifecycleListener _listener;
  bool get touchOnly => false;
  void dispose() => _listener.dispose();
}
