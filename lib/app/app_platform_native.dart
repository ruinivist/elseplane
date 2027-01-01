import 'dart:io';

import 'package:elseplane/app/platform_services.dart';
import 'package:elseplane/attachments/attachment_store_native.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/canvas_store_native.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/sync/publishing/publishing_setup_native.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

// Attachment writes can outlive the library store. Keep the lock until process exit.
RandomAccessFile? _processLock;

Future<PlatformServices> initializePlatform() async {
  final root = await getApplicationSupportDirectory();
  final lock = await File(p.join(root.path, 'library.lock')).open(mode: FileMode.append);
  try {
    await lock.lock();
    final library = SqliteCanvasStore.open(p.join(root.path, 'library.sqlite3'));
    _processLock = lock;
    return PlatformServices(
      library: library,
      attachments: FileAttachmentStore(Directory(p.join(root.path, 'media'))),
      projectFiles: createCanvasProjectFiles(),
      createSync: Platform.isLinux ? nativePublishing(root.path) : null,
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

void showPageTheme(String _) {}
const syncNotice = Text('GitHub Sync is not supported on Linux yet.');

class WorkspaceEvents {
  WorkspaceEvents(VoidCallback onHide, VoidCallback _, VoidCallback _, AppExitRequestCallback onExit)
    : _listener = AppLifecycleListener(onHide: onHide, onExitRequested: onExit);
  final AppLifecycleListener _listener;
  bool get touchOnly => false;
  void dispose() => _listener.dispose();
}
