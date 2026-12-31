import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/debug/demo_canvas.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/transfer/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/library_fixtures.dart';

const _demoImagePath = 'attachments/00000000-0000-4000-8000-000000000001.jpg';
final _demoImageBytes = Uint8List.fromList([1, 2, 3]);
int _demoAssetReadCount = 0;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_installDemoAssetFixture);

  late TestLibraryStore store;
  late TestAttachmentStore attachments;
  late LibraryController controller;
  final invalidations = <Set<String>>[];

  setUp(() async {
    store = TestLibraryStore.empty();
    attachments = TestAttachmentStore();
    invalidations.clear();
    controller = LibraryController(
      store: store,
      attachments: attachments,
      files: TestProjectFiles(),
      onAttachmentPathsChanged: invalidations.add,
    );
    await controller.load();
  });
  tearDown(() => controller.dispose());

  test('does not read the demo during library load', () {
    expect(_demoAssetReadCount, 0);
  });

  test('creates and opens uniquely named demos with exact image keys', () async {
    final firstId = await controller.createDemo();
    expect(controller.library.file(firstId).name, 'Demo');
    expect(controller.library.currentId, firstId);
    expect(store.writes, hasLength(1));
    expect(attachments.writes, [_demoImagePath]);
    expect(invalidations, [
      {_demoImagePath},
    ]);

    final secondId = await controller.createDemo();
    expect(controller.library.file(secondId).name, 'Demo 2');
    expect(controller.library.currentId, secondId);
    expect(store.writes, hasLength(2));
    expect(controller.library.current.document!.elements.whereType<MediaElementData>().single.url, _demoImagePath);

    final source = await loadDemoCanvas();
    expect(attachments.files[_demoImagePath], await source.readAttachment(_demoImagePath));
  });

  test('failed image close keeps library unpublished and invalidates attempted key', () async {
    final before = controller.library;
    attachments.failWrite = (_) => true;

    await expectLater(controller.createDemo(), throwsStateError);

    expect(controller.library, same(before));
    expect(store.writes, isEmpty);
    expect(attachments.writes, [_demoImagePath]);
    expect(invalidations, [
      {_demoImagePath},
    ]);
    expect(await (await loadDemoCanvas()).readAttachment(_demoImagePath), _demoImageBytes);
  });

  test('failed metadata save leaves demo bytes but does not publish the canvas', () async {
    final before = controller.library;
    store.failSaves = true;

    await expectLater(controller.createDemo(), throwsStateError);

    expect(controller.library, same(before));
    expect(store.writes, hasLength(1));
    expect(attachments.writes, [_demoImagePath]);
    expect(attachments.files[_demoImagePath], _demoImageBytes);
    expect(invalidations, [
      {_demoImagePath},
    ]);
  });
}

void _installDemoAssetFixture() {
  _demoAssetReadCount = 0;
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
    _demoAssetReadCount++;
    return Future.value(ByteData.sublistView(bytes));
  });
}
