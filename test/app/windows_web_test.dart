// Checks that real browser events make a window look at the library again.

@TestOn('browser')
library;

import 'package:elseplane/app/app_platform_web.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/library/canvas_store_web.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:web/web.dart' as web;

import '../support/library_fixtures.dart';

void main() {
  test('a message between windows covers the canvas and gives it back', () async {
    final name = 'elseplane-test-${const Uuid().v4()}';
    Future<LibraryController> openWindow() async {
      // Each store has its own connection and channel, as a window does.
      final window = LibraryController(
        store: IndexedDbCanvasStore(databaseName: name),
        attachments: Attachments(TestAttachmentStore()),
        files: TestProjectFiles(),
      );
      addTearDown(window.dispose);
      await window.load();
      return window;
    }

    Future<void> heard(bool Function() condition) async {
      for (var i = 0; i < 200 && !condition(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(condition(), isTrue);
    }

    final first = await openWindow();
    await createCanvas(first, 'a', 'A');
    await createCanvas(first, 'b', 'B');
    final second = await openWindow();
    await heard(() => first.state == OpenCanvasState.taken);
    await second.openCanvas('a');
    await heard(() => first.state == OpenCanvasState.open);
    await first.delete('a', seen: await first.see());
    await heard(() => second.state == OpenCanvasState.deleted);
  });

  test('focus and a return to the page look again until the workspace closes', () {
    var returns = 0;
    final events = WorkspaceEvents(() {}, () => returns++, () {}, () => throw UnimplementedError());
    void returnToPage() {
      web.window
        ..dispatchEvent(web.Event('focus'))
        ..dispatchEvent(web.PageTransitionEvent('pageshow', web.PageTransitionEventInit(persisted: true)));
      web.document.dispatchEvent(web.Event('visibilitychange'));
    }

    returnToPage();
    expect(returns, 3);
    events.dispose();
    returnToPage();
    expect(returns, 3);
  });
}
