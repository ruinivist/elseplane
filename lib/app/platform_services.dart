// What the platform supplies to the app. Each app_platform file builds one at startup, and tests build their own.

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/sync/sync.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The share link that the app was opened with. `leave` removes it from the address.
typedef ShareRoute = ({Uri uri, http.Client Function() createHttpClient, VoidCallback leave});

final class PlatformServices {
  const PlatformServices({
    required this.library,
    required this.attachments,
    required this.projectFiles,
    this.createSync,
    this.share,
  });

  final CanvasStore library;
  final AttachmentStore attachments;
  final CanvasProjectFiles projectFiles;

  /// Null if nothing can be synced on this platform or in this build.
  final SyncFactory? createSync;
  final ShareRoute? share;
}
