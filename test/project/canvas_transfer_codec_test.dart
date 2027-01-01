import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:flutter_test/flutter_test.dart';

import '../canvas/frame_fixture.dart';
import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

void main() {
  const imageReference = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
  const imageA = 'A/$imageReference';
  const imageB = 'B/$imageReference';

  test('encodes captured current and whole-library scopes with full parent keys', () async {
    final a = _document(imageReference, 'a');
    final b = framedDocument.copyWith(
      background: CanvasBackgroundKind.plain,
      elements: [
        ...framedDocument.elements,
        MediaElementData(id: 'b', position: Offset.zero, width: 300, url: imageReference),
        for (final id in ['parent', 'child'])
          TextElementData(
            id: id,
            position: Offset.zero,
            size: const Size(200, 120),
            markdown: id,
            style: const TextNodeStyle(fontFamily: 'Inter'),
          ),
      ],
      outline: [
        ...framedDocument.outline,
        CanvasOutlineNode(
          elementId: 'parent',
          children: [CanvasOutlineNode(elementId: 'child')],
        ),
      ],
    );
    final library = CanvasLibrary(
      currentId: 'b',
      files: [
        const CanvasFile(id: 'a-folder', name: 'A'),
        CanvasFile(id: 'a', name: 'Map', parentId: 'a-folder', document: a),
        const CanvasFile(id: 'b-folder', name: 'B'),
        CanvasFile(id: 'b', name: 'Map', parentId: 'b-folder', document: b),
        const CanvasFile(id: 'empty', name: 'Empty', parentId: 'b-folder'),
      ],
    );
    final store = TestAttachmentStore({
      imageReference: Uint8List.fromList([2]),
    });

    final current = await encodeTransfer(library.currentTransferCanvas, Attachments(store));
    expect(current.files.keys, {'B/Map.canvas.json', imageB});
    expect(current.directories, {'B'});
    expect(jsonDecode(utf8.decode(current.files['B/Map.canvas.json']!)), b.toJson());
    final reimported = await decodeTransfer(ZipTransferSource(encodeTransferZip(current)));
    expect(reimported.skippedCanvases, isEmpty);
    expect(reimported.canvases['B/Map.canvas.json'], b);
    expect(await reimported.readAttachment(imageB), [2]);

    final whole = await encodeTransfer(library.allTransferCanvases, Attachments(store));
    expect(whole.files.keys, {'A/Map.canvas.json', imageA, 'B/Map.canvas.json', imageB});
    expect(whole.directories, {'A', 'B', 'B/Empty'});
    expect([whole.files[imageA], whole.files[imageB]], everyElement([2]));
  });

  test('nested PDF transfers preserve reading state and bytes without decoding', () async {
    const path = 'attachments/123e4567-e89b-42d3-a456-426614174000.pdf';
    final pdf = MediaElementData(
      id: 'pdf',
      position: Offset.zero,
      width: 480,
      url: path,
      pdf: newPdfView('Notes.pdf'),
    ).withPdfPosition((page: 5, offset: 0.2, zoom: 1.5));
    final document = CanvasDocument(background: CanvasBackgroundKind.plain, elements: [pdf]);
    final library = CanvasLibrary(
      currentId: 'notes',
      files: [
        const CanvasFile(id: 'folder', name: 'Work'),
        CanvasFile(id: 'notes', name: 'Notes', parentId: 'folder', document: document),
      ],
    );
    final store = TestAttachmentStore({
      path: Uint8List.fromList([1, 2, 3]),
    });
    final tree = await encodeTransfer(library.currentTransferCanvas, Attachments(store));
    final restored = await decodeTransfer(ZipTransferSource(encodeTransferZip(tree)));
    expect(restored.canvases['Work/Notes.canvas.json'], document);
    expect(await restored.readAttachment('Work/$path'), [1, 2, 3]);
  });

  test('missing attachments remain references and storage failures propagate', () async {
    final tree = await encodeTransfer(
      CanvasLibrary.initial(_document(imageReference, 'one')).currentTransferCanvas,
      Attachments(TestAttachmentStore()),
    );
    expect(tree.files.keys, {'Untitled.canvas.json'});
    expect(
      () => encodeTransfer(
        CanvasLibrary.initial(_document(imageReference, 'two')).currentTransferCanvas,
        Attachments(TestAttachmentStore()..failRead = (_) => true),
      ),
      throwsStateError,
    );
  });

  test('decodes valid documents, preserves empty folders, and stores only eligible images', () async {
    final valid = _document(imageReference, 'valid');
    final skipped = _document('attachments/123e4567-e89b-42d3-a456-426614174001.png', 'skipped');
    final source = _MemorySource(
      files: {
        'Projects/Map.canvas.json': _json(valid.toJson()),
        'Projects/Broken.canvas.json': Uint8List.fromList([0xff]),
        'Projects/Unsupported.canvas.json': _json({
          ..._document('attachments/123e4567-e89b-42d3-a456-426614174001.png', 'unsupported').toJson(),
          'version': 9,
        }),
        'Projects/attachments/123e4567-e89b-42d3-a456-426614174000.png': Uint8List.fromList([1, 2, 3]),
        'Projects/attachments/123e4567-e89b-42d3-a456-426614174001.png': Uint8List.fromList([4]),
        'Unused.canvas.json': _json(skipped.toJson()),
        'README': Uint8List.fromList([5]),
        '.git/config': Uint8List.fromList([6]),
        '.git/Hidden.canvas.json': _json(valid.toJson()),
      },
      directories: {'Projects/Empty', '.git'},
    );

    final decoded = await decodeTransfer(source);
    expect(decoded.canvases.keys, {'Projects/Map.canvas.json', 'Unused.canvas.json'});
    expect(decoded.canvases['Projects/Map.canvas.json'], valid);
    expect(decoded.attachmentPaths, {'Projects/$imageReference'});
    expect(await decoded.readAttachment('Projects/$imageReference'), [1, 2, 3]);
    expect(decoded.directories, {'Projects', 'Projects/Empty'});
    expect(decoded.skippedCanvases.map((issue) => (issue.path, issue.reason)), [
      ('Projects/Broken.canvas.json', 'Invalid UTF-8'),
      ('Projects/Unsupported.canvas.json', 'Unsupported canvas schema'),
    ]);
    expect(source.reads, isNot(contains('Projects/attachments/123e4567-e89b-42d3-a456-426614174001.png')));
    expect(source.reads, isNot(contains('.git/config')));
    expect(source.reads, isNot(contains('README')));
  });

  test('preserves raw media sources and corrupt referenced image bytes', () async {
    const rawSources = [
      '  example.com/articles/design  ',
      'javascript:alert(1)',
      'https:///missing-host',
      imageReference,
    ];
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        for (var index = 0; index < rawSources.length; index++)
          MediaElementData(id: 'media-$index', position: Offset.zero, width: 120, url: rawSources[index]),
      ],
    );
    final corruptImageBytes = Uint8List.fromList([1, 2, 3]);

    final decoded = await decodeTransfer(
      _MemorySource(
        files: {
          'Canvas.canvas.json': _json(document.toJson()),
          imageReference: corruptImageBytes,
        },
      ),
    );

    expect(
      decoded.canvases['Canvas.canvas.json']!.elements.whereType<MediaElementData>().map((element) => element.url),
      rawSources,
    );
    expect(await decoded.readAttachment(imageReference), corruptImageBytes);
  });

  test('skips malformed JSON and schemas with fixed reasons', () async {
    final candidate = await decodeTransfer(
      _MemorySource(
        files: {
          'Json.canvas.json': Uint8List.fromList(utf8.encode('{')),
          'Malformed.canvas.json': _json({
            'version': CanvasDocument.version,
            'background': 'unknown',
            'elements': <Object?>[],
          }),
          'Unsupported.canvas.json': _json({'version': CanvasDocument.version + 1}),
        },
      ),
    );
    expect(candidate.canvases, isEmpty);
    expect(candidate.skippedCanvases.map((issue) => issue.reason), [
      'Invalid JSON',
      'Invalid canvas schema',
      'Unsupported canvas schema',
    ]);
  });

  test('validates all source paths and sizes before reading documents', () async {
    final invalidPath = _MemorySource(files: {'../Map.canvas.json': Uint8List(0)});
    await expectLater(decodeTransfer(invalidPath), throwsFormatExceptionWith('Invalid attachment path'));
    expect(invalidPath.reads, isEmpty);

    final badCanvasLocation = _MemorySource(
      files: {'attachments/Map.canvas.json': _json(_document('', 'bad').toJson())},
    );
    await expectLater(decodeTransfer(badCanvasLocation), throwsFormatExceptionWith('Invalid attachment path'));
    expect(badCanvasLocation.reads, isEmpty);

    // Directly inside `attachments` the image path rule rejects it first.
    final nestedCanvasLocation = _MemorySource(
      files: {'attachments/Maps/Map.canvas.json': _json(_document('', 'bad').toJson())},
    );
    await expectLater(
      decodeTransfer(nestedCanvasLocation),
      throwsFormatExceptionWith('Canvas inside attachments namespace: attachments/Maps/Map.canvas.json'),
    );
    expect(nestedCanvasLocation.reads, isEmpty);

    final oversizedImage = _MemorySource(
      files: {'attachments/123e4567-e89b-42d3-a456-426614174000.png': Uint8List(1)},
      declaredSizes: {'attachments/123e4567-e89b-42d3-a456-426614174000.png': attachmentMaximumBytes + 1},
    );
    await expectLater(
      decodeTransfer(oversizedImage),
      throwsFormatExceptionWith('Attachment exceeds 40 MB: $imageReference'),
    );
    expect(oversizedImage.reads, isEmpty);

    final oversizedDocument = _MemorySource(
      files: {'Map.canvas.json': Uint8List(1)},
      declaredSizes: {'Map.canvas.json': canvasDocumentMaximumBytes + 1},
    );
    await expectLater(
      decodeTransfer(oversizedDocument),
      throwsFormatExceptionWith('Canvas exceeds 100 MiB: Map.canvas.json'),
    );
    expect(oversizedDocument.reads, isEmpty);

    final invalidImagePath = _MemorySource(files: {'attachments/not-an-image.png': Uint8List(0)});
    await expectLater(decodeTransfer(invalidImagePath), throwsFormatExceptionWith('Invalid attachment path'));
    expect(invalidImagePath.reads, isEmpty);

    final missingSize = _MemorySource(files: {'README': Uint8List(0)}, omitSizes: true);
    await expectLater(decodeTransfer(missingSize), throwsFormatExceptionWith('Missing transfer entry size: README'));
    expect(missingSize.reads, isEmpty);
  });

  for (final canReadAgain in [true, false]) {
    test('checks files with no total limit and ${canReadAgain ? 'rereads' : 'keeps'} them for saving', () async {
      final largest = Uint8List(attachmentMaximumBytes);
      final references = [
        for (var index = 0; index < 4; index++) imageReference.replaceFirst('000.png', '00$index.png'),
      ];
      final document = CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          for (final (index, url) in references.indexed)
            MediaElementData(id: '$index', position: Offset.zero, width: 300, url: url),
        ],
      );
      final source = _MemorySource(
        files: {'Map.canvas.json': _json(document.toJson()), for (final path in references) path: largest},
        canReadAgain: canReadAgain,
      );
      final decoded = await decodeTransfer(source);
      expect(decoded.attachmentPaths, references.toSet());
      expect(source.reads, ['Map.canvas.json', ...references]);

      source.reads.clear();
      expect(await decoded.readAttachment(references.last), same(largest));
      expect(source.reads, canReadAgain ? [references.last] : isEmpty);
    });
  }

  test('source read and declared-size failures are not skipped documents', () async {
    final sourceFailure = _MemorySource(
      files: {'Map.canvas.json': _json(_document('', 'read').toJson())},
    )..failReads = true;
    await expectLater(decodeTransfer(sourceFailure), throwsStateError);

    final mismatch = _MemorySource(
      files: {'Map.canvas.json': _json(_document('', 'size').toJson())},
      declaredSizes: {'Map.canvas.json': 1},
    );
    await expectLater(
      decodeTransfer(mismatch),
      throwsFormatExceptionWith('Transfer entry size mismatch: Map.canvas.json'),
    );
  });

  test('defaults to sequential sorted reads and preserves document order', () async {
    final source = _ControlledSource({
      'Z.canvas.json': _json(_document('', 'z').toJson()),
      'A.canvas.json': _json(_document('', 'a').toJson()),
    });
    final decoding = decodeTransfer(source);

    await source.waitForReadCount(1);
    expect(source.startedPaths, ['A.canvas.json']);
    expect(source.maximumConcurrentReads, 1);
    source.completeRead('A.canvas.json');
    await source.waitForReadCount(2);
    expect(source.startedPaths, ['A.canvas.json', 'Z.canvas.json']);
    source.completeRead('Z.canvas.json');

    final decoded = await decoding;
    expect(decoded.canvases.keys, ['Z.canvas.json', 'A.canvas.json']);
    expect(
      decoded.canvases.values.map((document) => document.elements.whereType<MediaElementData>().single.id),
      ['z', 'a'],
    );
  });

  test('bounded reads claim sorted paths as slots open and decode deterministically', () async {
    final source = _ControlledSource({
      'C.canvas.json': _json(_document('', 'c').toJson()),
      'A.canvas.json': _json(_document('', 'a').toJson()),
      'B.canvas.json': _json(_document('', 'b').toJson()),
    });
    final decoding = decodeTransfer(source, maxConcurrentReads: 2);

    await source.waitForReadCount(2);
    expect(source.startedPaths, ['A.canvas.json', 'B.canvas.json']);
    expect(source.maximumConcurrentReads, 2);
    source.completeRead('B.canvas.json');
    await source.waitForReadCount(3);
    expect(source.startedPaths, ['A.canvas.json', 'B.canvas.json', 'C.canvas.json']);
    expect(source.maximumConcurrentReads, 2);
    source
      ..completeRead('C.canvas.json')
      ..completeRead('A.canvas.json');

    final decoded = await decoding;
    expect(decoded.canvases.keys, ['C.canvas.json', 'A.canvas.json', 'B.canvas.json']);
    expect(
      decoded.canvases.values.map((document) => document.elements.whereType<MediaElementData>().single.id),
      ['c', 'a', 'b'],
    );
  });

  test('read failure stops claims and returns before a slow sibling', () async {
    final source = _ControlledSource({
      'A.canvas.json': _json(_document('', 'a').toJson()),
      'B.canvas.json': _json(_document('', 'b').toJson()),
      'C.canvas.json': _json(_document('', 'c').toJson()),
    });
    final decoding = decodeTransfer(source, maxConcurrentReads: 2);
    await source.waitForReadCount(2);

    source.failRead('A.canvas.json', StateError('read failed'));
    await expectLater(decoding, throwsStateError);
    expect(source.startedPaths, ['A.canvas.json', 'B.canvas.json']);
    expect(source.inFlightReads, 1);

    source.failRead('B.canvas.json', StateError('late sibling failure'));
    await Future<void>.delayed(Duration.zero);
    expect(source.inFlightReads, 0);
    expect(source.startedPaths, ['A.canvas.json', 'B.canvas.json']);
  });

  test('cancellation stops claims and ignores a late sibling result', () async {
    var current = true;
    final source = _ControlledSource({
      'A.canvas.json': _json(_document('', 'a').toJson()),
      'B.canvas.json': _json(_document('', 'b').toJson()),
      'C.canvas.json': _json(_document('', 'c').toJson()),
    });
    final decoding = decodeTransfer(
      source,
      maxConcurrentReads: 2,
      isCurrent: () => current,
    );
    await source.waitForReadCount(2);

    current = false;
    source.completeRead('A.canvas.json');
    await expectLater(decoding, throwsA(isA<Exception>()));
    expect(source.startedPaths, ['A.canvas.json', 'B.canvas.json']);
    expect(source.inFlightReads, 1);

    source.completeRead('B.canvas.json');
    await Future<void>.delayed(Duration.zero);
    expect(source.inFlightReads, 0);
    expect(source.startedPaths, ['A.canvas.json', 'B.canvas.json']);
  });

  test('rejects a nonpositive read limit', () async {
    await expectLater(
      decodeTransfer(_ControlledSource({}), maxConcurrentReads: 0),
      throwsArgumentError,
    );
  });

  test('standalone source strips only the final suffix and validates its basename', () async {
    final source = StandaloneCanvasTransferSource(
      name: 'Résumé.canvas.json.canvas.json',
      bytes: _json(_document('', 'standalone').toJson()),
    );
    expect((await source.entries()).single.path, 'Résumé.canvas.json.canvas.json');
    expect(
      () => StandaloneCanvasTransferSource(name: '../Map.canvas.json', bytes: Uint8List(0)),
      throwsFormatExceptionWith('Invalid canvas filename'),
    );
    expect(
      () => StandaloneCanvasTransferSource(name: '.canvas.json', bytes: Uint8List(0)),
      throwsFormatExceptionWith('Invalid canvas path: .canvas.json'),
    );
  });
}

