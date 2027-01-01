import 'package:elseplane/attachments/media_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_clipboard/super_clipboard.dart';

import '../canvas/elements/media/media_element_fixtures.dart';
import '../canvas/test_helpers.dart';

void main() {
  test('readCanvasClipboard prefers image over PDF and skips PDF when disabled', () async {
    final requested = <FileFormat>[];
    final pdf = (bytes: samplePdf(), extension: 'pdf', name: 'doc.pdf');
    final image = (bytes: onePixelPngBytes, extension: 'png', name: 'pic.png');
    final withBoth = _FakeClipboardReader(
      files: {Formats.pdf: pdf, Formats.png: image},
      text: 'hello',
      onReadFile: requested.add,
    );
    final snapshot = await readCanvasClipboard(withBoth, pdf: true);
    expect(snapshot.file, image);
    expect(snapshot.text, 'hello');
    expect(requested, [Formats.png]);

    requested.clear();
    final pdfAndText = _FakeClipboardReader(
      files: {Formats.pdf: pdf},
      text: 'keep me',
      failPdf: true,
      onReadFile: requested.add,
    );
    final textOnly = await readCanvasClipboard(pdfAndText, pdf: false);
    expect(textOnly, (text: 'keep me', file: null));
    expect(requested, isEmpty);

    requested.clear();
    final pdfOnly = _FakeClipboardReader(
      files: {Formats.pdf: pdf},
      text: 'ignored',
      onReadFile: requested.add,
    );
    final pastedPdf = await readCanvasClipboard(pdfOnly, pdf: true);
    expect(pastedPdf.file, pdf);
    expect(requested, [Formats.pdf]);
  });
}

// ---------- Test helpers ----------

class _FakeClipboardReader extends Fake implements ClipboardReader {
  _FakeClipboardReader({required this.files, this.text, this.failPdf = false, this.onReadFile});

  final Map<FileFormat, MediaFile> files;
  final String? text;
  final bool failPdf;
  final ValueChanged<FileFormat>? onReadFile;

  @override
  List<DataFormat> getFormats(List<DataFormat> formats) => [
    for (final format in files.keys)
      if (formats.contains(format)) format,
  ];

  @override
  ReadProgress? getFile(
    FileFormat? format,
    void Function(DataReaderFile) onFile, {
    ValueChanged<Object>? onError,
    bool allowVirtualFiles = true,
    bool synthesizeFilesFromURIs = true,
  }) {
    onReadFile?.call(format!);
    if (failPdf && format == Formats.pdf) {
      onError?.call(const FormatException('File exceeds 40 MB'));
    } else {
      onFile(_FakeDataReaderFile(files[format]!));
    }
    return _FakeReadProgress();
  }

  @override
  bool canProvide(DataFormat format) => format == Formats.plainText && text != null;

  @override
  Future<T?> readValue<T extends Object>(ValueFormat<T> format) async =>
      identical(format, Formats.plainText) ? text as T? : null;
}

class _FakeReadProgress extends Fake implements ReadProgress;

class _FakeDataReaderFile extends Fake implements DataReaderFile {
  _FakeDataReaderFile(this.file);

  final MediaFile file;

  @override
  int? get fileSize => file.bytes.length;

  @override
  String? get fileName => file.name;

  @override
  Future<Uint8List> readAll() async => file.bytes;
}
