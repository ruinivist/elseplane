// Checks what a window shows while another window has its canvas, and how the canvas comes back.

import 'dart:async';

import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/attachments/media_files.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_clipboard_payload.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

final Finder _opened = find.text('This canvas was opened in another window.');
final Finder _deleted = find.text('This canvas was deleted in another window.');
final Finder _useHere = find.widgetWithText(FilledButton, 'Use here');
final Finder _chooseCanvas = find.text('Choose canvas');
final Finder _picker = find.byType(CanvasFilePicker);

// ---------- Tests ----------

void main() {
  testWidgets('the keyboard alone takes the canvas back, and Undo still works', (tester) async {
    final (store, other) = await _twoWindows(tester);
    final session = canvasSession(tester)..delete(['text']);
    await pumpPastSave(tester);
    await _take(tester, store, other);
    expect(_opened, findsOneWidget);

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    await pressCommand(tester, LogicalKeyboardKey.keyP);
    expect(session.document.elements, isEmpty);
    expect(_picker, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_opened, findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_opened, findsNothing);
    expect(canvasSession(tester), same(session));
    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    await pumpPastSave(tester);
    expect(store.document('a').elements, hasLength(1));
  });

  testWidgets('a canvas that cannot be taken back stays covered and says so', (tester) async {
    final (store, other) = await _twoWindows(tester);
    await _take(tester, store, other);
    store.failSaves = true;
    await tester.tap(_useHere);
    await tester.pumpAndSettle();
    expect(_opened, findsOneWidget);
    expect(find.text('Could not open canvas. Please try again.'), findsOneWidget);
    store.failSaves = false;
    await tester.tap(_useHere);
    await tester.pumpAndSettle();
    expect(_opened, findsNothing);
  });

  testWidgets('Choose canvas returns to the cover until a canvas is chosen', (tester) async {
    final (store, other) = await _twoWindows(tester);
    await _take(tester, store, other);
    await tester.tap(_chooseCanvas);
    await tester.pumpAndSettle();
    expect(_picker, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('file-tree-close')));
    await tester.pumpAndSettle();
    expect(_picker, findsNothing);
    expect(_opened, findsOneWidget);

    for (final id in ['a', 'b']) {
      await tester.tap(_chooseCanvas);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('file-tree-node-$id')));
      await tester.pumpAndSettle();
      expect(_picker, findsNothing);
      expect(_opened, findsNothing);
      expect(store.library.currentId, id);
      expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
      if (id == 'a') await _take(tester, store, other);
    }
  });

  testWidgets('a deleted canvas only offers another one', (tester) async {
    final (store, other) = await _twoWindows(tester);
    await _take(tester, store, other);
    await other.delete('a', seen: await other.see());
    store.announce();
    await tester.pumpAndSettle();
    expect(_deleted, findsOneWidget);
    expect(_useHere, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_picker, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('file-tree-node-b')));
    await tester.pumpAndSettle();
    expect(_deleted, findsNothing);
  });

  testWidgets('the cover waits behind an open picker and leaves by itself', (tester) async {
    final (store, other) = await _twoWindows(tester);
    await tester.tap(find.byType(CanvasTitle));
    await tester.pumpAndSettle();
    await _take(tester, store, other);
    expect(_opened, findsNothing);
    await tester.tap(find.byKey(const ValueKey('file-tree-close')));
    await tester.pumpAndSettle();
    expect(_opened, findsOneWidget);

    await other.openCanvas('b');
    store.announce();
    await tester.pumpAndSettle();
    expect(_opened, findsNothing);
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
  });

  testWidgets('a drag ends when the canvas is lost, and its work opens as a copy', (tester) async {
    final (store, other) = await _twoWindows(tester);
    final original = store.saved['documents/a'];
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(TextElementView)),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(30, 0));
    await tester.pump();
    await _take(tester, store, other);
    final moved = (canvasSession(tester).document.elements.single as TextElementData).position;
    await drag.moveBy(const Offset(30, 0));
    await drag.up();
    await pumpPastSave(tester);

    expect(find.byType(CanvasTitle), findsOneWidget);
    expect(tester.widget<CanvasTitle>(find.byType(CanvasTitle)).path, ['A copy']);
    expect(
      find.text('This canvas was opened in another window. Your unsaved changes are in “A copy”.'),
      findsOneWidget,
    );
    expect(moved.dx, greaterThan(150));
    final copy = store.document(store.library.canvasPaths['A copy.canvas.json']);
    expect((copy.elements.single as TextElementData).position, moved);
    expect(store.saved['documents/a'], original);
  });

  testWidgets('a typed link is kept in the copy', (tester) async {
    final (store, other) = await _twoWindows(
      tester,
      MediaElementData(id: 'media', position: const Offset(150, 200), width: 280, url: ''),
    );
    canvasSession(tester).editField((id: 'media', field: EditorField.mediaUrl));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), 'example.com');
    await pumpPastSave(tester);
    expect((canvasSession(tester).document.elements.single as MediaElementData).url, isEmpty);
    await _take(tester, store, other);
    await pumpPastSave(tester);
    final copy = store.document(store.library.canvasPaths['A copy.canvas.json']);
    expect((copy.elements.single as MediaElementData).url, 'example.com');
  });

  testWidgets('a paste that finishes behind the cover is dropped', (tester) async {
    final read = Completer<CanvasClipboardSnapshot>();
    final (store, other) = await _twoWindows(tester, null, () => read.future);
    final saved = store.saved;
    await pressCommand(tester, LogicalKeyboardKey.keyV);
    await _take(tester, store, other);
    read.complete((text: encodeCanvasClipboard([_text('pasted')]), file: null));
    await pumpPastSave(tester);
    await tester.tap(_useHere);
    await pumpPastSave(tester);
    await tester.pumpAndSettle();
    expect(canvasSession(tester).document.elements, hasLength(1));
    expect(store.saved, saved);
  });

  testWidgets('an import that finishes behind the cover leaves it in place', (tester) async {
    final files = _ImportFiles(
      await _zip({'New.canvas.json': CanvasDocument.empty()}),
    );
    final store = _store(_text('Original'));
    await pumpElseplaneApp(tester, libraryStore: store, projectFiles: files);
    final other = await _window(store, load: false);
    await tester.tap(find.byKey(const ValueKey('settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('canvas-import-button')));
    await tester.pumpAndSettle();
    await _take(tester, store, other);
    files.chosen.complete();
    await pumpUntil(tester, () => find.text('Done').evaluate().isNotEmpty);
    expect(find.text('Imported 1 canvas.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsNothing);
    expect(_opened, findsOneWidget);
    await tester.tap(_useHere);
    await tester.pumpAndSettle();
    expect(tester.widget<CanvasPage>(find.byType(CanvasPage)).blocked, isFalse);
  });
}

// ---------- Fixtures ----------

TextElementData _text(String markdown) => TextElementData(
  id: 'text',
  position: const Offset(150, 200),
  size: const Size(280, 120),
  markdown: markdown,
  style: const TextNodeStyle(fontFamily: defaultFontFamily),
);

TestCanvasStore _store(CanvasElementData element) => TestCanvasStore.holding([
  testCanvas(
    'a',
    'A',
    document: CanvasDocument(background: CanvasBackgroundKind.plain, elements: [element]),
  ),
  testCanvas('b', 'B'),
]);

Future<LibraryController> _window(TestCanvasStore store, {bool load = true}) async {
  final window = LibraryController(
    store: store,
    attachments: Attachments(TestAttachmentStore()),
    files: TestProjectFiles(),
  );
  addTearDown(window.dispose);
  if (load) await window.load();
  return window;
}

/// The app on canvas A, and a second window on canvas B.
Future<(TestCanvasStore, LibraryController)> _twoWindows(
  WidgetTester tester, [
  CanvasElementData? element,
  Future<CanvasClipboardSnapshot> Function()? readClipboard,
]) async {
  final store = _store(element ?? _text('Original'));
  await pumpCanvas(tester, store, readClipboard: readClipboard);
  return (store, await _window(store, load: false));
}

/// Opens canvas A in the other window, which the app hears of.
Future<void> _take(WidgetTester tester, TestCanvasStore store, LibraryController other) async {
  if (other.openId == 'a') await other.openCanvas('b');
  await other.openCanvas('a');
  store.announce();
  await tester.pumpAndSettle();
}

Future<Uint8List> _zip(Map<String, CanvasDocument> canvases) async => encodeTransferZip(
  await encodeTransfer((documents: canvases, directories: const {}), Attachments(TestAttachmentStore())),
);

class _ImportFiles extends TestProjectFiles {
  _ImportFiles(this.bytes);

  final Uint8List bytes;
  final chosen = Completer<void>();

  @override
  Future<({String name, Uint8List bytes})?> open() async {
    await chosen.future;
    return (name: 'library.elseplane.zip', bytes: bytes);
  }
}
