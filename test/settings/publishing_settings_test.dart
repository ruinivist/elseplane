// Verifies the publishing controls that guard files changed outside Elseplane.
// Runs the real publisher against temporary folders and a local bare remote.
@TestOn('linux')
library;

import 'dart:io';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/publishing/publisher_native.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';
import '../support/git_fixture.dart';
import '../support/pump_until.dart';

void main() {
  late Directory temp;
  late String root;
  late String remote;
  late LibraryController library;
  late NativePublisher publisher;

  File mirrored(String name) => File('$root/Elseplane/$name');

  Map<String, String> savedFiles() => {
    for (final name in ['Edited.canvas.json', 'Removed.canvas.json']) name: mirrored(name).readAsStringSync(),
  };

  Future<void> open(WidgetTester tester, {bool git = false}) async {
    if (git) createGitRepository(root, remote);
    await tester.runAsync(() async {
      await library.load();
      publisher = NativePublisher(
        supportPath: (Directory('${temp.path}/private')..createSync()).path,
        library: library,
        attachments: Attachments(TestAttachmentStore()),
        beginTransfer: () => true,
        endTransfer: () {},
        resumeInput: () {},
        report: (_) {},
      );
      addTearDown(publisher.dispose);
      await publisher.ready;
      await publisher.configure(root, useGit: git, confirm: (_, _) async => true);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight),
        home: Scaffold(body: SingleChildScrollView(child: publisher.settings)),
      ),
    );
    expect(find.text('Up to date'), findsOneWidget);
  }

  Future<void> changeOutsideElseplane(WidgetTester tester) async {
    mirrored('Edited.canvas.json').writeAsStringSync('edited elsewhere');
    mirrored('Removed.canvas.json').deleteSync();
    mirrored('notes.txt').writeAsStringSync('added elsewhere');
    await tester.runAsync(publisher.retry);
    await tester.pumpAndSettle();
    expect(find.text('Needs attention'), findsOneWidget);
  }

  void expectExternalFiles() {
    expect(mirrored('Edited.canvas.json').readAsStringSync(), 'edited elsewhere');
    expect(mirrored('Removed.canvas.json').existsSync(), isFalse);
    expect(mirrored('notes.txt').readAsStringSync(), 'added elsewhere');
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('publishing-settings-');
    root = (Directory('${temp.path}/output')..createSync()).path;
    remote = '${temp.path}/remote.git';
    library = LibraryController(
      store: TestLibraryStore.withLibrary(
        CanvasLibrary(
          currentId: 'edited',
          files: [
            CanvasFile(id: 'edited', name: 'Edited', document: CanvasLibrary.emptyDocument),
            CanvasFile(id: 'removed', name: 'Removed', document: CanvasLibrary.emptyDocument),
          ],
        ),
      ),
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
  });
  tearDown(() {
    library.dispose();
    temp.deleteSync(recursive: true);
  });

  final overwrite = find.widgetWithText(TextButton, 'Overwrite mirror');
  final dialog = find.byType(SurfaceConfirmationDialog);
  Finder inDialog(Finder finder) => find.descendant(of: dialog, matching: finder);

  testWidgets('Overwrite mirror lists every affected file and rebuilds only after confirmation', (tester) async {
    await open(tester);
    final saved = savedFiles();
    await changeOutsideElseplane(tester);
    const affected = 'Replace: Edited.canvas.json\nRestore: Removed.canvas.json\nDelete: notes.txt';
    expect(find.text(affected), findsOneWidget);

    await tester.tap(overwrite);
    await tester.pumpAndSettle();
    expect(inDialog(find.textContaining(affected)), findsOneWidget);
    expect(inDialog(find.textContaining('$root/Elseplane')), findsOneWidget);
    await tester.tap(inDialog(find.text('Cancel')));
    await tester.pumpAndSettle();
    expectExternalFiles();
    expect(publisher.paused, isTrue);

    await tester.tap(overwrite);
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.widgetWithText(FilledButton, 'Overwrite mirror')));
    await pumpUntilBusySafe(tester, () => find.text('Up to date').evaluate().isNotEmpty, 'a rebuilt mirror');
    expect(savedFiles(), saved);
    expect(mirrored('notes.txt').existsSync(), isFalse);
    await tester.pumpAndSettle();
    expect(overwrite, findsNothing);
  });

  testWidgets('Not now keeps external files and leaves publishing paused until Retry succeeds', (tester) async {
    await open(tester, git: true);
    final saved = savedFiles();
    final commit = find.widgetWithText(FilledButton, 'Commit & Push');
    expect(tester.widget<FilledButton>(commit).onPressed, isNotNull);
    await changeOutsideElseplane(tester);
    expect(tester.widget<FilledButton>(commit).onPressed, isNull);

    await tester.tap(find.widgetWithText(TextButton, 'Not now'));
    await tester.pumpAndSettle();
    expect(overwrite, findsNothing);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(tester.widget<FilledButton>(commit).onPressed, isNull);
    await tester.runAsync(() => library.create(const CanvasFile(id: 'later', name: 'Later')));
    await tester.pumpAndSettle();
    expectExternalFiles();
    expect(Directory('$root/Elseplane/Later').existsSync(), isFalse);

    saved.forEach((name, contents) => mirrored(name).writeAsStringSync(contents));
    mirrored('notes.txt').deleteSync();
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await pumpUntilBusySafe(tester, () => find.text('Up to date').evaluate().isNotEmpty, 'a reconciled mirror');
    expect(Directory('$root/Elseplane/Later').existsSync(), isTrue);
    expect(tester.widget<FilledButton>(commit).onPressed, isNotNull);
  });

  testWidgets('Retry push publishes the same local commit after a rejected push', (tester) async {
    await open(tester, git: true);
    final hook = writeExecutable('$remote/hooks/pre-receive', 'exit 1');
    final before = runGit(remote, ['rev-parse', 'main']);
    await tester.tap(find.widgetWithText(FilledButton, 'Commit & Push'));
    await pumpUntilBusySafe(tester, () => dialog.evaluate().isNotEmpty, 'the publishing preview');
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.widgetWithText(FilledButton, 'Commit & Push')));
    final retry = find.widgetWithText(FilledButton, 'Retry push');
    await pumpUntilBusySafe(tester, () => retry.evaluate().isNotEmpty, 'the rejected push');

    final commit = runGit(root, ['rev-parse', 'HEAD']);
    expect(commit, isNot(before));
    expect(find.text('Push not confirmed for $commit'), findsOneWidget);
    expect(find.textContaining('Git rejected the push'), findsOneWidget);
    expect(runGit(remote, ['rev-parse', 'main']), before);

    hook.deleteSync();
    await tester.tap(retry);
    await pumpUntilBusySafe(tester, () => find.text('Pushed $commit.').evaluate().isNotEmpty, 'the retried push');
    expect(runGit(remote, ['rev-parse', 'main']), commit);
    expect(runGit(root, ['rev-parse', 'HEAD']), commit);
    expect(retry, findsNothing);
    expect(find.widgetWithText(FilledButton, 'Commit & Push'), findsOneWidget);
  });
}