Uint8List _json(Object? value) => Uint8List.fromList(utf8.encode(jsonEncode(value)));

CanvasDocument _document(String reference, String id) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    MediaElementData(id: id, position: Offset.zero, width: 300, url: reference),
  ],
);

class _MemorySource implements TransferSource {
  _MemorySource({
    required this.files,
    this.directories = const {},
    this.declaredSizes = const {},
    this.omitSizes = false,
    this.canReadAgain = false,
  });

  @override
  final bool canReadAgain;

  final Map<String, Uint8List> files;
  final Set<String> directories;
  final Map<String, int> declaredSizes;
  final bool omitSizes;
  final List<String> reads = [];
  bool failReads = false;

  @override
  Future<List<TransferEntry>> entries() async => [
    for (final entry in files.entries)
      TransferEntry(
        path: entry.key,
        kind: TransferEntryKind.regularFile,
        size: omitSizes ? null : declaredSizes[entry.key] ?? entry.value.length,
      ),
    for (final path in directories) TransferEntry(path: path, kind: TransferEntryKind.directory),
  ];

  @override
  Future<Uint8List> read(String path) async {
    reads.add(path);
    if (failReads) throw StateError('source read failed');
    return files[path]!;
  }
}

class _ControlledSource implements TransferSource {
  _ControlledSource(this.files);

