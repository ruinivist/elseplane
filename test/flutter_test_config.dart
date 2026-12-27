import 'dart:async';

import 'drop_channels_stub.dart' if (dart.library.io) 'drop_channels_native.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  registerDropChannels();
  await testMain();
}
