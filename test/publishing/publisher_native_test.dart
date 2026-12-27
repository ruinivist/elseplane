@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:elseplane/app/app.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/publishing/publisher_native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../canvas/test_helpers.dart';

class _Store extends TestLibraryStore {
  bool fail = false;

  @override
  Future<void> save(CanvasLibrary next, {required CanvasLibrary? previous}) async {
    if (fail) throw StateError('Metadata unavailable');
    await super.save(next, previous: previous);
  }
}

class _Images extends TestAttachmentStore {
  final reading = Completer<void>();
  Completer<void>? gate;
  int reads = 0;

  @override
  Future<Uint8List?> readIfExists(String path) async {
    reads++;
    if (!reading.isCompleted) reading.complete();
    await gate?.future;
    return await super.readIfExists(path);
  }
}

Future<void> _until(NativePublisher publisher, bool Function() done) async {
  if (done()) return;
  final completed = Completer<void>();
  void check() {
    if (!completed.isCompleted && done()) completed.complete();
  }

  publisher.addListener(check);
  try {
    await completed.future.timeout(const Duration(seconds: 15));
  } finally {
    publisher.removeListener(check);
  }
}

void main() {
  late Directory temp;
  late String support;
  late String root;
  late LibraryController library;
  late NativePublisher publisher;
  late _Images images;
  late _Store store;
  late List<String> errors;
  late bool interlocked;

  Future<void> start() async {
    publisher = NativePublisher(
      supportPath: support,
      library: library,
      attachments: images,
      beginTransfer: () => interlocked = true,
      endTransfer: () => interlocked = false,
      resumeInput: () {},
      report: errors.add,
    );
    await publisher.ready;
  }

  Future<void> enable({bool git = false}) async {
    await publisher.configure(root, useGit: git, confirm: (_, _) async => true);
    expect(errors, isEmpty);
    expect(publisher.output, '$root/Elseplane');
  }

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('publisher-');
    support = temp.createTempSync('private-').path;
    root = temp.createTempSync('output-').path;
    images = _Images();
    errors = [];
    interlocked = false;
    store = _Store();
    library = LibraryController(
      store: store,
      attachments: images,
      files: TestProjectFiles(),
      onAttachmentPathsChanged: (paths) => publisher.attachmentsChanged(paths),
    );
    await library.load();
    await start();
  });
  tearDown(() {
    publisher.dispose();
    library.dispose();
    temp.deleteSync(recursive: true);
  });

  test('cancel leaves no output; restart, pause, confirm overwrite and disable', () async {
    await publisher.configure(root, useGit: false, confirm: (_, _) async => false);
    expect(Directory('$root/Elseplane').existsSync(), isFalse);
    await enable();
    final file = File('$root/Elseplane/Untitled.canvas.json');
    final saved = file.readAsStringSync();
    publisher.dispose();
    file.writeAsStringSync('external');
    await start();
    expect(publisher.paused, isTrue);
    expect(publisher.conflict!.paths.join(), contains('Untitled'));
    await library.create(const CanvasFile(id: 'folder', name: 'Projects'));
    expect(errors, hasLength(1));
    expect(file.readAsStringSync(), 'external');
    await publisher.retry(overwrite: publisher.conflict);
    expect(file.readAsStringSync(), 'external', reason: 'The desired tree changed; ask again.');
    await publisher.retry(overwrite: publisher.conflict);
    expect(file.readAsStringSync(), saved);
    expect(Directory('$root/Elseplane/Projects').existsSync(), isTrue);
    await publisher.configure(null, useGit: false, confirm: (_, _) async => true);
    await library.rename('folder', 'Renamed');
    expect(publisher.root, isNull);
    expect(Directory('$root/Elseplane/Projects').existsSync(), isTrue);
  });

  test('selection does not refresh; failed metadata publishes only stored image bytes', () async {
    const key = 'attachments/00000000-0000-4000-8000-000000000001.png';
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [MediaElementData(id: 'image', position: Offset.zero, width: 120, url: key)],
    );
    await images.write(key, Uint8List.fromList([1]));
    final first = library.library.currentId;
    await library.create(CanvasFile(id: 'map', name: 'Map', document: document));
    final gate = images.gate = Completer<void>();
    final enabling = enable();
    await images.reading.future;
    await library.select(first);
    await library.flush();
    gate.complete();
    await enabling;
    await _until(publisher, () => !publisher.busy);
    expect(images.reads, 2, reason: 'One preparation and one write, even with selection during capture.');
    var notifications = 0;
    publisher.addListener(() => notifications++);
    await library.select('map');
    expect(notifications, 0);
    final file = File('$root/Elseplane/Map.canvas.json');
    final saved = file.readAsStringSync();
    final merge = await library.previewTransferImport(
      TransferImport(
        canvases: {'Map.canvas.json': document, 'New.canvas.json': document},
        attachments: {
          key: Uint8List.fromList([2]),
        },
        directories: {},
        skippedCanvases: [],
      ),
    );
    store.fail = true;
    final result = await library.importTransfer(merge, confirmedOverwritePaths: merge.overwritePaths);
    expect(result.failure, isNotNull);
    await _until(publisher, () => !publisher.busy);
    expect(File('$root/Elseplane/$key').readAsBytesSync(), [2]);
    expect(file.readAsStringSync(), saved);
    expect(File('$root/Elseplane/New.canvas.json').existsSync(), isFalse);
    expect(errors, isEmpty);
  });

  String git(List<String> args) {
    final result = Process.runSync('git', args, workingDirectory: root);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return (result.stdout as String).trim();
  }

  Future<String> setupGit() async {
    final remote = '${temp.path}/remote.git';
    git(['init', '--bare', '-b', 'main', remote]);
    git(['init', '-b', 'main']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.hooksPath', '$root/.git/hooks']);
    git(['commit', '--allow-empty', '-m', 'init']);
    git(['remote', 'add', 'origin', remote]);
    git(['push', '-u', 'origin', 'main']);
    await enable(git: true);
    return remote;
  }

  test('a hook-modified commit cannot be published after restart or as outgoing history', () async {
    final remote = await setupGit();
    final before = git(['rev-parse', 'HEAD']);
    final hook = File('$root/.git/hooks/pre-commit')
      ..writeAsStringSync(
        '#!/bin/sh\ncp "$support/publishing.json" "$support/interrupted"\necho extra > outside\ngit add outside\n',
      );
    Process.runSync('chmod', ['+x', hook.path]);
    await publisher.publish((_) async => 'Test');
    expect(publisher.message, contains('differs from the preview'));
    final rejected = git(['rev-parse', 'HEAD']);
    publisher.dispose();
    File('$support/interrupted').copySync('$support/publishing.json');
    await start();
    await publisher.publish((_) async => 'Should be blocked');
    expect(publisher.message, contains('Unverified commit'));
    git(['reset', '--mixed', before]);
    await publisher.publish((_) async => 'Second rejection');
    expect(publisher.message, contains('differs from the preview'));
    expect(git(['rev-parse', 'HEAD']), isNot(rejected));
    git(['reset', '--mixed', rejected]);
    hook.deleteSync();
    for (final more in [false, true]) {
      if (more) git(['commit', '--allow-empty', '-m', 'later']);
      await publisher.publish((_) async => 'Do not push');
      expect(publisher.message, contains('Unverified commit'));
      expect(git(['--git-dir=$remote', 'rev-parse', 'main']), before);
    }
  });

  test('replacing a checkout during confirmation stops before staging', () async {
    await setupGit();
    final head = git(['rev-parse', 'HEAD']);
    await publisher.publish((_) async {
      Directory(root).renameSync('$root-old');
      expect(Process.runSync('cp', ['-a', '$root-old', root]).exitCode, 0);
      return 'Wrong checkout';
    });
    expect(publisher.message, contains('replaced'));
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['diff', '--cached', '--name-only']), isEmpty);
    expect(publisher.pending, isNull);
  });

  test('push-only confirmation rechecks unrelated staging and external edits', () async {
    final remote = await setupGit();
    final before = git(['rev-parse', 'HEAD']);
    git(['add', 'Elseplane']);
    git(['commit', '-m', 'manual']);
    for (final stage in [true, false]) {
      await publisher.publish((preview) async {
        expect(preview.changes, isEmpty);
        if (stage) {
          File('$root/outside').writeAsStringSync('extra');
          git(['add', 'outside']);
        } else {
          File('$root/Elseplane/Untitled.canvas.json').writeAsStringSync('edited');
        }
        return 'Push';
      });
      expect(publisher.pending, isNull);
      expect(git(['--git-dir=$remote', 'rev-parse', 'main']), before);
      if (stage) git(['restore', '--staged', 'outside']);
    }
  });

  test('retry checks checkout identity and can be cleared without changing history', () async {
    final remote = await setupGit();
    final hook = File('$remote/hooks/pre-receive')..writeAsStringSync('#!/bin/sh\nexit 1\n');
    Process.runSync('chmod', ['+x', hook.path]);
    await publisher.publish((_) async => 'library');
    final oid = publisher.pending!;
    hook.deleteSync();
    Directory(root).renameSync('$root-old');
    Directory(root).createSync();
    await publisher.retryPush();
    expect(publisher.paused, isTrue);
    expect(publisher.pending, oid);
    Directory(root).deleteSync();
    Directory('$root-old').renameSync(root);
    await publisher.retry();
    git(['commit', '--allow-empty', '-m', 'reconciled']);
    await publisher.retryPush();
    expect(publisher.message, contains('HEAD changed'));
    final head = git(['rev-parse', 'HEAD']);
    await publisher.forgetPush(oid);
    expect(publisher.pending, isNull);
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['--git-dir=$remote', 'rev-parse', 'main']), isNot(oid));
  });

  test('release workspace before push, mirror newer saves, restart and retry exact commit', () async {
    final remote = await setupGit();
    final hook = File('$remote/hooks/pre-receive')..writeAsStringSync('#!/bin/sh\nexit 1\n');
    Process.runSync('chmod', ['+x', hook.path]);
    final publishing = publisher.publish((preview) async {
      expect(preview.changes.join(), contains('Untitled'));
      return 'Publish library';
    });
    await _until(publisher, () => publisher.pushing);
    expect(interlocked, isFalse);
    await library.create(const CanvasFile(id: 'notes', name: 'Notes'));
    await _until(publisher, () => !publisher.busy);
    expect(Directory('$root/Elseplane/Notes').existsSync(), isTrue);
    await publishing;
    final oid = git(['rev-parse', 'HEAD']);
    expect(publisher.pending, oid);
    publisher.dispose();
    hook.deleteSync();
    await start();
    expect(publisher.pending, oid);
    final foreign = File('$root/Elseplane/external')..writeAsStringSync('manual');
    await publisher.retryPush();
    expect(publisher.paused, isTrue);
    expect(publisher.pending, oid);
    foreign.deleteSync();
    await publisher.retry();
    await publisher.retryPush();
    expect(publisher.pending, isNull, reason: publisher.message);
    expect(git(['--git-dir=$remote', 'rev-parse', 'main']), oid);
    expect(git(['rev-list', '--count', 'HEAD']), '2');
  });

  testWidgets('Linux Settings exposes publishing without a title action', (tester) async {
    await tester.pumpWidget(
      ElseplaneApp(
        libraryStore: TestLibraryStore(),
        attachmentStore: images,
        publisher: nativePublisher(support),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).onTitleAction, isNull);
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(find.text('Git repository'), findsOneWidget);
    expect(find.text('Folder'), findsOneWidget);
    expect(find.text('Commit & Push'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
