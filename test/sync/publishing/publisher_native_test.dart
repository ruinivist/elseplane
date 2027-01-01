@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;

import 'package:elseplane/app/app.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/sync/publishing/publisher_native.dart';
import 'package:elseplane/sync/publishing/publishing_settings_native.dart';
import 'package:elseplane/sync/publishing/publishing_setup_native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../support/git_fixture.dart';
import '../../support/library_fixtures.dart';
import '../../support/test_services.dart';

class _Images extends TestAttachmentStore {
  final reading = Completer<void>();
  Completer<void>? gate;

  @override
  Future<Uint8List?> readIfExists(String path) async {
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
  late Attachments attachments;
  late TestCanvasStore store;
  late List<String> errors;

  Future<void> start() async {
    publisher = NativePublisher(
      supportPath: support,
      library: library,
      attachments: attachments,
      report: errors.add,
      finishFirst: <T>(_, action) => action(),
    );
    await publisher.start();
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
    attachments = Attachments(images);
    errors = [];
    store = TestCanvasStore();
    library = LibraryController(
      store: store,
      attachments: attachments,
      files: TestProjectFiles(),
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
    await library.create(testFolder('folder', 'Projects').entry);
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

  test('selection does not refresh; a failed import leaves the mirrored picture and canvases alone', () async {
    const key = 'attachments/00000000-0000-4000-8000-000000000001.png';
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [MediaElementData(id: 'image', position: Offset.zero, width: 120, url: key)],
    );
    await images.write(key, Uint8List.fromList([1]));
    final first = library.library.currentId;
    await createCanvas(library, 'map', 'Map', document: document);
    final gate = images.gate = Completer<void>();
    final enabling = enable();
    await images.reading.future;
    await library.openCanvas(first);
    gate.complete();
    await enabling;
    await _until(publisher, () => !publisher.busy);
    expect(images.reads, hasLength(2), reason: 'One preparation and one write, even with selection during capture.');
    var notifications = 0;
    publisher.addListener(() => notifications++);
    await library.openCanvas('map');
    expect(notifications, 0);
    final file = File('$root/Elseplane/Map.canvas.json');
    final saved = file.readAsStringSync();
    final importing = importCanvases(
      library,
      testTransferImport(
        canvases: {'Map.canvas.json': document, 'New.canvas.json': document},
        attachments: {
          key: Uint8List.fromList([2]),
        },
      ),
      meanwhile: () async => store.failSaves = true,
    );
    await expectLater(importing, throwsStateError);
    await _until(publisher, () => !publisher.busy);
    expect(File('$root/Elseplane/$key').readAsBytesSync(), [1]);
    expect(file.readAsStringSync(), saved);
    expect(File('$root/Elseplane/New.canvas.json').existsSync(), isFalse);
    expect(errors, isEmpty);
  });

  test('a missing picture is mirrored once it is stored', () async {
    const key = 'attachments/00000000-0000-4000-8000-000000000001.png';
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [MediaElementData(id: 'image', position: Offset.zero, width: 120, url: key)],
    );
    await createCanvas(library, 'map', 'Map', document: document);
    await enable();
    final file = File('$root/Elseplane/$key');
    expect(file.existsSync(), isFalse);
    await attachments.adopt(key, Uint8List.fromList([1]));
    await _until(publisher, () => !publisher.busy && file.existsSync());
    expect(file.readAsBytesSync(), [1]);
    expect(errors, isEmpty);
  });

  String git(List<String> args) => runGit(root, args);

  Future<String> setupGit() async {
    final remote = '${temp.path}/remote.git';
    createGitRepository(root, remote);
    await enable(git: true);
    return remote;
  }

  test('a hook-modified commit cannot be published after restart or as outgoing history', () async {
    final remote = await setupGit();
    final before = git(['rev-parse', 'HEAD']);
    final hook = writeExecutable(
      '$root/.git/hooks/pre-commit',
      'cp "$support/publishing.json" "$support/interrupted"\necho extra > outside\ngit add outside',
    );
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
    final hook = writeExecutable('$remote/hooks/pre-receive', 'exit 1');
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

  test('mirrors newer saves during a push, and retries the exact commit after a restart', () async {
    final remote = await setupGit();
    final hook = writeExecutable('$remote/hooks/pre-receive', 'exit 1');
    final publishing = publisher.publish((preview) async {
      expect(preview.changes.join(), contains('Untitled'));
      return 'Publish library';
    });
    await _until(publisher, () => publisher.pushing);
    await library.create(testFolder('notes', 'Notes').entry);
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

  test('a commit that Git finished after the app closed is offered for pushing', () async {
    final remote = await setupGit();
    writeExecutable('$root/.git/hooks/pre-commit', 'cp "$support/publishing.json" "$support/interrupted"');
    final reject = writeExecutable('$remote/hooks/pre-receive', 'exit 1');
    await publisher.publish((_) async => 'Publish library');
    final commit = git(['rev-parse', 'HEAD']);
    publisher.dispose();
    File('$support/interrupted').copySync('$support/publishing.json');
    reject.deleteSync();
    await start();
    expect(publisher.pending, isNull);
    await publisher.publish((preview) async {
      expect(preview.changes, isEmpty);
      expect(preview.outgoing, isTrue);
      return 'Push';
    });
    expect(git(['--git-dir=$remote', 'rev-parse', 'main']), commit);
  });

  testWidgets('closing waits for a running commit and says so, but not for the push', (tester) async {
    late NativePublisher running;
    await tester.runAsync(() async {
      final remote = await setupGit();
      publisher.dispose();
      String waitFor(String go) => 'touch "$support/started"\nwhile [ ! -e "$support/$go" ]; do sleep 0.05; done';
      writeExecutable('$root/.git/hooks/pre-commit', waitFor('commit'));
      writeExecutable('$remote/hooks/pre-receive', waitFor('push'));
      await tester.pumpWidget(
        ElseplaneApp(
          services: testServices(
            library: store,
            attachments: images,
            createSync: (host) {
              final sync = nativePublishing(support)(host);
              running = (sync.settings as PublishingSettings).publisher;
              return sync;
            },
          ),
        ),
      );
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump();
        await Future<void>.delayed(Duration.zero);
      }
      await _until(running, () => running.available);
      final publishing = running.publish((_) async => 'Publish library');
      while (running.busy && !File('$support/started').existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      tester.element(find.byType(CanvasPage)).read<EditorSession>().setBackground(CanvasBackgroundKind.plain);
      expect(await tester.binding.handleRequestAppExit(), AppExitResponse.cancel);
      await tester.pump();
      expect(find.text('Git is still committing your canvases. Try again when it is done.'), findsOneWidget);

      File('$support/commit').createSync();
      await _until(running, () => running.pushing);
      expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
      expect(running.pushing, isTrue);
      expect(store.document().background, CanvasBackgroundKind.plain);
      File('$support/push').createSync();
      await publishing;
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(start);
  });

  testWidgets('Linux Settings exposes publishing without a title action', (tester) async {
    await tester.pumpWidget(
      ElseplaneApp(
        services: testServices(attachments: images, createSync: nativePublishing(support)),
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
