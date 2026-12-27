import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irondash_message_channel/irondash_message_channel.dart';
// The plugin exposes its test context only from the native implementation.
import 'package:super_native_extensions/src/native/context.dart';

void registerDropChannels() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final context = superNativeExtensionsContext as MockMessageChannelContext;
  for (final channel in ['DropManager', 'DragManager']) {
    context.registerMockMethodCallHandler(channel, (call) async => null);
  }
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('dev.irondash.engine_context'),
    (call) async => 1,
  );
}
