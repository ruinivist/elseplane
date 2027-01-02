import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_import.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_fixtures.dart';

const _demoImagePath = 'attachments/00000000-0000-4000-8000-000000000001.jpg';
final _demoImageBytes = Uint8List.fromList([1, 2, 3]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_installDemoAssetFixture);

  late TestCanvasStore store;
  late TestAttachmentStore attachments;
  late LibraryController controller;

  setUp(() async {
    store = TestCanvasStore.empty();
    attachments = TestAttachmentStore();
    controller = LibraryController(
      store: store,
      attachments: Attachments(attachments),
      files: TestProjectFiles(),
    );
    await controller.load();
  });
  tearDown(() => controller.dispose());

  test('creates and opens uniquely named demos with exact image keys', () async {
    await createDemo(controller);
    expect(controller.openPath, 'Demo.canvas.json');
    expect(attachments.writes, [_demoImagePath]);

    await createDemo(controller);
    expect(controller.openPath, 'Demo 2.canvas.json');
    expect(store.library.canvases.map((file) => file.name), ['Untitled', 'Demo', 'Demo 2']);
    expect(controller.document.elements.whereType<MediaElementData>().single.url, _demoImagePath);
    expect(attachments.files, {_demoImagePath: _demoImageBytes});
  });
}

void _installDemoAssetFixture() {
  final document = CanvasDocument(
    background: CanvasBackgroundKind.plain,
    elements: [MediaElementData(id: 'demo-image', position: Offset.zero, width: 120, url: _demoImagePath)],
  );
  final bytes = encodeTransferZip(
    TransferTree(
      files: {
        'Demo.canvas.json': Uint8List.fromList(
          utf8.encode(const JsonEncoder.withIndent('  ').convert(document.toJson())),
        ),
        _demoImagePath: _demoImageBytes,
      },
    ),
  );
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (message) {
    if (utf8.decode(message!.buffer.asUint8List()) != 'assets/demo/canvas.elseplane.zip') return null;
    return Future.value(ByteData.sublistView(bytes));
  });
}
