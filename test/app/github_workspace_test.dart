import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:elseplane/app/workspace.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:elseplane/theme/starless.dart';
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

const _head = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _tree = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _documentBlob = 'cccccccccccccccccccccccccccccccccccccccc';
const _nextTree = 'dddddddddddddddddddddddddddddddddddddddd';
const _nextCommit = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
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
      final store = TestLibraryStore(document)
        ..library = CanvasLibrary(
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
              github: (_) async => _json({'error': 'not found'}, status: 404),
            )
          : _api();
      await _pumpWorkspace(tester, store, api, navigate: (_) {}, writeClipboardText: (text) async => copied.add(text));
      if (connected) {
        await _openSync(tester);
        await _waitForRepositoryPicker(tester);
        await _closeSync(tester);
      }
      final requestsBeforeCopy = List.of(requests);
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

  testWidgets('hides GitHub actions when no API is configured', (tester) async {
    await pumpCanvas(tester, TestLibraryStore(_document('saved')));

    await _tapVisible(tester, find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    expect(find.text('Sync'), findsNothing);
    expect(find.byKey(const ValueKey('github-connect')), findsNothing);
  });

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
      navigate: (_) {},
      consumeCompletion: () {
        completionChecks++;
        return true;
      },
    );
    await _waitForRepositoryPicker(tester);
    expect(completionChecks, 1);
    expect(find.text('Connected as @canvas-user'), findsOneWidget);
    expect(find.text('Choose repository'), findsOneWidget);
    expect(find.text('Import canvases from repo?'), findsNothing);
    expect(find.text('Skip'), findsNothing);
    expect(store.library.githubDestination, isNull);
    await _selectRepository(tester, 'owner/repo');
    await _waitForEnabledButton(tester, _importButton);
    expect(find.text('Public · Default branch: main'), findsOneWidget);
    expect(store.library.githubDestination?.accountId, 17);
    expect(store.library.githubImportPromptPending, isFalse);
    expect(find.text('Import canvases from repo?'), findsNothing);
    expect(find.text('Skip'), findsNothing);
    expect(find.text('Import from GitHub'), findsOneWidget);
    expect(find.text('Import from GitHub…'), findsNothing);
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
    expect(find.text('Import canvases from repo?'), findsNothing);
    expect(find.text('Skip'), findsNothing);
    expect(completionChecks, 1);
    await _tapVisible(tester, find.byKey(const ValueKey('searchable-select-trigger')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'owner/repo'), findsOneWidget);
    expect(find.text('Choose repository'), findsNothing);
  });

  testWidgets('an expired GitHub operation exposes Connect and preserves local work', (tester) async {
    final document = _document('saved');
    final store = TestLibraryStore(document)
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'local', name: 'Physics', document: document)],
        currentId: 'local',
        githubDestination: _destination,
      );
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
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    final importButton = _importButton;
    await _waitForEnabledButton(tester, importButton);

    await _tapVisible(tester, importButton);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('Reconnect GitHub to continue.').evaluate().isNotEmpty,
      'GitHub import failure result',
    );

    expect(requests, contains('GET /repos/owner/repo/git/ref/heads/main'));
    expect(_importText('private response'), findsNothing);
    expect(_importText('Reconnect GitHub to continue.'), findsOneWidget);
    await _tapVisible(tester, _importClose);
    await _waitForEnabledButton(tester, find.byKey(const ValueKey('github-connect')));
    expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('github-connect'))).onPressed, isNotNull);
    expect(find.textContaining('Reconnect GitHub to continue.'), findsOneWidget);
    expect(find.textContaining('private response'), findsNothing);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());
    expect(store.library.current.document?.elements.whereType<TextElementData>().single.markdown, 'saved');
  });

  testWidgets('failed discovery keeps the saved destination and can be retried', (tester) async {
    final store = TestLibraryStore(_document('saved'))
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'local', name: 'Physics', document: _document('saved'))],
        currentId: 'local',
        githubDestination: _destination,
      );
    final api = _commitApi(
      failDiscoveryCount: 1,
      github: (_) async => _json({'error': 'not found'}, status: 404),
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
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
    final store = TestLibraryStore(_document('saved'))
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'local', name: 'Physics', document: _document('saved'))],
        currentId: 'local',
        githubDestination: _destination,
      );
    final api = _commitApi(
      installations: [_installation(permission: 'read')],
      repositories: [_repositoryJson(canPush: false)],
      github: (_) async => _json({'error': 'not found'}, status: 404),
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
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
      github: (_) async => _json({'error': 'not found'}, status: 404),
    );
    await _pumpWorkspace(
      tester,
      TestLibraryStore(_document('saved')),
      api,
      navigate: (_) {},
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
    final store = _FailingLibraryStore(_document('saved'))
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'local', name: 'Physics', document: _document('saved'))],
        currentId: 'local',
        githubDestination: _destination,
      );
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
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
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
    final local = _document('Local');
    final remote = _document('Remote');
    final remoteSha = _gitBlobSha(utf8.encode(jsonEncode(remote.toJson())));
    final store = TestLibraryStore(local)
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'local', name: 'Local', document: local)],
        currentId: 'local',
        githubDestination: _destination,
      );
    final requests = <String>[];
    final api = _importApi('University/Physics.canvas.json', remote, requests: requests);
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    final importButton = _importButton;
    await _waitForEnabledButton(tester, importButton);

    final beforeImport = store.library;
    await _tapVisible(tester, importButton);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('1 canvas ready to import.').evaluate().isNotEmpty,
      'GitHub import confirmation',
    );

    expect(requests, contains('GET /repos/owner/repo/git/blobs/$remoteSha'));
    expect(
      requests.where((request) => request == 'GET /user/installations/23/repositories').length,
      greaterThanOrEqualTo(2),
    );
    expect(requests.where((request) => request.contains('/git/blobs/')), hasLength(1));
    expect(_importText('Will replace'), findsNothing);
    expect(_importText('Shared images may also change'), findsNothing);
    expect(_importConfirm.hitTestable(), findsOneWidget);
    expect(store.library, same(beforeImport));
    expect(store.persisted, isNull);
    await _tapImportBarrier(tester);
    expect(_importDialog, findsOneWidget);
    expect(store.library, same(beforeImport));

    await _tapVisible(tester, _importConfirm);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('Imported 1 canvas.').evaluate().isNotEmpty,
      'repository import result',
    );

    expect(_importText('University/Physics.canvas.json'), findsNothing);
    expect(_importText('Will replace'), findsNothing);
    await _tapImportBarrier(tester);
    expect(_importDialog, findsOneWidget);
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
    expect(_importButton.hitTestable(), findsOneWidget);

    expect(store.library.currentId, 'local');
    expect(store.library.current.document?.elements.whereType<TextElementData>().single.markdown, 'Local');
    final folder = store.library.files.singleWhere((file) => file.name == 'University' && file.isFolder);
    final imported = store.library.files.singleWhere((file) => file.parentId == folder.id && file.name == 'Physics');
    expect(imported.document?.elements.whereType<TextElementData>().single.markdown, 'Remote');
    expect(store.library.githubDestination?.toJson(), _destination.toJson());

    expect(imported.githubBaseline?.path, 'University/Physics.canvas.json');
    expect(store.library.current.githubBaseline, isNull);
  });

  testWidgets('cancels collisions without writes and imports only after confirmation', (tester) async {
    const imagePath = 'attachments/00000000-0000-4000-8000-000000000000.png';
    final originalImage = Uint8List.fromList(onePixelPngBytes);
    final importedImage = Uint8List.fromList(
      base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'),
    );
    final local = _document('Local').copyWith(
      elements: [
        ..._document('Local').elements,
        MediaElementData(id: 'image', position: const Offset(100, 100), width: 160, url: imagePath),
      ],
    );
    final remote = _document('Remote').copyWith(
      elements: [
        ..._document('Remote').elements,
        MediaElementData(id: 'image', position: const Offset(100, 100), width: 160, url: imagePath),
      ],
    );
    final store = TestLibraryStore(local)
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'local', name: 'Physics', document: local)],
        currentId: 'local',
        githubDestination: _destination,
      );
    final attachments = TestAttachmentStore({imagePath: originalImage});
    store.library = store.library.copyWith(githubImportPromptPending: true);
    final api = _importApi(
      'Physics.canvas.json',
      remote,
      attachmentPath: imagePath,
      attachmentBytes: importedImage,
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {}, attachments: attachments);
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);

    final beforeImport = store.library;
    for (final cancelBy in ['button', 'close', 'escape']) {
      await _tapVisible(tester, _importButton);
      await _pumpUntilBusySafe(
        tester,
        () => _importDialog.evaluate().isNotEmpty && _importText('1 canvas ready to import.').evaluate().isNotEmpty,
        'collision confirmation',
      );
      expect(_importText('Will replace 1 local canvas:').hitTestable(), findsOneWidget);
      expect(_importText('Physics.canvas.json').hitTestable(), findsOneWidget);
      expect(_importText('Shared images may also change in other canvases.').hitTestable(), findsOneWidget);
      await _tapImportBarrier(tester);
      expect(_importDialog, findsOneWidget);
      expect(store.library, same(beforeImport));
      expect(attachments.files[imagePath], orderedEquals(originalImage));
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
      expect(attachments.files[imagePath], orderedEquals(originalImage));
    }

    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('1 canvas ready to import.').evaluate().isNotEmpty,
      'collision confirmation before import',
    );
    await _tapVisible(tester, _importConfirm);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('Imported 1 canvas.').evaluate().isNotEmpty,
      'confirmed collision import result',
    );
    expect(_importText('Physics.canvas.json'), findsNothing);
    expect(_importText('Will replace'), findsNothing);
    expect(store.library.githubImportPromptPending, isTrue);
    expect(attachments.files[imagePath], orderedEquals(importedImage));
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);

    expect(store.library.current.document, remote);
    expect(store.library.current.githubBaseline?.isFor(_destination), isTrue);
    expect(store.library.githubImportPromptPending, isTrue);
  });

  testWidgets('a canceled lazy read cannot rate-limit a newer import attempt', (tester) async {
    final store = _savedStore();
    final firstBlob = Completer<http.Response>();
    final secondBlob = Completer<http.Response>();
    final firstBlobStarted = Completer<void>();
    final secondBlobStarted = Completer<void>();
    final remoteBytes = utf8.encode(jsonEncode(_document('Remote').toJson()));
    final otherBytes = utf8.encode(jsonEncode(_document('Other').toJson()));
    final remoteSha = _gitBlobSha(remoteBytes);
    final otherSha = _gitBlobSha(otherBytes);
    var blobReads = 0;
    var remoteBlobReads = 0;
    final api = _commitApi(
      github: (request) async {
        final path = request.url.path;
        if (path.endsWith('/git/ref/heads/main')) return _ref();
        if (path.endsWith('/git/commits/$_head')) {
          return _json({
            'tree': {'sha': _tree},
          });
        }
        if (path.endsWith('/git/trees/$_tree')) {
          return _json({
            'truncated': false,
            'tree': [
              _treeEntry('New.canvas.json', remoteSha, remoteBytes.length),
              _treeEntry('Other.canvas.json', otherSha, otherBytes.length),
            ],
          });
        }
        if (path.endsWith('/git/blobs/$remoteSha')) {
          blobReads++;
          remoteBlobReads++;
          if (remoteBlobReads == 1) {
            firstBlobStarted.complete();
            return await firstBlob.future;
          }
          if (remoteBlobReads == 2) {
            secondBlobStarted.complete();
            return await secondBlob.future;
          }
          fail('Canceled import performed an unexpected additional blob read');
        }
        if (path.endsWith('/git/blobs/$otherSha')) {
          blobReads++;
          return _rawBytes(otherBytes);
        }
        return _json({'error': 'not found'}, status: 404);
      },
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () =>
          firstBlobStarted.isCompleted &&
          blobReads == 2 &&
          _importDialog.evaluate().isNotEmpty &&
          _importText('Preparing import…').evaluate().isNotEmpty,
      'first lazy GitHub blob read',
    );
    expect(_hasFocusInsideGitHubImportDialog(), isFalse);
    await _tapImportBarrier(tester);
    expect(_importDialog, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_hasFocusInsideGitHubImportDialog(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_hasFocusInsideGitHubImportDialog(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await _waitForImportDialogClosed(tester);
    expect(_importButton.hitTestable(), findsOneWidget);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    expect(store.library.current.document?.elements.whereType<TextElementData>().single.markdown, 'saved');

    await _closeSync(tester);
    final textView = find.byType(TextElementView);
    expect(textView, findsOneWidget);
    tester.widget<TextElementView>(textView).resources.insertPastedText(' usable');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(tester.widget<TextElementView>(textView).resources.node.markdown, 'saved usable');

    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () =>
          secondBlobStarted.isCompleted &&
          blobReads == 4 &&
          _importDialog.evaluate().isNotEmpty &&
          _importText('Preparing import…').evaluate().isNotEmpty,
      'retry lazy GitHub blob read',
    );
    expect(_hasFocusInsideGitHubImportDialog(), isFalse);
    final localAfterEdit = store.library;

    firstBlob.complete(http.Response('rate limited', 429, headers: {'retry-after': '60'}));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(_importDialog, findsOneWidget);
    expect(_importText('Preparing import…'), findsOneWidget);
    expect(_importText('Imported 1 canvas.'), findsNothing);
    expect(store.library, same(localAfterEdit));
    expect(blobReads, 4);

    secondBlob.complete(_rawBytes(remoteBytes));
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('2 canvases ready to import.').evaluate().isNotEmpty,
      'new import confirmation',
    );
    expect(_hasFocusInsideGitHubImportDialog(), isFalse);
    expect(store.library, same(localAfterEdit));
    expect(blobReads, 4);
    for (var tab = 0; tab < 3; tab++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_hasFocusInsideGitHubImportDialog(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('Imported 2 canvases.').evaluate().isNotEmpty,
      'new import result',
    );
    expect(_hasFocusInsideGitHubImportDialog(), isFalse);
    expect(store.library.files.any((file) => file.name == 'New'), isTrue);
    expect(store.library.files.any((file) => file.name == 'Other'), isTrue);
    expect(blobReads, 4);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_hasFocusInsideGitHubImportDialog(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await _waitForImportDialogClosed(tester);
  });

  testWidgets('a terminal read error returns before siblings and permits a fresh import', (tester) async {
    final store = _savedStore();
    final beforeImport = store.library;
    final lateSibling = Completer<http.Response>();
    final siblingStarted = Completer<void>();
    final firstBytes = utf8.encode(jsonEncode(_document('First').toJson()));
    final siblingBytes = utf8.encode(jsonEncode(_document('Sibling').toJson()));
    final firstSha = _gitBlobSha(firstBytes);
    final siblingSha = _gitBlobSha(siblingBytes);
    var firstReads = 0;
    var siblingReads = 0;
    final api = _commitApi(
      github: (request) async {
        final path = request.url.path;
        if (path.endsWith('/git/ref/heads/main')) return _ref();
        if (path.endsWith('/git/commits/$_head')) {
          return _json({
            'tree': {'sha': _tree},
          });
        }
        if (path.endsWith('/git/trees/$_tree')) {
          return _json({
            'truncated': false,
            'tree': [
              _treeEntry('A.canvas.json', firstSha, firstBytes.length),
              _treeEntry('B.canvas.json', siblingSha, siblingBytes.length),
            ],
          });
        }
        if (path.endsWith('/git/blobs/$firstSha')) {
          firstReads++;
          if (firstReads == 1) return http.Response('rate limited', 429, headers: {'retry-after': '60'});
          return _rawBytes(firstBytes);
        }
        if (path.endsWith('/git/blobs/$siblingSha')) {
          siblingReads++;
          if (siblingReads == 1) {
            siblingStarted.complete();
            return await lateSibling.future;
          }
          return _rawBytes(siblingBytes);
        }
        return _json({'error': 'not found'}, status: 404);
      },
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);

    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () =>
          siblingStarted.isCompleted &&
          _importDialog.evaluate().isNotEmpty &&
          _importText('Done').evaluate().isNotEmpty,
      'terminal GitHub blob failure while a sibling is pending',
    );
    expect(_importText('Preparing import…'), findsNothing);
    expect(store.library, same(beforeImport));
    expect(store.persisted, isNull);

    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
    lateSibling.complete(http.Response('late rate limit', 429, headers: {'retry-after': '60'}));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () =>
          firstReads == 2 &&
          siblingReads == 2 &&
          _importDialog.evaluate().isNotEmpty &&
          _importText('2 canvases ready to import.').evaluate().isNotEmpty,
      'fresh GitHub import after a late sibling rate limit',
    );
    expect(store.library, same(beforeImport));
    expect(store.persisted, isNull);

    await _tapVisible(tester, _importConfirm);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('Imported 2 canvases.').evaluate().isNotEmpty,
      'confirmed import after read failure',
    );
    expect(store.library.files.any((file) => file.name == 'A'), isTrue);
    expect(store.library.files.any((file) => file.name == 'B'), isTrue);
    expect(store.persisted, isNotNull);
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
  });

  testWidgets('keeps the import dialog open while saving and ignores dismissal', (tester) async {
    final local = _document('Local');
    final store = _DelayedLibraryStore(local)
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'local', name: 'Local', document: local)],
        currentId: 'local',
        githubDestination: _destination,
      );
    addTearDown(() {
      if (!store.releaseSave.isCompleted) store.releaseSave.complete();
    });
    final api = _importApi('New.canvas.json', _document('Remote'));
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('1 canvas ready to import.').evaluate().isNotEmpty,
      'import confirmation before delayed publication',
    );
    final beforeSave = store.library;
    expect(store.saveStarted.isCompleted, isFalse);
    await _tapVisible(tester, _importConfirm);
    await _pumpUntilBusySafe(tester, () => store.saveStarted.isCompleted, 'local import publication');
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

    store.releaseSave.complete();
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('Imported 1 canvas.').evaluate().isNotEmpty,
      'successful import after delayed publication',
    );
    expect(tester.widget<IconButton>(_importClose).onPressed, isNotNull);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
  });

  testWidgets('an empty GitHub repository shows a result without confirmation', (tester) async {
    final store = _savedStore();
    final api = _commitApi(
      github: (request) async {
        final path = request.url.path;
        if (path.endsWith('/git/ref/heads/main')) return _ref();
        if (path.endsWith('/git/commits/$_head')) {
          return _json({
            'tree': {'sha': _tree},
          });
        }
        if (path.endsWith('/git/trees/$_tree')) {
          return _json({
            'truncated': false,
            'tree': [_treeEntry('README.md', _gitBlobSha(utf8.encode('ignored')), 7)],
          });
        }
        fail('An empty import must not fetch blobs');
      },
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    final beforeImport = store.library;
    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importText('Done').evaluate().isNotEmpty,
      'empty import result',
    );
    expect(_importConfirm, findsNothing);
    expect(_importText('1 canvas ready to import.'), findsNothing);
    expect(_importText('No canvases to import.'), findsOneWidget);
    expect(store.library, same(beforeImport));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _waitForImportDialogClosed(tester);
    expect(_importButton.hitTestable(), findsOneWidget);
  });

  testWidgets('logout retries inline and the saved destination is reused after reconnect', (tester) async {
    final store = _savedStore();
    var attempts = 0;
    final api = _commitApi(
      github: (_) async => _json({'error': 'not found'}, status: 404),
      logout: () => ++attempts == 1 ? _json({'error': 'temporary'}, status: 500) : http.Response('', 204),
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    await _waitForRepositoryPicker(tester);
    await _tapVisible(tester, find.text('Log out'));
    final retry = find.widgetWithText(TextButton, 'Retry logout');
    await _waitForEnabledButton(tester, retry);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());
    await _tapVisible(tester, retry);
    await _waitForEnabledButton(tester, find.widgetWithText(FilledButton, 'Connect GitHub'));
    expect(attempts, 2);
    expect(store.library.githubDestination?.toJson(), _destination.toJson());

    await tester.pumpWidget(const SizedBox());
    await _pumpWorkspace(tester, store, api, navigate: (_) {}, consumeCompletion: () => true);
    await _waitForEnabledButton(tester, _importButton);
    expect(find.text('owner/repo'), findsOneWidget);
    expect(find.text('Import canvases from repo?'), findsNothing);
  });

  testWidgets('default branch changes require refresh and explicit reselection before importing', (tester) async {
    final store = _savedStore();
    final repositories = [_repositoryJson()];
    final api = _commitApi(
      repositories: repositories,
      github: (request) async =>
          request.url.path.endsWith('/git/ref/heads/next') ? _ref() : _json({'error': 'not found'}, status: 404),
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _openSync(tester);
    await _waitForEnabledButton(tester, _importButton);
    repositories[0] = _repositoryJson(defaultBranch: 'next');
    await _tapVisible(tester, _importButton);
    await _pumpUntilBusySafe(
      tester,
      () => _importDialog.evaluate().isNotEmpty && _importTextContaining('Refresh and reselect').evaluate().isNotEmpty,
      'default-branch import failure result',
    );
    expect(_importTextContaining('Refresh and reselect').hitTestable(), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(_importButton).onPressed, isNull);
    expect(tester.widget<SearchableSelect<int?>>(_repositoryPicker).onChanged, isNull);
    expect(store.library.githubDestination?.branch, 'main');

    await _tapVisible(tester, _importText('Done'));
    await _waitForImportDialogClosed(tester);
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
    tester.view.physicalSize = const Size(360, 340);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final opened = <Uri>[];
    await _pumpWorkspace(
      tester,
      _savedStore(),
      _commitApi(github: (_) async => _json({'error': 'not found'}, status: 404)),
      navigate: (_) {},
      open: (url) => opened.add(Uri.parse(url)),
      theme: starlessDarkThemeData,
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
    final api = _api(
      mediator: (request) {
        if (request.url.path == '/oauth/github/token') {
          return Future.value(_json({'error': 'no session'}, status: 401));
        }
        requests.add(request.url.path);
        return response.future;
      },
    );
    await _pumpWorkspace(tester, TestLibraryStore(_document('saved')), api, navigate: (uri) => navigation = uri);

    await _openSync(tester);
    final connectButton = find.byKey(const ValueKey('github-connect'));
    await _waitForEnabledButton(tester, connectButton);
    final connect = tester.widget<ButtonStyleButton>(connectButton).onPressed!;
    await _tapVisible(tester, connectButton);
    await _pumpUntilBusySafe(tester, () => requests.isNotEmpty, 'GitHub authorization request');
    connect();
    await tester.pump();
    expect(requests, ['/oauth/github/start']);

    response.complete(_json({'authorization_url': 'https://github.com/login/oauth/authorize?client_id=app'}));
    await _pumpUntilBusySafe(tester, () => navigation != null, 'authorization navigation');
    expect(navigation?.host, 'github.com');
  });

  testWidgets('failed completed-edit save prevents authorization navigation', (tester) async {
    final store = _FailingLibraryStore(_document('before'));
    var mediatorRequests = 0;
    var navigations = 0;
    final api = _api(
      mediator: (request) async {
        if (request.url.path == '/oauth/github/token') return _json({'error': 'no session'}, status: 401);
        mediatorRequests++;
        return _json({'authorization_url': 'https://github.com/login/oauth/authorize?client_id=app'});
      },
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) => navigations++);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.insertPastedText(' unsaved');
    await tester.pump();
    store.failSaves = true;

    await _openSync(tester);
    final connectButton = find.byKey(const ValueKey('github-connect'));
    await _waitForEnabledButton(tester, connectButton);
    await _tapVisible(tester, connectButton);
    await _pumpUntilBusySafe(
      tester,
      () => find.text('Could not save canvas. GitHub authorization was not started.').evaluate().isNotEmpty,
      'failed authorization save message',
    );

    expect(mediatorRequests, 0);
    expect(navigations, 0);
    expect(find.text('Could not save canvas. GitHub authorization was not started.'), findsOneWidget);
    expect(tester.widget<TextElementView>(find.byType(TextElementView)).resources.node.markdown, 'before unsaved');
    store.failSaves = false;
  });

  testWidgets('commit save failure before dialog shows a one-off error', (tester) async {
    final store = _FailingLibraryStore(_document('saved'))..library = _savedStore().library;
    final api = _commitApi(github: (_) async => _json({'error': 'not found'}, status: 404));
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _waitForEnabledButton(tester, _commitAction);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.insertPastedText(' edited');
    await tester.pump();
    store.failSaves = true;

    await _tapVisible(tester, _commitAction);
    await pumpUntil(tester, () => find.text('storage unavailable').evaluate().isNotEmpty);

    expect(find.byKey(const ValueKey('github-commit-message')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(_marker, findsOneWidget);
    store.failSaves = false;
  });

  testWidgets('saves completed edits before starting authorization', (tester) async {
    final store = TestLibraryStore(_document('before'));
    var mediatorRequests = 0;
    Uri? navigation;
    final api = _api(
      mediator: (request) async {
        if (request.url.path == '/oauth/github/token') return _json({'error': 'no session'}, status: 401);
        mediatorRequests++;
        return _json({'authorization_url': 'https://github.com/login/oauth/authorize?client_id=app'});
      },
    );
    await _pumpWorkspace(tester, store, api, navigate: (uri) => navigation = uri);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.insertPastedText(' after');
    await tester.pump();

    await _openSync(tester);
    final connectButton = find.byKey(const ValueKey('github-connect'));
    await _waitForEnabledButton(tester, connectButton);
    await _tapVisible(tester, connectButton);
    await _pumpUntilBusySafe(tester, () => navigation != null, 'authorization navigation');

    expect(store.persisted, isNotNull);
    expect(store.persisted!.elements.whereType<TextElementData>().single.markdown, 'before after');
    expect(mediatorRequests, 1);
    expect(navigation?.host, 'github.com');
  });

  testWidgets('commits and records the captured canvas, then detects later edits and reloads', (tester) async {
    final document = _document('Maths');
    final current = CanvasFile(id: 'current', name: 'Maths', document: document);
    final store = TestLibraryStore(document)
      ..library = CanvasLibrary(
        files: [
          current,
          CanvasFile(id: 'other', name: 'Physics', document: _document('other')),
        ],
        currentId: current.id,
        githubDestination: _destination,
      );
    final requests = <String>[];
    final blobBodies = <Map<String, Object?>>[];
    late Map<String, Object?> treeBody;
    late Map<String, Object?> commitBody;
    final api = _commitApi(
      requests: requests,
      github: (request) async {
        if (request.url.path.endsWith('/git/ref/heads/main')) {
          return _json({
            'object': {'type': 'commit', 'sha': _head},
          });
        }
        if (request.url.path.endsWith('/git/commits/$_head')) {
          return _json({
            'tree': {'sha': _tree},
          });
        }
        if (request.url.path.endsWith('/git/trees/$_tree')) return _json({'truncated': false, 'tree': <Object?>[]});
        if (request.method == 'POST' && request.url.path.endsWith('/git/blobs')) {
          blobBodies.add(jsonDecode(request.body) as Map<String, Object?>);
          return _json({'sha': _documentBlob});
        }
        if (request.method == 'POST' && request.url.path.endsWith('/git/trees')) {
          treeBody = jsonDecode(request.body) as Map<String, Object?>;
          return _json({'sha': _nextTree});
        }
        if (request.method == 'POST' && request.url.path.endsWith('/git/commits')) {
          commitBody = jsonDecode(request.body) as Map<String, Object?>;
          return _json({'sha': _nextCommit, 'html_url': 'https://github.com/owner/repo/commit/$_nextCommit'});
        }
        if (request.method == 'PATCH') return _json({'ref': 'refs/heads/main'});
        if (request.url.path.contains('/git/blobs/')) fail('Commit must not fetch old blob contents');
        return _json({'error': 'not found'}, status: 404);
      },
    );
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _waitForEnabledButton(tester, _commitAction);
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.insertPastedText(' edited');
    await tester.pump();

    tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller
      ..scrollBy(const Offset(60, 20))
      ..updateScalebyDelta(0.5, focalPoint: Offset.zero);
    await _tapVisible(tester, _commitAction);
    await _pumpUntilBusySafe(
      tester,
      () => find.byKey(const ValueKey('github-commit-message')).evaluate().isNotEmpty,
      'commit confirmation',
    );
    expect(find.byTooltip('Dismiss notification'), findsNothing);
    expect(find.byKey(const ValueKey('github-repository-select')), findsNothing);
    await _enterCommitMessage(tester);
    await tester.tap(_submitCommit);
    await _pumpUntilBusySafe(
      tester,
      () =>
          find.textContaining('Canvas committed to GitHub.').evaluate().isNotEmpty ||
          (find.byTooltip('Dismiss notification').evaluate().isNotEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty),
      'commit result',
    );
    expect(find.text('Canvas committed to GitHub.'), findsOneWidget);

    final uploaded =
        jsonDecode(utf8.decode(base64Decode(blobBodies.single['content']! as String))) as Map<String, Object?>;
    final uploadedElement = (uploaded['elements']! as List<Object?>).single! as Map<String, Object?>;
    final treeEntry = (treeBody['tree']! as List<Object?>).single! as Map<String, Object?>;
    expect(uploadedElement['markdown'], 'Maths edited');
    expect(uploaded['viewport'], {'x': 60, 'y': 20, 'scale': 1.5});
    expect(treeEntry['path'], 'Maths.canvas.json');
    expect(treeBody['base_tree'], _tree);
    expect(commitBody['parents'], [_head]);
    expect(requests.where((request) => request.contains('/git/blobs/')), isEmpty);
    expect(
      requests.where((request) => request == 'GET /user/installations/23/repositories').length,
      greaterThanOrEqualTo(2),
    );
    expect(find.byKey(const ValueKey('github-repository-select')), findsNothing);
    expect(store.library.current.document?.elements.whereType<TextElementData>().single.markdown, 'Maths edited');
    expect(store.library.current.githubBaseline?.path, 'Maths.canvas.json');
    expect(store.library.file('other').githubBaseline, isNull);
    expect(find.text('View commit'), findsNothing);
    expect(_marker, findsNothing);
    await tester.pump(const Duration(milliseconds: 3900));
    expect(find.text('Canvas committed to GitHub.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.text('Canvas committed to GitHub.'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pumpWorkspace(tester, store, api, navigate: (_) {}, consumeCompletion: () => true);
    await _waitForEnabledButton(tester, _importButton);
    await _closeSync(tester);
    expect(_marker, findsNothing);
    tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller.scrollBy(const Offset(15, 0));
    await tester.pump();
    expect(_marker, findsOneWidget);
    expect(store.library.current.document?.viewport, (offset: const Offset(60, 20), scale: 1.5));
    await _tapVisible(tester, _commitAction);
    await _pumpUntilBusySafe(
      tester,
      () => find.byKey(const ValueKey('github-commit-message')).evaluate().isNotEmpty,
      'pan-only commit confirmation',
    );
    await _enterCommitMessage(tester);
    await tester.tap(_submitCommit);
    await _pumpUntilBusySafe(tester, () => blobBodies.length == 2 && _marker.evaluate().isEmpty, 'pan-only commit');
    final uploadedView =
        jsonDecode(utf8.decode(base64Decode(blobBodies.last['content']! as String))) as Map<String, Object?>;
    expect(uploadedView['viewport'], {'x': 70, 'y': 20, 'scale': 1.5});
    expect(store.library.current.document?.viewport, (offset: const Offset(70, 20), scale: 1.5));
    expect(store.library.current.document?.elements.whereType<TextElementData>().single.markdown, 'Maths edited');
  });

  testWidgets('a commit preserves edits made after its capture', (tester) async {
    final store = _savedStore();
    final document = store.library.current.document!;
    final captured = document.copyWith(
      elements: [
        ...document.elements,
        MediaElementData(
          id: 'unseen-image',
          position: const Offset(10000, 10000),
          width: 160,
          url: 'attachments/00000000-0000-4000-8000-000000000000.png',
        ),
      ],
    );
    store.library = store.library.replace(store.library.current.copyWith(document: captured));
    final attachments = _FailingReadAttachmentStore();
    final projectFiles = _TrackingProjectFiles();
    final refUpdate = Completer<http.Response>();
    final requests = <String>[];
    var patches = 0;
    Map<String, Object?>? uploadedDocument;
    final api = _commitApi(
      requests: requests,
      github: (request) async {
        if (request.method == 'PATCH') {
          patches++;
          return await refUpdate.future;
        }
        if (request.method == 'POST' && request.url.path.endsWith('/git/blobs')) {
          final blob = jsonDecode(request.body) as Map<String, Object?>;
          uploadedDocument = jsonDecode(utf8.decode(base64Decode(blob['content']! as String))) as Map<String, Object?>;
        }
        return _commitResponse(request);
      },
    );
    await _pumpWorkspace(
      tester,
      store,
      api,
      navigate: (_) {},
      attachments: attachments,
      projectFiles: projectFiles,
    );
    await _waitForEnabledButton(tester, _commitAction);
    await _tapVisible(tester, _commitAction);
    await pumpUntil(tester, () => _submitCommit.evaluate().isNotEmpty);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isTrue);
    await _tapVisible(tester, find.text('Cancel'));
    await _waitForEnabledButton(tester, _commitAction);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    expect(find.byTooltip('Dismiss notification'), findsNothing);
    expect(patches, 0);
    expect(store.library.current.githubBaseline, isNull);

    await _tapVisible(tester, _commitAction);
    await pumpUntil(tester, () => _submitCommit.evaluate().isNotEmpty);
    attachments.holdNextRead = true;
    await _enterCommitMessage(tester);
    await _tapVisible(tester, _submitCommit);
    await _pumpUntilBusySafe(
      tester,
      () => attachments.readStarted.isCompleted,
      'attachment preparation',
    );
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isTrue);
    expect(patches, 0);
    attachments.failPendingRead();
    await pumpUntil(tester, () => find.text('Attachment preparation failed').evaluate().isNotEmpty);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
    expect(patches, 0);
    expect(store.library.current.githubBaseline, isNull);
    await _tapVisible(tester, find.byTooltip('Dismiss notification').first);
    await tester.pump(const Duration(milliseconds: 180));

    await _tapVisible(tester, _commitAction);
    await pumpUntil(tester, () => _submitCommit.evaluate().isNotEmpty);
    await _enterCommitMessage(tester);
    await _tapVisible(tester, _submitCommit);
    await _pumpUntilBusySafe(tester, () => patches == 1, 'branch update');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);

    final lazyCanvas = tester.widget<LazyCanvas>(find.byType(LazyCanvas));
    final originalOffset = lazyCanvas.controller.offset;
    final pan = await tester.startGesture(
      tester.getCenter(find.byType(LazyCanvas)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await pan.moveBy(const Offset(250, 200));
    await pan.up();
    await tester.pump();
    expect(lazyCanvas.controller.offset, isNot(originalOffset));

    final preview = find.byKey(const ValueKey('text-markdown-preview-surface'));
    await tester.ensureVisible(preview);
    await tester.pump();
    expect(preview.hitTestable(), findsOneWidget);
    await tester.tap(preview, kind: PointerDeviceKind.mouse);
    await tester.pump();
    final textResources = tester.widget<TextElementView>(find.byType(TextElementView)).resources;
    expect(textResources.focusNode.hasFocus, isTrue);
    await tester.showKeyboard(find.byKey(const ValueKey('text-markdown-editor')));
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'saved later');
    await tester.pump();
    expect(textResources.node.markdown, 'saved later');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(
      store.persisted?.elements.whereType<TextElementData>().first.markdown,
      'saved later',
    );
    expect(
      store.library.current.document!.elements.whereType<TextElementData>().single.markdown,
      'saved later',
    );

    final originalScale = lazyCanvas.controller.scale;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: tester.getCenter(find.byType(LazyCanvas)), scrollDelta: const Offset(0, -100)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(lazyCanvas.controller.scale, isNot(originalScale));

    final requestsBeforeRejectedActions = requests.length;
    expect(_commitAction, findsOneWidget);
    expect(tester.widget<TextButton>(_commitAction).onPressed, isNotNull);
    await _tapVisible(tester, _commitAction);
    await tester.pump();
    expect(find.byKey(const ValueKey('github-commit-message')), findsNothing);
    expect(patches, 1);
    expect(find.text(_commitBlockedNotice), findsOneWidget);
    await _dismissCommitNotice(tester);

    await tester.tapAt(tester.getCenter(find.text('Physics')), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(find.text(_commitBlockedNotice), findsOneWidget);
    await _dismissCommitNotice(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(find.text(_commitBlockedNotice), findsOneWidget);
    await _dismissCommitNotice(tester);

    await _openSync(tester);
    expect(tester.widget<ButtonStyleButton>(_importButton).onPressed, isNotNull);
    await _tapVisible(tester, _importButton);
    await tester.pump();
    expect(requests, hasLength(requestsBeforeRejectedActions));
    expect(find.text(_commitBlockedNotice), findsWidgets);
    expect(find.byTooltip('Dismiss notification').hitTestable(), findsNothing);

    final canvasTab = find.ancestor(of: find.text('Canvas').first, matching: find.byType(InkWell)).first;
    await _tapVisible(tester, canvasTab);
    await tester.pump();
    for (final action in [
      find.byKey(const ValueKey('canvas-import-button')),
      find.byKey(const ValueKey('canvas-export-button')),
      find.byKey(const ValueKey('library-export-button')),
    ]) {
      await _tapVisible(tester, action);
      await tester.pump();
      expect(find.text(_commitBlockedNotice), findsWidgets);
      expect(projectFiles.opens, 0);
      expect(projectFiles.saves, 0);
    }
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(requests, hasLength(requestsBeforeRejectedActions));

    await _tapVisible(tester, find.byKey(const ValueKey('settings-close')));
    await tester.pump();
    refUpdate.complete(_json({'ref': 'refs/heads/main'}));
    await pumpUntil(tester, () => find.text('Canvas committed to GitHub.').evaluate().isNotEmpty);
    expect(find.text('View commit'), findsNothing);
    expect(store.library.current.githubBaseline?.documentHash, GitHubBaseline.hashDocument(captured));
    expect(store.library.current.document!.elements.whereType<TextElementData>().single.markdown, 'saved later');
    expect(_marker, findsOneWidget);
    final uploadedText = (uploadedDocument!['elements']! as List<Object?>).cast<Map<String, Object?>>().singleWhere(
      (element) => element['id'] == 'text',
    );
    expect(uploadedText['markdown'], 'saved');
    expect(projectFiles.opens, 0);
    expect(projectFiles.saves, 0);
    expect(requests, hasLength(requestsBeforeRejectedActions));
    expect(find.byType(CanvasFilePicker), findsNothing);
  });

  testWidgets('a baseline save failure reports the confirmed commit without a second remote write', (tester) async {
    final store = _FailingLibraryStore(_document('saved'))..library = _savedStore().library;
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
    await _pumpWorkspace(tester, store, api, navigate: (_) {});
    await _waitForEnabledButton(tester, _commitAction);
    await _tapVisible(tester, _commitAction);
    await pumpUntil(tester, () => _submitCommit.evaluate().isNotEmpty);
    await _enterCommitMessage(tester);
    await _tapVisible(tester, _submitCommit);
    await pumpUntil(tester, () => find.textContaining('Canvas committed to GitHub.').evaluate().isNotEmpty);
    expect(find.textContaining('Canvas committed to GitHub. Could not save its local sync baseline.'), findsOneWidget);
    expect(find.text('View commit'), findsNothing);
    expect(store.library.current.githubBaseline, isNull);
    expect(_marker, findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(find.textContaining('Canvas committed to GitHub. Could not save its local sync baseline.'), findsOneWidget);
    expect(patches, 1);
    store.failSaves = false;
  });

  testWidgets('detects attachment changes without changing the document or exporting the baseline', (tester) async {
    const image = 'attachments/4ff3ef0e-c35c-48fc-8d38-78569cc5b140.png';
    final document = _document('saved').copyWith(
      elements: [
        MediaElementData(id: 'image', position: Offset.zero, width: 160, url: image),
      ],
    );
    final baseline = GitHubBaseline.capture(_destination, 'Physics.canvas.json', document, {image: onePixelPngBytes});
    final store = _savedStore();
    store.library = store.library.replace(store.library.current.copyWith(document: document, githubBaseline: baseline));
    final changedBytes = Uint8List.fromList([...onePixelPngBytes, 0]);
    final attachments = TestAttachmentStore({image: changedBytes});
    final api = _commitApi(github: (_) async => _json({'error': 'not found'}, status: 404));
    await _pumpWorkspace(tester, store, api, navigate: (_) {}, attachments: attachments);
    await _waitForEnabledButton(tester, _commitAction);
    expect(_marker, findsOneWidget);
    expect(store.library.current.document, same(document));

    final exported = await encodeTransfer(store.library, attachments, TransferScope.currentCanvas);
    final portable = jsonDecode(utf8.decode(exported.files['Physics.canvas.json']!));
    expect(portable, document.toJson());
    expect(exported.files[image], changedBytes);
  });

  testWidgets('a late attachment match cannot clear the marker on another canvas', (tester) async {
    const image = 'attachments/4ff3ef0e-c35c-48fc-8d38-78569cc5b140.png';
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [MediaElementData(id: 'image', position: Offset.zero, width: 160, url: image)],
    );
    final baseline = GitHubBaseline.capture(_destination, 'Physics.canvas.json', document, {image: onePixelPngBytes});
    final store = _savedStore();
    store.library = CanvasLibrary(
      files: [
        store.library.current.copyWith(document: document, githubBaseline: baseline),
        CanvasFile(id: 'other', name: 'Chemistry', document: _document('other')),
      ],
      currentId: store.library.currentId,
      githubDestination: _destination,
    );
    final attachments = _DelayedAttachmentStore(image);
    final api = _commitApi(github: (_) async => _json({'error': 'not found'}, status: 404));
    await _pumpWorkspace(tester, store, api, navigate: (_) {}, attachments: attachments);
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
    final document = _document('Maths');
    final store = TestLibraryStore(document)
      ..library = CanvasLibrary(
        files: [CanvasFile(id: 'current', name: 'Maths', document: document)],
        currentId: 'current',
        githubDestination: _destination,
      );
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
    await _pumpWorkspace(tester, store, api, navigate: (_) {}, open: (url) => opened = url);
    await _waitForEnabledButton(tester, _commitAction);

    for (var attempt = 1; attempt <= 2; attempt++) {
      await _tapVisible(tester, _commitAction);
      await _pumpUntilBusySafe(
        tester,
        () => find.byKey(const ValueKey('github-commit-message')).evaluate().isNotEmpty,
        'commit confirmation $attempt',
      );
      await _enterCommitMessage(tester);
      await tester.tap(_submitCommit);
      await _pumpUntilBusySafe(
        tester,
        () => find.textContaining('may have succeeded').evaluate().isNotEmpty,
        'uncertain result $attempt',
      );
      expect(find.textContaining('duplicate commit'), findsOneWidget);
      expect(find.text('Check GitHub'), findsOneWidget);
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
final Finder _importButton = find.byKey(const ValueKey('github-import'));
final Finder _importDialog = find.byKey(const ValueKey('github-import-dialog'));
final Finder _importClose = find.byKey(const ValueKey('github-import-close'));
final Finder _importConfirm = find.descendant(
  of: _importDialog,
  matching: find.text('Import canvases'),
);
final Finder _marker = find.text('*');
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

Future<void> _closeSync(WidgetTester tester) async {
  await _tapVisible(tester, find.byKey(const ValueKey('settings-close')));
  await tester.pumpAndSettle();
}

Finder _importText(String text) => find.descendant(of: _importDialog, matching: find.text(text));

Finder _importTextContaining(String text) => find.descendant(of: _importDialog, matching: find.textContaining(text));

bool _hasFocusInsideGitHubImportDialog() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<SurfaceDialog>()?.key == const ValueKey('github-import-dialog');
}

Future<void> _tapImportBarrier(WidgetTester tester) async {
  await tester.tapAt(const Offset(1, 1));
  await tester.pump();
}

Future<void> _waitForImportDialogClosed(WidgetTester tester) => _pumpUntilBusySafe(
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

TestLibraryStore _savedStore() {
  final document = _document('saved');
  return TestLibraryStore(document)
    ..library = CanvasLibrary(
      files: [CanvasFile(id: 'local', name: 'Physics', document: document)],
      currentId: 'local',
      githubDestination: _destination,
    );
}

http.Response _ref() => _json({
  'object': {'type': 'commit', 'sha': _head},
});

Future<void> _pumpUntilBusySafe(WidgetTester tester, bool Function() done, String description) async {
  await tester.runAsync(() async {
    final elapsed = Stopwatch()..start();
    while (!done() && elapsed.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
    }
  });
  if (!done()) {
    final visibleText = find
        .byType(Text)
        .evaluate()
        .map((element) => (element.widget as Text).data)
        .whereType<String>()
        .join(' | ');
    fail('Did not reach $description. Import dialog: ${_importDialog.evaluate().isNotEmpty}; text: $visibleText');
  }
}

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

Future<void> _enterCommitMessage(WidgetTester tester) => tester.enterText(
  find.byKey(const ValueKey('github-commit-message')),
  'Update canvas',
);

Future<void> _pumpWorkspace(
  WidgetTester tester,
  LibraryStore store,
  GitHubApi api, {
  required void Function(Uri) navigate,
  void Function(String url)? open,
  bool Function()? consumeCompletion,
  ThemeData? theme,
  TestAttachmentStore? attachments,
  TestProjectFiles? projectFiles,
  Future<void> Function(String)? writeClipboardText,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? starlessLightThemeData,
      home: Workspace(
        libraryStore: store,
        attachmentStore: attachments ?? TestAttachmentStore(),
        projectFiles: projectFiles ?? TestProjectFiles(),
        writeClipboardText: writeClipboardText,
        githubApi: api,
        githubAppSlug: 'test-app',
        navigateGitHubAuthorization: navigate,
        consumeGitHubCompletion: consumeCompletion ?? () => false,
        openGitHubLink: open ?? (_) {},
        showTitleActionWithoutHover: true,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

GitHubApi _api({
  Future<http.Response> Function(http.Request)? github,
  Future<http.Response> Function(http.Request)? mediator,
}) => GitHubApi(
  mediatorUrl: Uri.parse('https://mediator.example'),
  mediatorClient: MockClient(
    mediator ??
        (request) async => request.url.path == '/oauth/github/token'
            ? _json({'error': 'no session'}, status: 401)
            : _json({'error': 'not found'}, status: 404),
  ),
  githubClient: MockClient(github ?? (_) async => _json({'error': 'not found'}, status: 404)),
);

GitHubApi _commitApi({
  required Future<http.Response> Function(http.Request) github,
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
      if (request.url.path == '/oauth/github/token') return _json({'access_token': 'test-token'});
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
      return await github(request);
    }),
  );
}

GitHubApi _importApi(
  String path,
  CanvasDocument document, {
  List<String>? requests,
  String? attachmentPath,
  Uint8List? attachmentBytes,
}) {
  final bytes = utf8.encode(jsonEncode(document.toJson()));
  final documentSha = _gitBlobSha(bytes);
  final attachmentSha = attachmentBytes == null ? null : _gitBlobSha(attachmentBytes);
  final ignoredBytes = utf8.encode('ignored');
  return _commitApi(
    requests: requests,
    github: (request) async {
      final pathRequested = request.url.path;
      if (pathRequested.endsWith('/git/ref/heads/main')) return _ref();
      if (pathRequested.endsWith('/git/commits/$_head')) {
        return _json({
          'tree': {'sha': _tree},
        });
      }
      if (pathRequested.endsWith('/git/trees/$_tree')) {
        return _json({
          'truncated': false,
          'tree': [
            _treeEntry(path, documentSha, bytes.length),
            if (attachmentPath != null) _treeEntry(attachmentPath, attachmentSha!, attachmentBytes!.length),
            _treeEntry('README.md', _gitBlobSha(ignoredBytes), ignoredBytes.length),
          ],
        });
      }
      if (pathRequested.endsWith('/git/blobs/$documentSha')) return _rawBytes(bytes);
      if (attachmentSha != null && pathRequested.endsWith('/git/blobs/$attachmentSha')) {
        return _rawBytes(attachmentBytes!);
      }
      return _json({'error': 'not found'}, status: 404);
    },
  );
}

http.Response _commitResponse(http.Request request) {
  final path = request.url.path;
  if (path.endsWith('/git/ref/heads/main')) return _ref();
  if (path.endsWith('/git/commits/$_head')) {
    return _json({
      'tree': {'sha': _tree},
    });
  }
  if (path.endsWith('/git/trees/$_tree')) return _json({'truncated': false, 'tree': <Object?>[]});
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
      width: 280,
      height: 100,
      markdown: markdown,
      style: const TextNodeStyle(fontFamily: 'ABeeZee', color: Color(0xff201c1a)),
    ),
  ],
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

class _FailingLibraryStore extends TestLibraryStore {
  _FailingLibraryStore(super.initial);

  bool failSaves = false;

  @override
  Future<void> save(CanvasLibrary snapshot, {required CanvasLibrary? previous}) async {
    if (failSaves) throw StateError('storage unavailable');
    await super.save(snapshot, previous: previous);
  }
}

class _DelayedLibraryStore extends TestLibraryStore {
  _DelayedLibraryStore(super.initial);

  final saveStarted = Completer<void>();
  final releaseSave = Completer<void>();
  var _holdNextSave = true;

  @override
  Future<void> save(CanvasLibrary snapshot, {required CanvasLibrary? previous}) async {
    if (_holdNextSave) {
      _holdNextSave = false;
      saveStarted.complete();
      await releaseSave.future;
    }
    await super.save(snapshot, previous: previous);
  }
}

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
