// Workspace owns the publishing lifetime. Platform setup supplies the implementation.
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:flutter/widgets.dart';

typedef PublisherFactory = Publisher Function({
  required LibraryController library,
  required Attachments attachments,
  required bool Function() beginTransfer,
  required VoidCallback endTransfer,
  required VoidCallback resumeInput,
  required ValueChanged<String> report,
});

abstract interface class Publisher {
  Widget get settings;
  void attachmentsChanged(Set<String> references);
  void dispose();
}
