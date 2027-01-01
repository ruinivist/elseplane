@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:elseplane/sync/publishing/mirror_native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/error_matchers.dart';

void main() {
  late Directory sandbox;
  late String root;
  late String output;
  late Mirror mirror;
  late String identity;
  late Map<String, dynamic> state;
  late Map<String, String> source;
  late Set<String> directories;
  late int reads;
  late int saves;
  int? fail;
  void Function()? duringRead;
  Future<void> refresh([MirrorConflict? overwrite]) => mirror.refresh(
    identity: identity,
    state: state,
    save: () async {
      if (++saves == fail) throw const FileSystemException();
    },
    files: source.map((key, value) => MapEntry(key, sha256.convert(utf8.encode(value)).toString())),
    directories: directories,
    read: (name) async {
      reads++;
      duringRead?.call();
      return Uint8List.fromList(utf8.encode(source[name]!));
    },
    overwrite: overwrite,
  );
  Future<MirrorConflict> preview() async {
    try {
      await refresh();
    } on MirrorConflict catch (e) {
      return e;
    }
    throw StateError('Expected conflict');
  }

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('mirror');
    root = (Directory('${sandbox.path}/chosen')..createSync()).path;
    output = '$root/Elseplane';
    mirror = Mirror(root, '${sandbox.path}/private');
    identity = await mirror.validate();
    state = {};
    source = {'a': 'one'};
    directories = {};
    reads = saves = 0;
    fail = null;
    duringRead = null;
  });
  tearDown(() => sandbox.delete(recursive: true));
  test('validation is read only and never adopts existing files', () async {
    expect(Directory(output).existsSync(), isFalse);
    await expectLater(Mirror(root, '$root/data').validate(), failsWith('separate from private app data'));
    File('$output/a')
      ..createSync(recursive: true)
      ..writeAsStringSync('one');
    await expectLater(mirror.validate(), failsWith('Choose an empty Elseplane folder'));
    await expectLater(refresh(), failsWith('Choose an empty Elseplane folder'));
    expect(state, isEmpty);
  });
  test('skips unchanged bytes, moves nested files and keeps deletion evidence', () async {
    directories = {'folder', 'folder/empty'};
    source['folder/b'] = 'image';
    await refresh();
    await refresh();
    expect(reads, 2);
    expect(Directory('$output/folder/empty').existsSync(), isTrue);
    directories = {};
    source = {'moved': 'image'};
    await refresh();
    await refresh();
    expect(Directory('$output/folder').existsSync(), isFalse);
    expect(mirrorFiles(state).keys, ['moved']);
    expect(mirrorDeletions(state), {'a', 'folder/b'});
    clearMirrorDeletions(state);
    expect(mirrorDeletions(state), isEmpty);
  });
  test('confirmation binds added, missing and edited files and intended bytes', () async {
    await refresh();
    final a = File('$output/a')..deleteSync();
    final b = File('$output/b')..writeAsStringSync('other');
    final first = await preview();
    expect(first.paths, ['a', 'b']);
    expect(a.existsSync(), isFalse);
    b.writeAsStringSync('changed');
    await expectLater(refresh(first), throwsA(isA<MirrorConflict>()));
    final second = await preview();
    source['a'] = 'new';
    await expectLater(refresh(second), throwsA(isA<MirrorConflict>()));
    expect(b.readAsStringSync(), 'changed');
    await refresh(await preview());
    expect(a.readAsStringSync(), 'new');
    expect(b.existsSync(), isFalse);
  });
  test('journal survives failed final save and rejects third states', () async {
    fail = 1;
    await expectLater(refresh(), failsWith('Cannot save private publishing records'));
    expect(state, isEmpty);
    expect(reads, 0);
    fail = 3;
    await expectLater(refresh(), failsWith('Cannot save private publishing records'));
    expect(mirrorFiles(state), isEmpty);
    state = jsonDecode(jsonEncode(state)) as Map<String, dynamic>;
    final a = File('$output/a')..writeAsStringSync('outside');
    expect((await preview()).paths, ['a']);
    a.writeAsStringSync('one');
    await refresh();
    expect(reads, 1);
    expect(mirrorFiles(state).keys, ['a']);
  });
  test('rejects unsafe paths, links and replaced destinations', () async {
    await refresh();
    source = {'../bad': 'bad'};
    await expectLater(refresh(), failsWith('Invalid mirror path'));
    source = {};
    final link = Link('$output/link')..createSync(sandbox.path);
    await expectLater(refresh(), failsWith('Unsafe mirror entry'));
    link.deleteSync();
    Directory(output).renameSync('$root/old');
    await expectLater(refresh(), failsWith('Missing or unsafe publishing directory'));
    Directory(output).createSync();
    await expectLater(refresh(), failsWith('Mirror directory was replaced'));
    expect(File('$root/old/a').readAsStringSync(), 'one');
  });
  test('a late addition survives installation and the temporary sibling is recovered', () async {
    final target = File('$output/a');
    duringRead = () => target.writeAsStringSync('late');
    await expectLater(refresh(), failsWith('Mirror changed: a'));
    expect(target.readAsStringSync(), 'late');
    duringRead = null;
    final conflict = await preview();
    expect(conflict.paths, ['a']);
    await refresh(conflict);
    expect(target.readAsStringSync(), 'one');
    expect(Directory(output).listSync(), hasLength(1));
  });
  test('an interrupted overwrite needs a fresh confirmation', () async {
    await refresh();
    final target = File('$output/a')..writeAsStringSync('other');
    final conflict = await preview();
    duringRead = () => throw const FileSystemException();
    await expectLater(refresh(conflict), failsWith('Cannot access'));
    duringRead = null;
    await expectLater(refresh(conflict), throwsA(isA<MirrorConflict>()));
    expect(target.readAsStringSync(), 'other');
    await refresh(await preview());
    expect(target.readAsStringSync(), 'one');
  });
}
