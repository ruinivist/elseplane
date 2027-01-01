import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/app/workspace.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/library_store_codec.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';
import '../support/pump_until.dart';

const _head = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _tree = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _documentBlob = 'cccccccccccccccccccccccccccccccccccccccc';
const _nextTree = 'dddddddddddddddddddddddddddddddddddddddd';
const _nextCommit = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
const _imagePath = 'attachments/00000000-0000-4000-8000-000000000000.png';
const _destination = GitHubDestination(
  accountId: 7,
  repositoryId: 13,
  owner: 'owner',
  repository: 'repo',
  branch: 'main',
);

void main() {
  for (final (visibility, private, branch, connected) in [
    ('public', false, 'main', true),
    ('private', true, 'main', true),
    ('internal', false, 'main', true),
    (null, false, 'main', true),
    ('public', false, 'next', true),
    ('public', false, 'main', false),
  ]) {
    testWidgets('author Copy link: $visibility, branch $branch, connected $connected', (tester) async {
      final document = _document('saved');
      final store = TestLibraryStore.withLibrary(
        CanvasLibrary(
          files: [
            CanvasFile(id: 'local', name: 'Unpublished', document: document),
            CanvasFile(
              id: 'published',
              name: 'Renamed locally',
              document: document,
              githubBaseline: GitHubBaseline.capture(_destination, 'Guides/Published.canvas.json', document, {}),
            ),
          ],
          currentId: 'local',
          githubDestination: _destination,
        ),
      );
      final requests = <String>[];
      final copied = <String>[];
      final api = connected
          ? _commitApi(
              requests: requests,
              repositories: [
                {
                  ..._repositoryJson(defaultBranch: branch),
                  'private': private,
                  'visibility': ?visibility,
                },
              ],
            )
          : _signedOutApi(requests: requests);
      await _pumpWorkspace(tester, store, api, writeClipboardText: (text) async => copied.add(text));
      await _openSync(tester);
      if (connected) {
        await _waitForRepositoryPicker(tester);
      } else {
        await _waitForEnabledButton(tester, _connectButton);
      }
      await _closeSync(tester);
      final requestsBeforeCopy = List.of(requests);
      expect(requestsBeforeCopy, isNotEmpty);
      await _tapVisible(tester, find.byType(CanvasTitle));
      await tester.pumpAndSettle();

      final copyLink = find.widgetWithText(MenuItemButton, 'Copy link');
      Future<void> openMenu(String id) async {
        await tester.tap(
          find.byKey(ValueKey('file-tree-node-$id')),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
      }

      await openMenu('local');
      expect(tester.widget<MenuItemButton>(copyLink).onPressed, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await openMenu('published');
      final eligible = connected && visibility == 'public' && branch == 'main';
      expect(tester.widget<MenuItemButton>(copyLink).onPressed, eligible ? isNotNull : isNull);
      if (eligible) {
        await tester.tap(copyLink);
        await tester.pumpAndSettle();
        expect(copied, ['https://elseplane.ruiny.de/s/gh/owner/repo/Guides/Published.canvas.json?branch=main']);
        expect(find.byType(CanvasFilePicker), findsOneWidget);
      } else {
        expect(copied, isEmpty);
      }
      expect(store.library.currentId, 'local');
      expect(requests, requestsBeforeCopy);
    });
  }

  testWidgets('repository selection enables manual import without importing automatically', (tester) async {
    var completionChecks = 0;
    final store = TestLibraryStore(_document('saved'));
    final requests = <String>[];
    final api = _commitApi(
      accountId: 17,
      accountLogin: 'canvas-user',
      requests: requests,
      github: (request) async =>
          request.url.path.endsWith('/git/ref/heads/main') ? _ref() : _json({'error': 'not found'}, status: 404),
    );
    await _pumpWorkspace(
      tester,
      store,
      api,
      consumeCompletion: () {
        completionChecks++;
        return true;
      },
    );
    await _waitForRepositoryPicker(tester);
    expect(completionChecks, 1);
    expect(find.text('Connected as @canvas-user'), findsOneWidget);
    expect(find.text('Choose repository'), findsOneWidget);
    expect(_importDialog, findsNothing);
    expect(store.library.githubDestination, isNull);
    await _selectRepository(tester, 'owner/repo');
    await _waitForEnabledButton(tester, _importButton);
    expect(find.text('Public · Default branch: main'), findsOneWidget);
    expect(store.library.githubDestination?.accountId, 17);
    expect(_importDialog, findsNothing);
    expect(find.text('Import from GitHub'), findsOneWidget);
    expect(
      requests.where(
        (request) =>
            request.contains('/git/commits/') || request.contains('/git/trees/') || request.contains('/git/blobs/'),
      ),
      isEmpty,
    );
    await _closeSync(tester);
    expect(_marker, findsOneWidget);
    await _openSync(tester);
    expect(_importDialog, findsNothing);
    expect(completionChecks, 1);
    await _tapVisible(tester, find.byKey(const ValueKey('searchable-select-trigger')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'owner/repo'), findsOneWidget);
    expect(find.text('Choose repository'), findsNothing);
  });

  testWidgets('an expired GitHub operation exposes Connect and preserves local work', (tester) async {
    final store = _savedStore();
    final requests = <String>[];
    final api = _commitApi(
      github: (request) async {
        requests.add('${request.method} ${request.url.path}');
        if (request.url.path.endsWith('/git/ref/heads/main')) {
          return _json({'message': 'private response'}, status: 401);
        }
        return _json({'message': 'not found'}, status: 404);
      },
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    final importButton = _importButton;
    await _waitForEnabledButton(tester, importButton);

    await _tapVisible(tester, importButton);
    await _waitForImportText(tester, 'Reconnect GitHub to continue.');

    expect(requests, contains('GET /repos/owner/repo/git/ref/heads/main'));
    expect(_importText('Reconnect GitHub to continue.'), findsOneWidget);
    expect(find.textContaining('private response'), findsNothing);
    await _tapVisible(tester, _importClose);
    await _waitForEnabledButton(tester, _connectButton);
    expect(find.textContaining('Reconnect GitHub to continue.'), findsOneWidget);
    expect(find.textContaining('private response'), findsNothing);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());
    expect(_markdown(store.library.current.document), 'saved');
  });

  testWidgets('failed discovery keeps the saved destination and can be retried', (tester) async {
    final store = _savedStore();
    final api = _commitApi(
      failDiscoveryCount: 1,
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await pumpUntil(tester, () => find.textContaining('temporarily unavailable').evaluate().isNotEmpty);

    expect(find.text('Connected as @owner'), findsOneWidget);
    expect(find.text('owner/repo'), findsOneWidget);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(_importButton).onPressed, isNull);
    expect(tester.widget<SearchableSelect<int?>>(_repositoryPicker).onChanged, isNull);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());

    final refreshButton = find.byKey(const ValueKey('github-refresh-repositories'));
    expect(tester.widget<IconButton>(refreshButton).onPressed, isNotNull);
    await _tapVisible(tester, refreshButton);
    await _waitForEnabledButton(tester, _importButton);
    expect(find.text('owner/repo'), findsOneWidget);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());
  });

  testWidgets('read-only installation allows import but disables commit', (tester) async {
    final store = _savedStore();
    final api = _commitApi(
      installations: [_installation(permission: 'read')],
      repositories: [_repositoryJson(canPush: false)],
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    final importButton = _importButton;
    await _waitForEnabledButton(tester, importButton);

    expect(tester.widget<ButtonStyleButton>(importButton).onPressed, isNotNull);
    expect(find.textContaining('read-only'), findsOneWidget);
    await _closeSync(tester);
    expect(_marker, findsOneWidget);
    expect(_commitAction, findsNothing);
  });

  testWidgets('manage access installs the app when there are no installations', (tester) async {
    Uri? opened;
    final api = _commitApi(
      installations: const [],
      repositories: const [],
    );
    await _pumpWorkspace(
      tester,
      TestLibraryStore(_document('saved')),
      api,
      open: (url) => opened = Uri.parse(url),
    );
    await _openSync(tester);
    final manageButton = find.byKey(const ValueKey('github-manage-access'));
    await _waitForEnabledButton(tester, manageButton);
    await _tapVisible(tester, manageButton);
    await pumpUntil(tester, () => opened != null);
    expect(opened, Uri.parse('https://github.com/apps/test-app/installations/new'));
  });

  testWidgets('invalid repository selection and a failed save preserve the previous choice', (tester) async {
    final store = _savedStore();
    final api = _commitApi(
      repositories: [
        _repositoryJson(),
        _repositoryJson(id: 14, name: 'private', canPull: false),
        _repositoryJson(id: 15, name: 'another'),
      ],
      github: (request) async {
        if (request.url.path.endsWith('/git/ref/heads/main')) {
          store.failSaves = true;
          return _ref();
        }
        return _json({'error': 'not found'}, status: 404);
      },
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await _selectRepository(tester, 'owner/private');
    await pumpUntil(tester, () => find.textContaining('requires Contents read access').evaluate().isNotEmpty);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());
    expect(store.persisted, isNull);

    await _selectRepository(tester, 'owner/another');
    await pumpUntil(tester, () => find.textContaining('Could not save the repository selection').evaluate().isNotEmpty);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());
    expect(find.text('owner/repo'), findsOneWidget);
    store.failSaves = false;
  });

  testWidgets('requires confirmation before importing without collisions', (tester) async {
    final remote = _encoded('Remote');
    final store = _savedStore(name: 'Local');
    final requests = <String>[];
    final api = _importApi({'University/Physics.canvas.json': remote}, requests: requests);
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    final beforeImport = store.library;
    await _startImport(tester);
    await _waitForImportText(tester, '1 canvas ready to import.');

    expect(requests.where(_isBlobRead), ['GET /repos/owner/repo/git/blobs/${_gitBlobSha(remote)}']);
    expect(requests.where((request) => request == 'GET /user/installations/23/repositories'), hasLength(1));
    expect(find.textContaining('Will replace'), findsNothing);
    expect(_importConfirm.hitTestable(), findsOneWidget);
    expect(store.library, same(beforeImport));
    expect(store.persisted, isNull);
    await _tapImportBarrier(tester);
    expect(_importDialog, findsOneWidget);
    expect(store.library, same(beforeImport));

    await _tapVisible(tester, _importConfirm);
    await _waitForImportText(tester, 'Imported 1 canvas.');

    expect(_importText('University/Physics.canvas.json'), findsNothing);
    expect(find.textContaining('Will replace'), findsNothing);
    await _tapImportBarrier(tester);
    expect(_importDialog, findsOneWidget);
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
    expect(_importButton.hitTestable(), findsOneWidget);

    expect(store.library.currentId, 'local');
    expect(_markdown(store.library.current.document), 'saved');
    final folder = store.library.files.singleWhere((file) => file.name == 'University' && file.isFolder);
    final imported = store.library.files.singleWhere((file) => file.parentId == folder.id && file.name == 'Physics');
    expect(_markdown(imported.document), 'Remote');
    expect(store.library.githubDestination?.toJson(), _destination.toJson());

    expect(imported.githubBaseline?.path, 'University/Physics.canvas.json');
    expect(store.library.current.githubBaseline, isNull);
  });

  testWidgets('cancels collisions without writes and imports only after confirmation', (tester) async {
    final originalImage = Uint8List.fromList(onePixelPngBytes);
    final importedImage = Uint8List.fromList(
      base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'),
    );
    final local = _document('Local').copyWith(
      elements: [
        ..._document('Local').elements,
        MediaElementData(id: 'image', position: const Offset(100, 100), width: 160, url: _imagePath, aspectRatio: 1),
      ],
    );
    final remote = _document('Remote').copyWith(
      elements: [
        ..._document('Remote').elements,
        MediaElementData(id: 'image', position: const Offset(100, 100), width: 160, url: _imagePath, aspectRatio: 1),
      ],
    );
    final store = _savedStore(document: local);
    final attachments = TestAttachmentStore({_imagePath: originalImage});
    final api = _importApi({
      'Physics.canvas.json': utf8.encode(jsonEncode(remote.toJson())),
      _imagePath: importedImage,
    });
    await _pumpWorkspace(tester, store, api, attachments: attachments);
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);

    final beforeImport = store.library;
    for (final cancelBy in ['button', 'close', 'escape']) {
      await _tapVisible(tester, _importButton);
      await _waitForImportText(tester, '1 canvas ready to import.');
      expect(_importText('Will replace 1 local canvas:').hitTestable(), findsOneWidget);
      expect(_importText('Physics.canvas.json').hitTestable(), findsOneWidget);
      await _tapImportBarrier(tester);
      expect(_importDialog, findsOneWidget);
      expect(store.library, same(beforeImport));
      expect(attachments.files[_imagePath], orderedEquals(originalImage));
      expect(store.persisted, isNull);

      switch (cancelBy) {
        case 'button':
          await _tapVisible(tester, _importText('Cancel'));
        case 'close':
          await _tapVisible(tester, _importClose);
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
      }
      await _waitForImportDialogClosed(tester);
      expect(_importButton.hitTestable(), findsOneWidget);
      expect(find.text('Import canceled.'), findsNothing);
      expect(store.library, same(beforeImport));
      expect(attachments.files[_imagePath], orderedEquals(originalImage));
    }

    await _tapVisible(tester, _importButton);
    await _waitForImportText(tester, '1 canvas ready to import.');
    await _tapVisible(tester, _importConfirm);
    await _waitForImportText(tester, 'Imported 1 canvas.');
    expect(_importText('Physics.canvas.json'), findsNothing);
    expect(find.textContaining('Will replace'), findsNothing);
    expect(attachments.files[_imagePath], orderedEquals(originalImage));
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);

    // The name already holds the local picture, so the imported one is stored under another.
    final renamed = attachments.files.keys.singleWhere((reference) => reference != _imagePath);
    expect(attachments.files[renamed], orderedEquals(importedImage));
    final current = store.library.current;
    expect(current.document, renameAttachment(remote, from: _imagePath, to: renamed));
    expect(current.githubBaseline?.isFor(_destination), isTrue);
    expect(current.githubBaseline?.document, remote, reason: 'The baseline is what GitHub holds.');
    expect(_marker, findsOneWidget);
  });

  testWidgets('canceling a pending import by keyboard leaves the canvas editable', (tester) async {
    final store = _savedStore();
    final requests = <String>[];
    final heldRead = Completer<http.Response>();
    final api = _importApi(
      {'New.canvas.json': _encoded('Remote')},
      requests: requests,
      onRead: (_, _) => heldRead.future,
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await _startImport(tester);
    await _waitForImportText(tester, 'Preparing import…');
    await pumpUntilBusySafe(tester, () => requests.any(_isBlobRead), 'a pending read');

    expect(_importButtonHasFocus(), isFalse);
    await _tapImportBarrier(tester);
    expect(_importDialog, findsOneWidget);
    await _focusImportDialog(tester, tabs: 1);
    await _focusImportDialog(tester, tabs: 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _waitForImportDialogClosed(tester);
    expect(_importButton.hitTestable(), findsOneWidget);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);

    await _closeSync(tester);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' usable');
    await pumpPastSave(tester);
    expect(_markdown(store.library.current.document), 'saved usable');
    heldRead.complete(http.Response('', 503));
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(store.library.files, hasLength(1));
  });

  testWidgets('a late failure from a canceled import cannot disturb a newer one', (tester) async {
    final store = _savedStore();
    final requests = <String>[];
    final reads = [Completer<http.Response>(), Completer<http.Response>()];
    final remote = _encoded('Remote');
    final api = _importApi(
      {'New.canvas.json': remote, 'Other.canvas.json': _encoded('Other')},
      requests: requests,
      onRead: (path, read) async => path == 'New.canvas.json' ? await reads[read - 1].future : null,
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await _startImport(tester);
    await pumpUntilBusySafe(tester, () => requests.where(_isBlobRead).length == 2, 'the first pending read');
    await _tapVisible(tester, _importText('Cancel'));
    await _waitForImportDialogClosed(tester);
    await _startImport(tester);
    await pumpUntilBusySafe(tester, () => requests.where(_isBlobRead).length == 4, 'the second pending read');
    final beforeImport = store.library;

    reads.first.complete(_rateLimited());
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(_importText('Preparing import…'), findsOneWidget);
    expect(store.library, same(beforeImport));

    reads.last.complete(_rawBytes(remote));
    await _waitForImportText(tester, '2 canvases ready to import.');
    expect(store.library, same(beforeImport));
    await _tapVisible(tester, _importConfirm);
    await _waitForImportText(tester, 'Imported 2 canvases.');
    expect(store.library.files.map((file) => file.name), containsAll(['New', 'Other']));
    expect(requests.where(_isBlobRead), hasLength(4));
  });

  testWidgets('the keyboard alone can move through, confirm and close an import', (tester) async {
    final store = _savedStore();
    await _pumpWorkspace(tester, store, _importApi({'New.canvas.json': _encoded('Remote')}));
    await _openSync(tester);
    await _startImport(tester);
    await _waitForImportText(tester, '1 canvas ready to import.');
    expect(_importButtonHasFocus(), isFalse);
    final controls = [
      find.byKey(const ValueKey('github-import-close')),
      find.byKey(const ValueKey('github-import-cancel')),
      find.widgetWithText(FilledButton, 'Import canvases'),
    ];
    // The second round proves that Tab wraps straight back to the first control.
    for (final control in [...controls, ...controls]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_hasFocus(control), isTrue, reason: 'Tab should reach $control');
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _waitForImportText(tester, 'Imported 1 canvas.');
    expect(store.library.files.map((file) => file.name), contains('New'));

    expect(_importButtonHasFocus(), isFalse);
    await _focusImportDialog(tester, tabs: 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _waitForImportDialogClosed(tester);
  });

  testWidgets('a terminal read error returns before siblings and permits a fresh import', (tester) async {
    final store = _savedStore();
    final beforeImport = store.library;
    final requests = <String>[];
    final lateSibling = Completer<http.Response>();
    final api = _importApi(
      {'A.canvas.json': _encoded('First'), 'B.canvas.json': _encoded('Sibling')},
      requests: requests,
      onRead: (path, read) async {
        if (read > 1) return null;
        return path == 'A.canvas.json' ? _rateLimited() : await lateSibling.future;
      },
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await _startImport(tester);
    await _waitForImportText(tester, 'Done');
    expect(requests.where(_isBlobRead), hasLength(2));
    expect(find.textContaining('rate limit'), findsOneWidget);
    expect(store.library, same(beforeImport));
    expect(store.persisted, isNull);

    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
    lateSibling.complete(_rateLimited());
    await tester.runAsync(pumpEventQueue);
    await tester.pump();

    await _startImport(tester);
    await _waitForImportText(tester, '2 canvases ready to import.');
    expect(requests.where(_isBlobRead), hasLength(4));
    expect(store.library, same(beforeImport));
    expect(store.persisted, isNull);

    await _tapVisible(tester, _importConfirm);
    await _waitForImportText(tester, 'Imported 2 canvases.');
    expect(store.library.files.map((file) => file.name), containsAll(['A', 'B']));
    expect(store.persisted, isNotNull);
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
  });

  testWidgets('keeps the import dialog open while saving and ignores dismissal', (tester) async {
    final store = _savedStore();
    final save = store.pauseNextSave();
    addTearDown(() {
      if (!save.release.isCompleted) save.release.complete();
    });
    final api = _importApi({'New.canvas.json': _encoded('Remote')});
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await _startImport(tester);
    await _waitForImportText(tester, '1 canvas ready to import.');
    final beforeSave = store.library;
    expect(save.started.isCompleted, isFalse);
    await _tapVisible(tester, _importConfirm);
    await pumpUntilBusySafe(tester, () => save.started.isCompleted, 'local import publication');
    await tester.pump();

    expect(_importText('Saving canvases…'), findsOneWidget);
    expect(_importText('Cancel'), findsNothing);
    expect(tester.widget<IconButton>(_importClose).onPressed, isNull);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isTrue);
    expect(store.library, same(beforeSave));
    await _tapImportBarrier(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_importDialog, findsOneWidget);
    expect(_importText('Saving canvases…'), findsOneWidget);
    expect(store.library, same(beforeSave));

    save.release.complete();
    await _waitForImportText(tester, 'Imported 1 canvas.');
    expect(tester.widget<IconButton>(_importClose).onPressed, isNotNull);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
  });

  testWidgets('an empty GitHub repository shows a result without confirmation', (tester) async {
    final store = _savedStore();
    final requests = <String>[];
    await _pumpWorkspace(tester, store, _importApi(const {}, requests: requests));
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    final beforeImport = store.library;
    await _tapVisible(tester, _importButton);
    await _waitForImportText(tester, 'Done');
    expect(_importConfirm, findsNothing);
    expect(_importText('1 canvas ready to import.'), findsNothing);
    expect(_importText('No canvases to import.'), findsOneWidget);
    expect(requests.where(_isBlobRead), isEmpty);
    expect(store.library, same(beforeImport));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _waitForImportDialogClosed(tester);
    expect(_importButton.hitTestable(), findsOneWidget);
  });

  testWidgets('logout retries inline and the saved destination is reused after reconnect', (tester) async {
    final store = _savedStore();
    var attempts = 0;
    final api = _commitApi(
      logout: () => ++attempts == 1 ? _json({'error': 'temporary'}, status: 500) : http.Response('', 204),
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await _waitForRepositoryPicker(tester);
    await _tapVisible(tester, find.text('Log out'));
    final retry = find.widgetWithText(TextButton, 'Retry logout');
    await _waitForEnabledButton(tester, retry);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());
    await _tapVisible(tester, retry);
    await _waitForEnabledButton(tester, _connectButton);
    expect(attempts, 2);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());

    await tester.pumpWidget(const SizedBox());
    await _pumpWorkspace(tester, store, api, consumeCompletion: () => true);
    await _waitForEnabledButton(tester, _importButton);
    expect(find.text('owner/repo'), findsOneWidget);
    expect(_importDialog, findsNothing);
  });

  testWidgets('default branch changes require refresh and explicit reselection before importing', (tester) async {
    final store = _savedStore();
    final repositories = [_repositoryJson()];
    final api = _commitApi(
      repositories: repositories,
      github: (request) async =>
          request.url.path.endsWith('/git/ref/heads/next') ? _ref() : _json({'error': 'not found'}, status: 404),
    );
    await _pumpWorkspace(tester, store, api);
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    repositories[0] = _repositoryJson(defaultBranch: 'next');
    await _tapVisible(tester, find.byTooltip('Refresh repositories'));
    await _waitForRepositoryPicker(tester);
    expect(find.textContaining('Default branch changed from main to next'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(_importButton).onPressed, isNull);
    expect(store.library.githubDestination?.branch, 'main');
    await _selectRepository(tester, 'owner/repo');
    await _waitForEnabledButton(tester, _importButton);
    expect(store.library.githubDestination?.branch, 'next');
  });

  testWidgets('Sync dropdown stays usable in a short dark viewport', (tester) async {
    setViewSize(tester, const Size(360, 340));
    final opened = <Uri>[];
    await _pumpWorkspace(
      tester,
      _savedStore(),
      _commitApi(),
      open: (url) => opened.add(Uri.parse(url)),
      theme: buildThemeData(starlessDark),
    );
    await _openSync(tester);
    await _waitForRepositoryPicker(tester);
    await _tapVisible(tester, find.byKey(const ValueKey('searchable-select-trigger')));
    await pumpUntil(tester, () => find.byKey(const ValueKey('searchable-select-search')).evaluate().isNotEmpty);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final manageAccess = find.byKey(const ValueKey('github-manage-access'));
    final manageOwner = find.text('Manage owner');
    final installAnother = find.text('Install on another account');
    expect(manageOwner, findsNothing);
    await _tapVisible(tester, manageAccess);
    await tester.pumpAndSettle();
    expect(manageOwner.hitTestable(), findsOneWidget);
    expect(installAnother.hitTestable(), findsOneWidget);
    expect(opened, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(manageOwner, findsNothing);
    expect(opened, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(manageOwner.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pumpUntil(tester, () => opened.isNotEmpty);
    expect(opened.single, Uri.parse('https://github.com/apps/test-app/installations/new'));
    await tester.pumpAndSettle();
    expect(installAnother, findsNothing);

    await _tapVisible(tester, manageAccess);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(100, 26));
    await tester.pumpAndSettle();
    expect(manageOwner, findsNothing);
    expect(opened, hasLength(1));

    await _tapVisible(tester, manageAccess);
    await tester.pumpAndSettle();
    await _tapVisible(tester, manageOwner);
    await pumpUntil(tester, () => opened.length == 2);
    expect(opened.last, Uri.parse('https://github.com/settings/installations/23'));
    await tester.pumpAndSettle();
    expect(manageOwner, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workspace interlock rejects duplicate GitHub operations', (tester) async {
    final response = Completer<http.Response>();
    final requests = <String>[];
    Uri? navigation;
    final api = _signedOutApi(requests: requests, start: () => response.future);
    await _pumpWorkspace(tester, TestLibraryStore(_document('saved')), api, navigate: (uri) => navigation = uri);

    await _openSync(tester);
    await _waitForEnabledButton(tester, _connectButton);
    final connect = tester.widget<ButtonStyleButton>(_connectButton).onPressed!;
    await _tapVisible(tester, _connectButton);
    await pumpUntilBusySafe(tester, () => requests.contains(_startAuthorization), 'GitHub authorization request');
    connect();
    await tester.pump();
    expect(requests.where((request) => request == _startAuthorization), hasLength(1));

    response.complete(_json({'authorization_url': 'https://github.com/login/oauth/authorize?client_id=app'}));
    await pumpUntilBusySafe(tester, () => navigation != null, 'authorization navigation');
    expect(navigation?.host, 'github.com');
  });

  testWidgets('failed completed-edit save prevents authorization navigation', (tester) async {
    final store = TestLibraryStore(_document('before'));
    final requests = <String>[];
    var navigations = 0;
    final api = _signedOutApi(requests: requests);
    await _pumpWorkspace(tester, store, api, navigate: (_) => navigations++);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' unsaved');
    await tester.pump();
    store.failSaves = true;

    await _openSync(tester);
    await _waitForEnabledButton(tester, _connectButton);
    await _tapVisible(tester, _connectButton);
    await pumpUntilBusySafe(
      tester,
      () => find.text('Could not save canvas. GitHub authorization was not started.').evaluate().isNotEmpty,
      'failed authorization save message',
    );

    expect(requests, isNot(contains(_startAuthorization)));
    expect(navigations, 0);
    expect(find.text('Could not save canvas. GitHub authorization was not started.'), findsOneWidget);
    expect(tester.widget<TextElementView>(find.byType(TextElementView)).resources.data.markdown, 'before unsaved');
    store.failSaves = false;
  });

  testWidgets('commit save failure before dialog shows a one-off error', (tester) async {
    final store = _savedStore();
    final api = _commitApi();
    await _pumpWorkspace(tester, store, api);
    await _waitForEnabledButton(tester, _commitAction);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' edited');
    await tester.pump();
    store.failSaves = true;

    await _tapVisible(tester, _commitAction);
    await pumpUntil(tester, () => find.text('storage unavailable').evaluate().isNotEmpty);

    expect(find.byKey(const ValueKey('github-commit-message')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(_marker, findsOneWidget);
    store.failSaves = false;
  });

  testWidgets('saves completed edits before starting authorization', (tester) async {
    final store = TestLibraryStore(_document('before'));
    final requests = <String>[];
    Uri? navigation;
    final api = _signedOutApi(requests: requests);
    await _pumpWorkspace(tester, store, api, navigate: (uri) => navigation = uri);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' after');
    await tester.pump();

    await _openSync(tester);
    await _waitForEnabledButton(tester, _connectButton);
    await _tapVisible(tester, _connectButton);
    await pumpUntilBusySafe(tester, () => navigation != null, 'authorization navigation');

    expect(store.persisted, isNotNull);
    expect(_markdown(store.persisted), 'before after');
    expect(requests.where((request) => request == _startAuthorization), hasLength(1));
    expect(navigation?.host, 'github.com');
  });

  testWidgets('a commit publishes the edited canvas and records its baseline', (tester) async {
    final store = TestLibraryStore.withLibrary(
      CanvasLibrary(
        files: [
          CanvasFile(id: 'current', name: 'Maths', document: _document('Maths')),
          CanvasFile(id: 'other', name: 'Physics', document: _document('other')),
        ],
        currentId: 'current',
        githubDestination: _destination,
      ),
    );
    final server = _CommitServer()..confirm();
    await _pumpWorkspace(tester, store, server.api);
    await _waitForEnabledButton(tester, _commitAction);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' edited');
    await tester.pump();
    tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller
      ..scrollBy(const Offset(60, 20))
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero);

    await _openCommitDialog(tester);
    expect(find.byTooltip('Dismiss notification'), findsNothing);
    expect(_repositoryPicker, findsNothing);
    await _submitCommitMessage(tester);
    // Keep the commit notification's expiry timer on the widget test clock.
    await tester.pumpAndSettle();
    expect(find.text('Canvas committed to GitHub.'), findsOneWidget);
    expect(_notificationActions, findsNothing);

    final entry = (server.treeBody['tree']! as List<Object?>).single! as Map<String, Object?>;
    expect(entry['path'], 'Maths.canvas.json');
    expect(entry.containsKey('sha'), isFalse);
    expect(_markdown(server.uploaded), 'Maths edited');
    expect(server.uploaded.viewport, (offset: const Offset(60, 20), scale: 1.5));
    expect(server.treeBody['base_tree'], _tree);
    expect(server.commitBody['parents'], [_head]);
    expect(server.commitBody['message'], 'Update canvas');
    expect(server.requests, [
      'GET /user',
      'GET /user/installations',
      'GET /user/installations/23/repositories',
      'GET /repos/owner/repo/git/ref/heads/main',
      'GET /repos/owner/repo/git/trees/$_head',
      'POST /repos/owner/repo/git/trees',
      'POST /repos/owner/repo/git/commits',
      'PATCH /repos/owner/repo/git/refs/heads/main',
    ]);
    final committed = store.library.current;
    expect(_markdown(committed.document), 'Maths edited');
    expect(
      committed.githubBaseline?.toJson(),
      GitHubBaseline.capture(_destination, 'Maths.canvas.json', committed.document!, const {}).toJson(),
    );
    expect(store.library.file('other').githubBaseline, isNull);
    expect(_marker, findsNothing);
    await tester.pump(const Duration(milliseconds: 3900));
    expect(find.text('Canvas committed to GitHub.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.text('Canvas committed to GitHub.'), findsNothing);
  });

  testWidgets('a published canvas opens clean, and only content changes mark it', (tester) async {
    final document = _document('Maths');
    final store = _publishedStore(document);
    await _pumpWorkspace(tester, store, _CommitServer().api);
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    await _closeSync(tester);
    expect(_marker, findsNothing);

    canvasController(tester).scrollBy(const Offset(15, 0));
    await tester.pump();
    expect(_marker, findsNothing);
    expect(_commitAction, findsNothing);
    await pumpPastSave(tester);
    expect(store.library.current.document!.viewport.offset, const Offset(15, 0));
    expect(_marker, findsNothing);
    expect(_commitAction, findsNothing);

    canvasSession(tester).move(['text'], const Offset(10, 0));
    await tester.pump();
    expect(_marker, findsOneWidget);
    expect(_commitAction, findsOneWidget);
  });

  testWidgets('undo clears the marker, even after a pan and an autosave', (tester) async {
    await _pumpWorkspace(tester, _publishedStore(_document('Maths')), _CommitServer().api);
    await _waitUntilClean(tester);
    final session = canvasSession(tester)
      ..move(['text'], const Offset(10, 0))
      ..finishOperation();
    await tester.pump();
    expect(_marker, findsOneWidget);
    canvasController(tester).scrollBy(const Offset(15, 0));
    await pumpPastSave(tester);
    expect(_marker, findsOneWidget);

    session.undo();
    await tester.pump();
    expect(_marker, findsNothing);
    session.redo();
    await tester.pump();
    expect(_marker, findsOneWidget);
    await pumpPastSave(tester);
  });

  testWidgets('returning an object to its place clears the marker unless its layer changed', (tester) async {
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        for (final id in ['back', 'front'])
          TextElementData(
            id: id,
            position: Offset.zero,
            size: const Size(280, 100),
            markdown: id,
            style: const TextNodeStyle(fontFamily: 'ABeeZee', color: ExactColor(0xff201c1a)),
          ),
      ],
    );
    await _pumpWorkspace(tester, _publishedStore(document), _CommitServer().api);
    await _waitUntilClean(tester);
    final session = canvasSession(tester);
    Future<void> moveAndReturn(String id) async {
      session.move([id], const Offset(10, 0));
      await tester.pump();
      expect(_marker, findsOneWidget);
      session.move([id], const Offset(-10, 0));
      await tester.pump();
    }

    await moveAndReturn('front');
    expect(_marker, findsNothing);
    await moveAndReturn('back');
    expect(session.document.elements.map((element) => element.id), ['front', 'back']);
    expect(_marker, findsOneWidget);
    await pumpPastSave(tester);
  });

  testWidgets('a reloaded canvas still knows what was committed', (tester) async {
    final published = _publishedStore(_document('Maths')).library;
    final moved = published.replace(
      published.current.copyWith(
        document: _document('Maths').copyWith(
          elements: [moveElement(published.current.document!.elements.single, const Offset(10, 0))],
        ),
      ),
    );
    final records = LibraryStoreCodec.calculateWrites(null, moved);
    final reloaded = LibraryStoreCodec.decodeRecords(
      records.metadata!,
      records.documents.puts,
      records.committedDocuments.puts,
    );
    await _pumpWorkspace(tester, TestLibraryStore.withLibrary(reloaded), _CommitServer().api);
    await _waitForEnabledButton(tester, _commitAction);
    expect(_marker, findsOneWidget);

    canvasSession(tester).move(['text'], const Offset(-10, 0));
    await tester.pumpAndSettle();
    expect(_marker, findsNothing);
    await pumpPastSave(tester);
  });

  testWidgets('edits never read attachments again', (tester) async {
    final store = _publishedStore(_imageDocument, attachments: {_imagePath: onePixelPngBytes});
    final attachments = TestAttachmentStore({_imagePath: onePixelPngBytes});
    await _pumpWorkspace(tester, store, _commitApi(), attachments: attachments);
    await _waitUntilClean(tester);
    await tester.pumpAndSettle();
    attachments.reads.clear();

    final session = canvasSession(tester);
    for (final step in [1.0, 1.0, -2.0]) {
      session.move(['image'], Offset(step, 0));
      await tester.pump();
    }
    expect(_marker, findsNothing);
    expect(attachments.reads, isEmpty);
    await pumpPastSave(tester);
  });

  testWidgets('committing what the branch already holds writes nothing and clears the marker', (tester) async {
    final store = _savedStore();
    final requests = <String>[];
    final content = (await encodeTransfer(
      store.library.currentTransferCanvas,
      Attachments(TestAttachmentStore()),
    )).files['Physics.canvas.json']!;
    final api = _commitApi(
      requests: requests,
      github: (request) async => request.url.path.endsWith('/git/trees/$_head')
          ? _json({
              'sha': _tree,
              'truncated': false,
              'tree': [_treeEntry('Physics.canvas.json', _gitBlobSha(content), content.length)],
            })
          : _commitResponse(request),
    );
    await _pumpWorkspace(tester, store, api);
    await _openCommitDialog(tester);
    await _submitCommitMessage(tester);
    await tester.pumpAndSettle();
    expect(find.text('Already up to date on GitHub.'), findsOneWidget);
    expect(find.text('Canvas committed to GitHub.'), findsNothing);
    expect(requests.where((request) => !request.startsWith('GET')), isEmpty);
    expect(store.library.current.githubBaseline?.document, store.library.current.document);
    expect(_marker, findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a commit clears the marker after an edited canvas also saved a pan', (tester) async {
    final store = _publishedStore(_document('Maths'));
    final server = _CommitServer()..confirm();
    await _pumpWorkspace(tester, store, server.api);
    canvasSession(tester).setBackground(CanvasBackgroundKind.dotGrid);
    await _waitForEnabledButton(tester, _commitAction);
    expect(_marker, findsOneWidget);
    tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller.scrollBy(const Offset(15, 0));
    await pumpPastSave(tester);
    expect(store.library.current.document!.viewport, (offset: const Offset(15, 0), scale: 1));
    expect(_marker, findsOneWidget);

    await _openCommitDialog(tester);
    await _submitCommitMessage(tester);
    await pumpUntilBusySafe(tester, () => _marker.evaluate().isEmpty, 'a commit of an edit and a saved pan');
    await tester.pumpAndSettle();
    expect(_commitAction, findsNothing);
  });

  testWidgets('a pan leaves the page alone while the marker already shows', (tester) async {
    final server = _CommitServer()..confirm();
    await _pumpWorkspace(tester, _publishedStore(_document('Maths')), server.api);
    canvasSession(tester).setBackground(CanvasBackgroundKind.dotGrid);
    await _waitForEnabledButton(tester, _commitAction);
    await pumpPastSave(tester);
    expect(_marker, findsOneWidget);

    final rebuilt = <Type>{};
    await observeRebuilds(
      tester,
      () async => canvasController(tester).scrollBy(const Offset(15, 0)),
      (element) => rebuilt.add(element.widget.runtimeType),
    );
    expect(rebuilt, isNot(contains(CanvasPage)));
    expect(_marker, findsOneWidget);
    expect(_commitAction, findsOneWidget);
    await pumpPastSave(tester);
  });

  testWidgets('canceling the commit dialog publishes nothing and unlocks the canvas', (tester) async {
    final store = _savedStore();
    final server = _CommitServer();
    await _pumpWorkspace(tester, store, server.api);
    await _openCommitDialog(tester);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isTrue);
    await _tapVisible(tester, find.text('Cancel'));
    await _waitForEnabledButton(tester, _commitAction);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    expect(find.byTooltip('Dismiss notification'), findsNothing);
    expect(server.requests.where((request) => !request.startsWith('GET')), isEmpty);
    expect(store.library.current.githubBaseline, isNull);
  });

  testWidgets('an unreadable attachment stops the commit before any upload', (tester) async {
    final store = _savedStore(document: _imageDocument);
    final attachments = _FailingReadAttachmentStore();
    final server = _CommitServer();
    await _pumpWorkspace(tester, store, server.api, attachments: attachments);
    await _openCommitDialog(tester);
    attachments.holdNextRead = true;
    await _submitCommitMessage(tester);
    await pumpUntilBusySafe(tester, () => attachments.readStarted.isCompleted, 'attachment preparation');
    await tester.pump();
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isTrue);

    attachments.failPendingRead();
    await pumpUntil(tester, () => find.text('Attachment preparation failed').evaluate().isNotEmpty);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    expect(server.requests.where((request) => !request.startsWith('GET')), isEmpty);
    expect(store.library.current.githubBaseline, isNull);
  });

  testWidgets('edits made while a commit uploads stay local and uncommitted', (tester) async {
    final store = _savedStore();
    final captured = store.library.current.document!;
    final server = _CommitServer();
    await _pumpWorkspace(tester, store, server.api);
    await _openCommitDialog(tester);
    await _submitCommitMessage(tester);
    await pumpUntilBusySafe(tester, () => server.updatingBranch, 'the branch update');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);

    final canvas = find.byType(LazyCanvas);
    final view = tester.widget<LazyCanvas>(canvas).controller;
    final originalOffset = view.offset;
    final pan = await tester.startGesture(
      tester.getCenter(canvas),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await pan.moveBy(const Offset(250, 200));
    await pan.up();
    await tester.pump();
    expect(view.offset, isNot(originalOffset));

    await tester.tap(find.byKey(const ValueKey('text-markdown-preview-surface')), kind: PointerDeviceKind.mouse);
    await tester.pump();
    final editor = find.byKey(const ValueKey('text-markdown-editor'));
    await tester.showKeyboard(editor);
    await tester.enterText(editor, 'saved later');
    await pumpPastSave(tester);
    expect(_markdown(store.persisted), 'saved later');

    final originalScale = view.scale;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: tester.getCenter(canvas), scrollDelta: const Offset(0, -100)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(view.scale, isNot(originalScale));

    server.confirm();
    await pumpUntil(tester, () => find.text('Canvas committed to GitHub.').evaluate().isNotEmpty);
    expect(server.uploaded, captured);
    expect(store.library.current.githubBaseline?.document, captured);
    expect(_markdown(store.library.current.document), 'saved later');
    expect(_marker, findsOneWidget);
  });

  testWidgets('a commit in progress rejects other transfers and canvas switching', (tester) async {
    final projectFiles = _TrackingProjectFiles();
    final server = _CommitServer();
    await _pumpWorkspace(tester, _savedStore(), server.api, projectFiles: projectFiles);
    await _openCommitDialog(tester);
    await _submitCommitMessage(tester);
    await pumpUntilBusySafe(tester, () => server.updatingBranch, 'the branch update');
    await tester.pump(const Duration(milliseconds: 350));
    final requests = List.of(server.requests);

    await _tapVisible(tester, _commitAction);
    await tester.pump();
    expect(_submitCommit, findsNothing);
    await _dismissCommitNotice(tester);

    await tester.tapAt(tester.getCenter(find.text('Physics')), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(find.byType(CanvasFilePicker), findsNothing);
    await _dismissCommitNotice(tester);

    await pressCommand(tester, LogicalKeyboardKey.keyP);
    expect(find.byType(CanvasFilePicker), findsNothing);
    await _dismissCommitNotice(tester);

    await _openSync(tester);
    await _tapVisible(tester, _importButton);
    await tester.pump();
    expect(_importDialog, findsNothing);
    expect(find.text(_commitBlockedNotice), findsWidgets);
    expect(find.byTooltip('Dismiss notification').hitTestable(), findsNothing);

    await _tapVisible(tester, find.ancestor(of: find.text('Canvas').first, matching: find.byType(InkWell)).first);
    await tester.pump();
    for (final action in ['canvas-import-button', 'canvas-export-button', 'library-export-button']) {
      await _tapVisible(tester, find.byKey(ValueKey(action)));
      await tester.pump();
      expect(find.text(_commitBlockedNotice), findsWidgets);
    }
    expect((projectFiles.opens, projectFiles.saves), (0, 0));

    await _tapVisible(tester, find.byKey(const ValueKey('settings-close')));
    await tester.pump();
    server.confirm();
    await pumpUntil(tester, () => find.text('Canvas committed to GitHub.').evaluate().isNotEmpty);
    expect(server.requests, requests);
  });

  testWidgets('a baseline save failure reports the confirmed commit without a second remote write', (tester) async {
    final store = _savedStore();
    var patches = 0;
    final api = _commitApi(
      github: (request) async {
        if (request.method == 'PATCH') {
          patches++;
          store.failSaves = true;
          return _json({'ref': 'refs/heads/main'});
        }
        return _commitResponse(request);
      },
    );
    await _pumpWorkspace(tester, store, api);
    await _openCommitDialog(tester);
    await _submitCommitMessage(tester);
    await pumpUntil(tester, () => find.textContaining('Canvas committed to GitHub.').evaluate().isNotEmpty);
    expect(find.textContaining('Canvas committed to GitHub. Could not save its local sync baseline.'), findsOneWidget);
    expect(_notificationActions, findsNothing);
    expect(store.library.current.githubBaseline, isNull);
    expect(_marker, findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(find.textContaining('Canvas committed to GitHub. Could not save its local sync baseline.'), findsOneWidget);
    expect(patches, 1);
    store.failSaves = false;
  });

  testWidgets('detects attachment changes without changing the document or exporting the baseline', (tester) async {
    final store = _publishedStore(_imageDocument, attachments: {_imagePath: onePixelPngBytes});
    final document = store.library.current.document!;
    final changedBytes = Uint8List.fromList([...onePixelPngBytes, 0]);
    final attachments = TestAttachmentStore({_imagePath: changedBytes});
    await _pumpWorkspace(tester, store, _commitApi(), attachments: attachments);
    await _waitForEnabledButton(tester, _commitAction);
    expect(_marker, findsOneWidget);
    expect(store.library.current.document, same(document));

    final exported = await encodeTransfer(store.library.currentTransferCanvas, Attachments(attachments));
    final portable = jsonDecode(utf8.decode(exported.files['Physics.canvas.json']!));
    expect(portable, document.toJson());
    expect(exported.files[_imagePath], changedBytes);
  });

  testWidgets('a late attachment match cannot clear the marker on another canvas', (tester) async {
    final store = _publishedStore(_imageDocument, attachments: {_imagePath: onePixelPngBytes});
    store.library = store.library.copyWith(
      files: [
        ...store.library.files,
        CanvasFile(id: 'other', name: 'Chemistry', document: _document('other')),
      ],
    );
    final attachments = _DelayedAttachmentStore(_imagePath);
    final api = _commitApi();
    await _pumpWorkspace(tester, store, api, attachments: attachments);
    await pumpUntil(tester, () => attachments.checkStarted);

    await _tapVisible(tester, find.text('Physics'));
    final other = find.byKey(const ValueKey('file-tree-node-other'));
    await pumpUntil(tester, () => other.evaluate().isNotEmpty);
    await _tapVisible(tester, other);
    await _waitForEnabledButton(tester, _commitAction);
    expect(store.library.currentId, 'other');
    attachments.complete();
    await tester.pumpAndSettle();
    expect(find.text('Chemistry'), findsOneWidget);
    expect(_marker, findsOneWidget);
  });

  testWidgets('uncertain commits leave a later explicit submission available', (tester) async {
    final store = _savedStore();
    var patches = 0;
    String? opened;
    final api = _commitApi(
      github: (request) async {
        if (request.method == 'PATCH') {
          patches++;
          return _json({'message': 'unknown'}, status: 500);
        }
        return _commitResponse(request);
      },
    );
    await _pumpWorkspace(tester, store, api, open: (url) => opened = url);
    for (var attempt = 1; attempt <= 2; attempt++) {
      await _openCommitDialog(tester);
      await _submitCommitMessage(tester);
      await pumpUntilBusySafe(
        tester,
        () => find.textContaining('may have succeeded').evaluate().isNotEmpty,
        'uncertain result $attempt',
      );
      expect(find.textContaining('duplicate commit'), findsOneWidget);
      expect(_notificationActions, findsOneWidget);
      expect(_marker, findsOneWidget);
      expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
      expect(store.library.current.githubBaseline, isNull);
      if (attempt == 1) {
        await _tapVisible(tester, find.text('Check GitHub'));
        expect(opened, 'https://github.com/owner/repo/commit/$_nextCommit');
      }
      await _tapVisible(tester, find.byTooltip('Dismiss notification').first);
      await tester.pump(const Duration(milliseconds: 180));
      await _waitForEnabledButton(tester, _commitAction);
    }

    expect(patches, 2);
  });
}

final Finder _repositoryPicker = find.byKey(const ValueKey('github-repository-select'));
final Finder _connectButton = find.byKey(const ValueKey('github-connect'));
final Finder _importButton = find.byKey(const ValueKey('github-import'));
final Finder _importDialog = find.byKey(const ValueKey('github-import-dialog'));
final Finder _importClose = find.byKey(const ValueKey('github-import-close'));
final Finder _importConfirm = find.descendant(
  of: _importDialog,
  matching: find.text('Import canvases'),
);
final Finder _marker = find.text('*');
final Finder _notificationActions = find.descendant(
  of: find.byType(NotificationHost),
  matching: find.byType(TextButton),
);
const String _startAuthorization = 'POST /oauth/github/start';
const String _commitBlockedNotice = 'Wait for the current commit to finish, then try again.';
final Finder _commitAction = find.byKey(const ValueKey('canvas-title-action'));
final Finder _submitCommit = find.descendant(
  of: find.byType(SurfaceDialog),
  matching: find.widgetWithText(FilledButton, 'Commit'),
);

Future<void> _openSync(WidgetTester tester) async {
  await _tapVisible(tester, find.byKey(const ValueKey('settings-button')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await _tapVisible(tester, find.text('Sync'));
  await tester.pump();
}

Future<void> _startImport(WidgetTester tester) async {
  await _waitForEnabledButton(tester, _importButton);
  await _tapVisible(tester, _importButton);
}

Future<void> _openCommitDialog(WidgetTester tester) async {
  await _waitForEnabledButton(tester, _commitAction);
  await _tapVisible(tester, _commitAction);
  await pumpUntil(tester, () => _submitCommit.evaluate().isNotEmpty);
}

Future<void> _submitCommitMessage(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('github-commit-message')), 'Update canvas');
  await _tapVisible(tester, _submitCommit);
}

Future<void> _waitUntilClean(WidgetTester tester) async {
  await _openSync(tester);
  await _waitForEnabledButton(tester, _importButton);
  await _closeSync(tester);
  expect(_marker, findsNothing);
}

Future<void> _closeSync(WidgetTester tester) async {
  await _tapVisible(tester, find.byKey(const ValueKey('settings-close')));
  await tester.pumpAndSettle();
}

Finder _importText(String text) => find.descendant(of: _importDialog, matching: find.text(text));

Future<void> _waitForImportText(WidgetTester tester, String text) =>
    pumpUntilBusySafe(tester, () => _importText(text).evaluate().isNotEmpty, 'import dialog text "$text"');

bool _hasFocus(Finder control) {
  final focused = FocusManager.instance.primaryFocus?.context;
  return find
      .descendant(of: control, matching: find.byElementPredicate((element) => element == focused))
      .evaluate()
      .isNotEmpty;
}

/// The dialog itself takes focus when it opens, so that Enter chooses nothing.
bool _importButtonHasFocus() =>
    _hasFocus(find.descendant(of: _importDialog, matching: find.bySubtype<ButtonStyleButton>()));

Future<void> _focusImportDialog(WidgetTester tester, {required int tabs}) async {
  for (var tab = 0; tab < tabs; tab++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  expect(_importButtonHasFocus(), isTrue);
}

Future<void> _tapImportBarrier(WidgetTester tester) async {
  await tester.tapAt(const Offset(1, 1));
  await tester.pump();
}

Future<void> _waitForImportDialogClosed(WidgetTester tester) => pumpUntilBusySafe(
  tester,
  () => _importDialog.evaluate().isEmpty,
  'GitHub import dialog dismissal',
);

Future<void> _waitForRepositoryPicker(WidgetTester tester) => pumpUntil(
  tester,
  () =>
      _repositoryPicker.evaluate().isNotEmpty &&
      tester.widget<SearchableSelect<int?>>(_repositoryPicker).onChanged != null,
);

Future<void> _selectRepository(WidgetTester tester, String name) async {
  await _waitForRepositoryPicker(tester);
  await _tapVisible(tester, find.byKey(const ValueKey('searchable-select-trigger')));
  final search = find.byKey(const ValueKey('searchable-select-search'));
  await pumpUntil(tester, () => search.evaluate().isNotEmpty);
  await tester.enterText(search, name);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

/// One local canvas with a selected repository and no baseline.
CanvasLibrary _savedLibrary({String name = 'Physics', CanvasDocument? document}) => CanvasLibrary(
  files: [CanvasFile(id: 'local', name: name, document: document ?? _document('saved'))],
  currentId: 'local',
  githubDestination: _destination,
);

TestLibraryStore _savedStore({String name = 'Physics', CanvasDocument? document}) =>
    TestLibraryStore.withLibrary(_savedLibrary(name: name, document: document));

/// A saved canvas whose current contents match its last confirmed commit.
TestLibraryStore _publishedStore(CanvasDocument document, {Map<String, Uint8List> attachments = const {}}) {
  final library = _savedLibrary(document: document);
  final baseline = GitHubBaseline.capture(_destination, 'Physics.canvas.json', document, attachments);
  return TestLibraryStore.withLibrary(library.replace(library.current.copyWith(githubBaseline: baseline)));
}

http.Response _rateLimited() => http.Response('rate limited', 429, headers: {'retry-after': '60'});

http.Response _ref() => _json({
  'object': {'type': 'commit', 'sha': _head},
});

Future<void> _waitForEnabledButton(WidgetTester tester, Finder finder) async {
  await pumpUntil(
    tester,
    () => finder.evaluate().isNotEmpty && tester.widget<ButtonStyleButton>(finder).onPressed != null,
  );
}

Future<void> _dismissCommitNotice(WidgetTester tester) async {
  final message = find.text(_commitBlockedNotice).first;
  final row = find.ancestor(of: message, matching: find.byType(Row)).first;
  final dismiss = find.descendant(of: row, matching: find.byTooltip('Dismiss notification'));
  await tester.ensureVisible(dismiss);
  await tester.pump();
  expect(dismiss.hitTestable(), findsOneWidget);
  await tester.tap(dismiss);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 180));
  expect(find.text(_commitBlockedNotice), findsNothing);
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
}

Future<void> _pumpWorkspace(
  WidgetTester tester,
  LibraryStore store,
  GitHubApi api, {
  void Function(Uri)? navigate,
  void Function(String url)? open,
  bool Function()? consumeCompletion,
  ThemeData? theme,
  TestAttachmentStore? attachments,
  TestProjectFiles? projectFiles,
  Future<void> Function(String)? writeClipboardText,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? buildThemeData(starlessLight),
      home: Workspace(
        libraryStore: store,
        attachmentStore: attachments ?? TestAttachmentStore(),
        projectFiles: projectFiles ?? TestProjectFiles(),
        writeClipboardText: writeClipboardText,
        githubApi: api,
        githubAppSlug: 'test-app',
        navigateGitHubAuthorization: navigate ?? (_) {},
        consumeGitHubCompletion: consumeCompletion ?? () => false,
        openGitHubLink: open ?? (_) {},
        showTitleActionWithoutHover: true,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// A browser without a GitHub session. [start] answers the request that begins authorization.
GitHubApi _signedOutApi({List<String>? requests, Future<http.Response> Function()? start}) {
  Future<http.Response> respond(http.Request request) async {
    requests?.add('${request.method} ${request.url.path}');
    return switch (request.url.path) {
      '/oauth/github/token' => _json({'error': 'no session'}, status: 401),
      '/oauth/github/start' =>
        await start?.call() ?? _json({'authorization_url': 'https://github.com/login/oauth/authorize?client_id=app'}),
      _ => _json({'error': 'not found'}, status: 404),
    };
  }

  return GitHubApi(
    mediatorUrl: Uri.parse('https://mediator.example'),
    mediatorClient: MockClient(respond),
    githubClient: MockClient(respond),
  );
}

GitHubApi _commitApi({
  Future<http.Response> Function(http.Request)? github,
  int accountId = 7,
  String accountLogin = 'owner',
  List<Map<String, Object?>>? installations,
  List<Map<String, Object?>>? repositories,
  List<String>? requests,
  int failDiscoveryCount = 0,
  http.Response Function()? logout,
}) {
  var failuresRemaining = failDiscoveryCount;
  return GitHubApi(
    mediatorUrl: Uri.parse('https://mediator.example'),
    mediatorClient: MockClient((request) async {
      if (request.url.path == '/oauth/github/token') return _json({'access_token': 'test-token', 'expires_in': 3600});
      if (request.url.path == '/session/logout' && logout != null) return logout();
      return _json({'error': 'not found'}, status: 404);
    }),
    githubClient: MockClient((request) async {
      requests?.add('${request.method} ${request.url.path}');
      if (request.url.path == '/user') return _json({'id': accountId, 'login': accountLogin});
      if (request.url.path == '/user/installations') {
        if (failuresRemaining > 0) {
          failuresRemaining--;
          return _json({'message': 'temporary'}, status: 500);
        }
        final values = installations ?? [_installation()];
        return _json({'total_count': values.length, 'installations': values});
      }
      if (request.url.path == '/user/installations/23/repositories') {
        final values = repositories ?? [_repositoryJson()];
        return _json({'total_count': values.length, 'repositories': values});
      }
      return await github?.call(request) ?? _json({'error': 'not found'}, status: 404);
    }),
  );
}

/// Serves [files] from the selected branch, next to a README that no import should read.
/// [onRead] can hold or replace the answer to the nth read of a file.
GitHubApi _importApi(
  Map<String, List<int>> files, {
  List<String>? requests,
  Future<http.Response?> Function(String path, int read)? onRead,
}) {
  final paths = {for (final entry in files.entries) _gitBlobSha(entry.value): entry.key};
  final reads = <String, int>{};
  return _commitApi(
    requests: requests,
    github: (request) async {
      if (request.url.path.endsWith('/git/ref/heads/main')) return _ref();
      if (request.url.path.endsWith('/git/trees/$_head')) {
        return _json({
          'sha': _tree,
          'truncated': false,
          'tree': [
            for (final MapEntry(:key, :value) in files.entries) _treeEntry(key, _gitBlobSha(value), value.length),
            _treeEntry('README.md', _gitBlobSha(utf8.encode('ignored')), 7),
          ],
        });
      }
      final path = paths[request.url.path.split('/').last];
      if (path == null) return _json({'error': 'not found'}, status: 404);
      final read = reads[path] = (reads[path] ?? 0) + 1;
      return await onRead?.call(path, read) ?? _rawBytes(files[path]!);
    },
  );
}

bool _isBlobRead(String request) => request.contains('/git/blobs/');

/// Records one commit and leaves its branch update pending until [confirm].
class _CommitServer {
  final requests = <String>[];
  final _branchUpdate = Completer<http.Response>();
  late final Map<String, Object?> treeBody;
  late final Map<String, Object?> commitBody;

  late final GitHubApi api = _commitApi(
    requests: requests,
    github: (request) async {
      if (request.method == 'PATCH') return await _branchUpdate.future;
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        if (request.url.path.endsWith('/git/trees')) treeBody = body;
        if (request.url.path.endsWith('/git/commits')) commitBody = body;
      }
      return _commitResponse(request);
    },
  );

  bool get updatingBranch => requests.any((request) => request.startsWith('PATCH'));

  CanvasDocument get uploaded {
    final entry = (treeBody['tree']! as List<Object?>).first! as Map<String, Object?>;
    return CanvasDocument.fromJson(jsonDecode(entry['content']! as String));
  }

  void confirm() => _branchUpdate.complete(_json({'ref': 'refs/heads/main'}));
}

http.Response _commitResponse(http.Request request) {
  final path = request.url.path;
  if (path.endsWith('/git/ref/heads/main')) return _ref();
  if (path.endsWith('/git/trees/$_head')) return _json({'sha': _tree, 'truncated': false, 'tree': <Object?>[]});
  if (request.method == 'POST' && path.endsWith('/git/blobs')) return _json({'sha': _documentBlob});
  if (request.method == 'POST' && path.endsWith('/git/trees')) return _json({'sha': _nextTree});
  if (request.method == 'POST' && path.endsWith('/git/commits')) return _json({'sha': _nextCommit});
  return _json({'error': 'not found'}, status: 404);
}

CanvasDocument _document(String markdown) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    TextElementData(
      id: 'text',
      position: Offset.zero,
      size: const Size(280, 100),
      markdown: markdown,
      style: const TextNodeStyle(fontFamily: 'ABeeZee', color: ExactColor(0xff201c1a)),
    ),
  ],
);

List<int> _encoded(String markdown) => utf8.encode(jsonEncode(_document(markdown).toJson()));

String _markdown(CanvasDocument? document) => document!.elements.whereType<TextElementData>().single.markdown;

final _imageDocument = CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [MediaElementData(id: 'image', position: Offset.zero, width: 160, url: _imagePath)],
);

Map<String, Object?> _treeEntry(String path, String sha, int size) => {
  'path': path,
  'sha': sha,
  'type': 'blob',
  'mode': '100644',
  'size': size,
};

Map<String, Object?> _installation({String permission = 'write'}) => {
  'id': 23,
  'account': {'id': 7, 'login': 'owner'},
  'html_url': 'https://github.com/settings/installations/23',
  'permissions': {'contents': permission},
};

Map<String, Object?> _repositoryJson({
  int id = 13,
  String name = 'repo',
  bool canPull = true,
  bool canPush = true,
  String defaultBranch = 'main',
}) => {
  'id': id,
  'owner': {'login': 'owner'},
  'name': name,
  'full_name': 'owner/$name',
  'private': false,
  'default_branch': defaultBranch,
  'permissions': {'pull': canPull, 'push': canPush},
  'archived': false,
  'disabled': false,
};

http.Response _json(Object value, {int status = 200}) => http.Response(
  jsonEncode(value),
  status,
  headers: const {'content-type': 'application/json'},
);

http.Response _rawBytes(List<int> bytes, {int status = 200, Map<String, String> headers = const {}}) =>
    http.Response.bytes(bytes, status, headers: {'content-type': 'application/octet-stream', ...headers});

String _gitBlobSha(List<int> bytes) =>
    sha1.convert([...utf8.encode('blob ${bytes.length}\u0000'), ...bytes]).toString();

class _FailingReadAttachmentStore extends TestAttachmentStore {
  bool holdNextRead = false;
  final readStarted = Completer<void>();
  final _pendingRead = Completer<Uint8List?>();

  void failPendingRead() => _pendingRead.completeError(StateError('Attachment preparation failed'));

  @override
  Future<Uint8List?> readIfExists(String path) {
    if (holdNextRead) {
      holdNextRead = false;
      readStarted.complete();
      return _pendingRead.future;
    }
    return super.readIfExists(path);
  }
}

class _TrackingProjectFiles extends TestProjectFiles {
  int opens = 0;
  int saves = 0;

  @override
  Future<({String name, Uint8List bytes})?> open() async {
    opens++;
    return null;
  }

  @override
  Future<bool> save(Uint8List bytes, {required String suggestedName, required String mimeType}) async {
    saves++;
    return false;
  }
}

class _DelayedAttachmentStore extends TestAttachmentStore {
  _DelayedAttachmentStore(String image) : super({image: onePixelPngBytes});

  final _result = Completer<Uint8List?>();
  bool checkStarted = false;

  void complete() => _result.complete(onePixelPngBytes);

  @override
  Future<Uint8List?> readIfExists(String path) {
    checkStarted = true;
    return _result.future;
  }
}
