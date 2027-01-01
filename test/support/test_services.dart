import 'package:elseplane/app/platform_services.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/sync/sync.dart';

import 'library_fixtures.dart';

/// An empty canvas and no sync, kept in memory. Pass what a test is about.
PlatformServices testServices({
  CanvasStore? library,
  AttachmentStore? attachments,
  CanvasProjectFiles? projectFiles,
  SyncFactory? createSync,
  ShareRoute? share,
}) => PlatformServices(
  library: library ?? TestCanvasStore(),
  attachments: attachments ?? TestAttachmentStore(),
  projectFiles: projectFiles ?? TestProjectFiles(),
  createSync: createSync,
  share: share,
);