  @override
  bool get canReadAgain => false;

  final Map<String, Uint8List> files;
  final List<String> startedPaths = [];
  final Map<String, Completer<Uint8List>> _pendingReads = {};
  final List<({int count, Completer<void> completer})> _readWaiters = [];
  int inFlightReads = 0;
  int maximumConcurrentReads = 0;

  @override
  Future<List<TransferEntry>> entries() async => [
    for (final entry in files.entries)
      TransferEntry(path: entry.key, kind: TransferEntryKind.regularFile, size: entry.value.length),
  ];

  @override
  Future<Uint8List> read(String path) async {
    final completer = Completer<Uint8List>();
    _pendingReads[path] = completer;
    startedPaths.add(path);
    inFlightReads++;
    if (inFlightReads > maximumConcurrentReads) maximumConcurrentReads = inFlightReads;
    _notifyReadWaiters();
    try {
      return await completer.future;
    } finally {
      inFlightReads--;
    }
  }

  Future<void> waitForReadCount(int count) {
    if (startedPaths.length >= count) return Future.value();
    final completer = Completer<void>();
    _readWaiters.add((count: count, completer: completer));
    return completer.future;
  }

  void completeRead(String path) => _pendingReads[path]!.complete(files[path]!);

  void failRead(String path, Object error) => _pendingReads[path]!.completeError(error);

  void _notifyReadWaiters() {
    _readWaiters.removeWhere((waiter) {
      if (startedPaths.length < waiter.count) return false;
      waiter.completer.complete();
      return true;
    });
  }
}
