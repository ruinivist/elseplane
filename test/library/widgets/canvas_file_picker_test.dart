// Checks file creation, naming, switching, and persistence failure behavior.
// Exercises the file picker through the canvas title and browser-backed UI.

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/widgets/toolbar_button.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/library/widgets/file_tree_popup.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../canvas/test_helpers.dart';

// ---------- Tests ----------

void main() {
  for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
    for (final releaseModifier in [true, false]) {
      testWidgets('$platform picker dismissal tracks modifier release: $releaseModifier', (tester) async {
        final store = TestCanvasStore(_textDocument('Original'));
        await pumpCanvas(tester, store, platform: platform);
        final modifier = platform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await tester.pumpAndSettle();
        expect(find.byType(CanvasFilePicker), findsOneWidget);
        if (releaseModifier) await tester.sendKeyUpEvent(modifier);
        await tester.tap(find.byKey(const ValueKey('file-tree-close')), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(find.byType(CanvasFilePicker), findsNothing);
        await tester.tapAt(tester.getCenter(find.byType(TextElementView)), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        final model = tester.widget<TextElementView>(find.byType(TextElementView)).resources;
        expect(model.editing, releaseModifier);
        expect(model.selected, !releaseModifier);
        if (!releaseModifier) await tester.sendKeyUpEvent(modifier);
      });
    }

    testWidgets('$platform shortcut opens while editing and Enter switches canvases', (tester) async {
      final store = _withNext(_textDocument('Original'));
      final originalId = store.library.currentId;
      await pumpCanvas(tester, store, platform: platform);
      final text = tester.widget<TextElementView>(find.byType(TextElementView));
      text.onEdit();
      await tester.pumpAndSettle();
      expect(text.resources.field.focusNode.hasFocus, isTrue);
      text.resources.field.insertPastedText(' edited');
      await pressCommand(tester, LogicalKeyboardKey.keyP, platform: platform, repeat: true);
      await tester.pumpAndSettle();
      expect(find.byType(CanvasFilePicker), findsOneWidget);
      expect(
        store.document(originalId).elements.whereType<TextElementData>().single.markdown,
        contains('edited'),
      );
      expect(text.resources.editing, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(store.library.currentId, originalId);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(store.library.currentId, 'next');
      expect(find.byType(CanvasFilePicker), findsNothing);
      expect(find.byType(TextElementView), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('keyboard open failure retains current file and picker for retry', (tester) async {
    final store = _withNext();
    final originalId = store.library.currentId;
    await pumpCanvas(tester, store);
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final diagnosticOutput = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) diagnosticOutput.add(message);
    };
    addTearDown(() {
      debugPrint = originalDebugPrint;
    });
    store.failSaves = true;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(store.library.currentId, originalId);
    expect(find.byType(CanvasFilePicker), findsOneWidget);
    expect(find.text('Could not open canvas. Your current canvas is still open.'), findsOneWidget);
    final diagnostics = diagnosticOutput.join('\n');
    expect(diagnostics, contains('Canvas file picker save failed:'));
    expect(diagnostics, contains('storage unavailable'));
    final stackTrace = diagnosticOutput.singleWhere(
      (message) => message.startsWith('Canvas file picker save stack:\n'),
    );
    expect(stackTrace, contains('library_fixtures.dart'));
    final diagnosticCount = diagnosticOutput.length;
    store.failSaves = false;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(store.library.currentId, 'next');
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(diagnosticOutput, hasLength(diagnosticCount));
    debugPrint = originalDebugPrint;
  });

  testWidgets('the picker opens while saving fails, but another canvas waits for the save', (tester) async {
    final store = _withNext();
    await pumpCanvas(tester, store);
    await tester.tap(find.byKey(const ValueKey('toolbar-text')));
    await tester.tapAt(const Offset(100, 180), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText('Unsaved');
    store.failSaves = true;
    await _open(tester);
    expect(find.byType(CanvasFilePicker), findsOneWidget);
    final next = find.byKey(const ValueKey('file-tree-node-next'));
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Could not open canvas. Your current canvas is still open.'), findsOneWidget);
    expect(tester.widget<TextElementView>(find.byType(TextElementView)).resources.data.markdown, 'Unsaved');
    store.failSaves = false;
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(store.document('only').elements.whereType<TextElementData>().single.markdown, 'Unsaved');
  });

  testWidgets('renaming a canvas that another window deleted says so and does not bring it back', (tester) async {
    final store = _withNext();
    await pumpCanvas(tester, store);
    final other = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    addTearDown(other.dispose);
    await other.load();
    await _open(tester);
    for (final announced in [false, true]) {
      await other.create(testCanvas('gone', 'Gone').entry, open: false);
      store.announce();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('file-tree-node-gone')), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'New name');
      await other.delete('gone', seen: await other.see());
      if (announced) store.announce();
      await tester.pump();
      await tester.tapAt(const Offset(790, 590));
      await tester.pumpAndSettle();
      expect(find.text('This no longer exists.'), findsOneWidget);
      expect(find.byKey(const ValueKey('file-tree-node-gone')), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(store.library.hasCanvas('gone'), isFalse);
    }
  });

  testWidgets('a canvas added elsewhere during the confirmation is not deleted with its folder', (tester) async {
    final store = TestCanvasStore.holding([testCanvas('open', 'Open'), testFolder('folder', 'Folder')]);
    await pumpCanvas(tester, store);
    final other = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    addTearDown(other.dispose);
    await other.load();
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('file-tree-node-folder')), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await other.create(testCanvas('new', 'New', parentId: 'folder').entry, open: false);
    store.announce();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('This folder changed in another window. Check it and delete it again.'), findsOneWidget);
    expect(store.library.hasCanvas('new'), isTrue);
  });

  testWidgets('naming a folder goes on when another window adds files', (tester) async {
    final store = _withNext();
    await pumpCanvas(tester, store);
    final other = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    addTearDown(other.dispose);
    await other.load();
    await _open(tester);
    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Tak');

    await other.create(testFolder('first', 'First').entry, open: false);
    store.announce();
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue, reason: 'typing must still reach the field');

    await other.create(testFolder('taken', 'Taken').entry, open: false);
    await tester.enterText(find.byType(TextField), 'Taken');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('This name is already in use'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue, reason: 'typing must still reach the field');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(store.library.files.where((file) => file.name == 'Taken'), hasLength(1));
  });

  testWidgets('switching identical documents still resets tool choice and undo', (tester) async {
    final store = _withNext();
    await pumpCanvas(tester, store);
    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pump();
    expect(tester.widget<ToolbarButton>(find.byKey(const ValueKey('toolbar-draw'))).selected, isTrue);
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('file-tree-node-next')));
    await tester.pumpAndSettle();
    expect(store.library.currentId, 'next');
    expect(tester.widget<ToolbarButton>(find.byKey(const ValueKey('toolbar-draw'))).selected, isFalse);
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(tester.widget<ToolbarButton>(find.byKey(const ValueKey('toolbar-draw'))).selected, isFalse);
  });

  testWidgets('Redo cannot bring back work of a blank canvas in the next one', (tester) async {
    final store = TestCanvasStore.empty();
    await pumpCanvas(tester, store);
    canvasSession(tester)
      ..insert(_textDocument('First').elements)
      ..undo();
    await tester.pumpAndSettle();

    await _open(tester);
    await tester.tap(find.byTooltip('New canvas'));
    await tester.pumpAndSettle();
    await _name(tester, 'Second');
    expect(find.byType(CanvasFilePicker), findsNothing);
    await pressCommand(tester, LogicalKeyboardKey.keyZ, shift: true);
    await tester.pumpAndSettle();
    expect(find.byType(TextElementView), findsNothing);
    expect(store.current.name, 'Second');
    expect(store.document().elements, isEmpty);
  });

  testWidgets('name editing keeps arrows and returns tree focus after Escape', (tester) async {
    final store = TestCanvasStore();
    await pumpCanvas(tester, store);
    await _open(tester);
    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Notes');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(store.library.files.any((file) => file.name == 'Notes'), isTrue);
    await tester.tap(find.byTooltip('New canvas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Discard');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(CanvasFilePicker), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('File tree '));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(store.library.files.any((file) => file.name == 'Discard'), isFalse);
  });

  testWidgets('creates nested canvases, renames, switches, and isolates undo', (tester) async {
    final store = TestCanvasStore(_textDocument('Original contents'));
    await pumpCanvas(tester, store);
    final originalId = store.library.currentId;
    tester.widget<TextElementView>(find.byType(TextElementView)).resources.field.insertPastedText(' edited');
    await _open(tester);
    expect(store.document().elements.whereType<TextElementData>().single.markdown, contains('edited'));

    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Notes');
    await tester.tapAt(tester.getBottomLeft(find.byType(FileTreePopup)) + const Offset(24, -12));
    await tester.pumpAndSettle();
    final folder = store.library.files.singleWhere((file) => file.isFolder);
    await tester.tap(find.text('Notes'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New canvas'));
    await _name(tester, 'Brainstorm');
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(find.byType(TextElementView), findsNothing);
    expect(store.current.parentId, folder.id);
    expect(tester.widget<CanvasTitle>(find.byType(CanvasTitle)).path, ['Notes', 'Brainstorm']);

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(find.byType(TextElementView), findsNothing);

    await _open(tester);
    final canvasId = store.library.currentId;
    await tester.tap(find.byKey(ValueKey('file-tree-node-$canvasId')), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ideas');
    await tester.tap(find.byKey(ValueKey('file-tree-node-$originalId')));
    await tester.pumpAndSettle();
    expect(store.library.file(canvasId).name, 'Ideas');
    expect(store.library.currentId, originalId);
    expect(tester.widget<TextElementView>(find.byType(TextElementView)).resources.data.markdown, contains('edited'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects duplicate names, cancels drafts, and retains failed changes', (tester) async {
    final store = TestCanvasStore();
    await pumpCanvas(tester, store);
    await _open(tester);
    await tester.tap(find.byTooltip('New canvas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Untitled');
    await tester.tapAt(const Offset(790, 590));
    await tester.pumpAndSettle();
    expect(find.text('This name is already in use'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(CanvasFilePicker), findsOneWidget);
    expect(store.library.files, hasLength(1));

    await tester.tap(find.byTooltip('New canvas'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(790, 590));
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(store.library.files, hasLength(1));

    await _open(tester);
    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(store.library.files, hasLength(1));

    store.failSaves = true;
    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Unsaved');
    await tester.tapAt(const Offset(790, 590));
    await tester.pumpAndSettle();
    expect(find.text('Could not save changes. Please try again.'), findsOneWidget);
    expect(store.library.files, hasLength(1));
    expect(find.byType(TextField), findsOneWidget);
    store.failSaves = false;
    await _name(tester, 'Saved');
    expect(store.library.files, hasLength(2));
    await tester.tap(find.text('Saved'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.library.files, hasLength(2));
    await tester.tap(find.text('Saved'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(store.library.files, hasLength(1));
    final previousId = store.library.currentId;
    await tester.tap(find.text('Untitled').last, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(store.library.currentId, isNot(previousId));
    expect(store.document().elements, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('click-away creates a canvas and preserves a clicked file selection', (tester) async {
    final store = TestCanvasStore();
    await pumpCanvas(tester, store);
    final originalId = store.library.currentId;

    await _open(tester);
    await tester.tap(find.byTooltip('New canvas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'First');
    await tester.tapAt(const Offset(790, 590));
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(store.current.name, 'First');
    final firstId = store.library.currentId;

    await _open(tester);
    await tester.tap(find.byTooltip('New canvas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Second');
    await tester.tap(find.byKey(ValueKey('file-tree-node-$originalId')));
    await tester.pumpAndSettle();
    expect(find.byType(CanvasFilePicker), findsNothing);
    expect(store.library.currentId, originalId);
    expect(store.library.files.map((file) => file.name), containsAll(['First', 'Second']));

    await _open(tester);
    await tester.tap(find.byTooltip('New canvas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('file-tree-node-$firstId')));
    await tester.pumpAndSettle();
    expect(store.current.name, 'First');
    expect(store.library.files, hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('drag moves save and failed moves keep the original tree', (tester) async {
    final store = TestCanvasStore.holding([
      testCanvas('a', 'A', document: CanvasDocument.empty()),
      testCanvas('b', 'B', document: CanvasDocument.empty()),
      testFolder('folder', 'Folder'),
    ]);
    final controller = LibraryController(
      store: store,
      attachments: Attachments(TestAttachmentStore()),
      files: TestProjectFiles(),
    );
    await controller.load();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight),
        home: Scaffold(
          body: Center(
            child: CanvasFilePicker(
              controller: controller,
            ),
          ),
        ),
      ),
    );

    Future<void> drag(String sourceId, String targetId, {bool inside = false}) async {
      final target = find.byKey(ValueKey('file-tree-node-$targetId'));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(ValueKey('file-tree-node-$sourceId'))),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      await gesture.moveTo(inside ? tester.getCenter(target) : tester.getTopLeft(target) + const Offset(30, 3));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await drag('b', 'a');
    expect(store.library.files.where((file) => file.parentId == null).map((file) => file.id), ['b', 'a', 'folder']);
    await drag('b', 'folder', inside: true);
    expect(store.library.file('b').parentId, 'folder');
    expect(find.byKey(const ValueKey('file-tree-node-b')), findsOneWidget);
    await drag('b', 'a');
    expect(store.library.file('b').parentId, isNull);
    expect(store.library.files.where((file) => file.parentId == null).map((file) => file.id), ['b', 'a', 'folder']);
    await drag('b', 'folder', inside: true);

    store.failSaves = true;
    await drag('a', 'folder', inside: true);
    expect(store.library.file('a').parentId, isNull);
    expect(find.text('Could not save changes. Please try again.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

// ---------- Helpers ----------

CanvasDocument _textDocument(String markdown) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    TextElementData(
      id: 'text',
      position: const Offset(100, 150),
      size: const Size(280, 120),
      markdown: markdown,
      style: const TextNodeStyle(fontFamily: defaultFontFamily),
    ),
  ],
);

TestCanvasStore _withNext([CanvasDocument? document]) =>
    TestCanvasStore.holding([testCanvas('only', 'Untitled', document: document), testCanvas('next', 'Next')]);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byType(CanvasTitle));
  await tester.pumpAndSettle();
}

Future<void> _name(WidgetTester tester, String value) async {
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}
