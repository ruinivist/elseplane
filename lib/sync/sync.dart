// Connects the library to a place outside the app, such as GitHub or a folder.
// Workspace holds at most one Sync and knows nothing else about it.

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/widgets.dart';

/// Whether the title marks uncommitted work, and its commit action unless nothing can be committed now.
typedef SyncTitle = ({bool uncommitted, void Function(BuildContext)? commit});

typedef SyncFactory = Sync Function(SyncHost host);

/// Each kind of sync has a setup file that builds one of these.
final class Sync {
  const Sync({
    required this.changes,
    required this.start,
    required this.settings,
    required this.dispose,
    this.title,
    this.shareUriFor,
  });

  /// Fires when [title] or [shareUriFor] may answer differently.
  final Listenable changes;

  /// Runs once, after the library has loaded. Returns whether Settings should open at Sync.
  final bool Function() start;
  final Widget settings;
  final VoidCallback dispose;

  /// Null if canvases are not committed one by one.
  final SyncTitle Function()? title;

  /// The link that shows a canvas to others, or null while it has none. Null if this sync has no such links.
  final Uri? Function(String fileId)? shareUriFor;
}

/// What a sync may use. It lives as long as the Workspace that supplies it.
final class SyncHost {
  const SyncHost({
    required this.library,
    required this.attachments,
    required this.notifications,
    required this.whileBlocked,
    required this.mayLeave,
    required this.finishFirst,
    required this.showImport,
  });

  final LibraryController library;
  final Attachments attachments;
  final NotificationController notifications;

  /// Blocks the canvas while an action runs.
  final Future<void> Function(Future<void> Function() action) whileBlocked;

  /// Whether nothing would be cut off by leaving the app. Otherwise tells the person why.
  final bool Function() mayLeave;

  /// Keeps the app open while `action` runs. If the person tries to leave, `message` says what still runs.
  final Future<T> Function<T>(String message, Future<T> Function() action) finishFirst;

  /// Opens the import dialog and returns once it is closed. The dialog shows `name` and calls `open` for the source.
  final Future<void> Function(
    String name,
    Future<TransferSource> Function(bool Function() isCurrent) open, {
    GitHubDestination? destination,
  })
  showImport;
}
