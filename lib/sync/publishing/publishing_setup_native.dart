// Builds the folder mirror from its publisher and its settings.

import 'dart:async';

import 'package:elseplane/sync/publishing/publisher_native.dart';
import 'package:elseplane/sync/publishing/publishing_settings_native.dart';
import 'package:elseplane/sync/sync.dart';

/// Keeps its private records in [supportPath].
SyncFactory nativePublishing(String supportPath) => (host) {
  final publisher = NativePublisher(
    supportPath: supportPath,
    library: host.library,
    attachments: host.attachments,
    report: host.notifications.showError,
    finishFirst: host.finishFirst,
  );
  return Sync(
    changes: publisher,
    start: () {
      unawaited(publisher.start());
      return false;
    },
    settings: PublishingSettings(publisher: publisher),
    dispose: publisher.dispose,
  );
};
