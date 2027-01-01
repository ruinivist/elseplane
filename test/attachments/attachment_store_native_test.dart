@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachment_store_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const key = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
  final bytes = Uint8List.fromList([1, 2, 3]);
  late Directory sandbox;
  late Directory root;
  late FileAttachmentStore store;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('attachment-store-');
    root = Directory(p.join(sandbox.path, 'media'));
    store = FileAttachmentStore(root);
  });

  tearDown(() => sandbox.delete(recursive: true));

  File file(String path) => File(p.join(root.path, path));

  Future<void> rejectsAll(String path, Matcher error) async {
    await expectLater(store.readIfExists(path), throwsA(error));
    await expectLater(store.write(path, bytes), throwsA(error));
  }

  test('pictures and PDFs survive replacement and reopening', () async {
    final pdf = key.replaceFirst('.png', '.pdf');
    await store.write(key, bytes);
    await store.write(pdf, Uint8List.fromList([5]));
    await store.write(key, Uint8List.fromList([4]));
    expect(await file(key).parent.list().map((entry) => entry.path).toSet(), {file(key).path, file(pdf).path});
    final reopened = FileAttachmentStore(root);
    expect(await reopened.readIfExists(key), [4]);
    expect(await reopened.readIfExists(pdf), [5]);
  });

  test('reading a missing file never creates directories', () async {
    expect(await store.readIfExists(key), isNull);
    expect(root.existsSync(), isFalse);
  });

  test('accepts only references, before storage access', () async {
    for (final path in ['', '/$key', '../$key', 'Notes/$key', 'C:/$key', '${key}x']) {
      await rejectsAll(path, isA<FormatException>());
    }
    expect(root.existsSync(), isFalse);
  });

  test('enforces the inclusive byte limit before creation, replacement and reading', () async {
    final oversized = Uint8List(attachmentMaximumBytes + 1);
    await expectLater(store.write(key, oversized), throwsFormatException);
    expect(root.existsSync(), isFalse);
    await store.write(key, Uint8List(attachmentMaximumBytes));
    await expectLater(store.write(key, oversized), throwsFormatException);
    expect(await store.readIfExists(key), hasLength(attachmentMaximumBytes));
    await file(key).writeAsBytes(oversized);
    await expectLater(store.readIfExists(key), throwsFormatException);
  });

  for (final component in ['', 'attachments', key]) {
    test('rejects live and dangling links at media/$component', () async {
      final link = Link(p.join(root.path, component));
      await link.parent.create(recursive: true);
      final target = p.join(sandbox.path, 'outside');
      await link.create(target);
      await rejectsAll(key, isA<FileSystemException>());
      if (component == key) {
        await File(target).writeAsBytes([9]);
      } else {
        await Directory(target).create();
      }
      await rejectsAll(key, isA<FileSystemException>());
      expect(await link.target(), target);
      if (component == key) {
        expect(await File(target).readAsBytes(), [9]);
      } else {
        expect(await Directory(target).list().isEmpty, isTrue);
      }
    });
  }

  test('rejects a file parent and leaves a directory leaf and contents intact', () async {
    await root.create();
    await file('attachments').writeAsBytes(bytes);
    await rejectsAll(key, isA<FileSystemException>());
    await file('attachments').delete();
    final child = await file('$key/child').create(recursive: true);
    await rejectsAll(key, isA<FileSystemException>());
    expect(child.existsSync(), isTrue);
  });

  test('permission failures are not absence and failed replacement preserves bytes', () async {
    await store.write(key, bytes);
    final parent = file(key).parent;
    Future<void> chmod(String mode) async {
      final result = await Process.run('chmod', [mode, parent.path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    await chmod('000');
    try {
      if (file(key).existsSync()) {
        markTestSkipped('Process bypasses directory permissions');
        return;
      }
      await expectLater(store.readIfExists(key), throwsA(isA<PathAccessException>()));
      await chmod('500');
      await expectLater(store.write(key, Uint8List(0)), throwsA(isA<PathAccessException>()));
    } finally {
      await chmod('700');
    }
    expect(await store.readIfExists(key), bytes);
    expect(await parent.list().length, 1);
  });
}
