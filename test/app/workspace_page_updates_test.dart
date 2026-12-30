// Verifies which workspace changes rebuild the canvas page.

import 'package:elseplane/app/workspace.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

void main() {
  testWidgets('editing and saving the document does not rebuild the page', (tester) async {
    final store = TestLibraryStore.withLibrary(_library());
    await pumpCanvas(tester, store);
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    final element = find.byType(ShapeElementView);
    final origin = tester.getTopLeft(element);
    final drag = await tester.startGesture(tester.getCenter(element), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    var libraryNotifications = 0;
    canvasProvided<LibraryController>(tester).addListener(() => libraryNotifications++);

    final edited = await _rebuiltDuring(tester, () async {
      for (var step = 0; step < 3; step++) {
        await drag.moveBy(const Offset(20, 10));
        await tester.pump();
      }
    });
    expect(tester.getTopLeft(element), origin + const Offset(60, 30));
    expect(edited, isNot(contains(Workspace)));
    expect(edited, isNot(contains(CanvasPage)));

    await drag.up();
    await tester.pump();
    final saved = await _rebuiltDuring(tester, () => pumpPastSave(tester));
    expect(libraryNotifications, greaterThan(0));
    expect(store.persisted, session.document);
    expect(saved, isNot(contains(Workspace)));
    expect(saved, isNot(contains(CanvasPage)));
    expect(saved, isNot(contains(CanvasView)));
  });

  testWidgets('renaming or moving the open canvas updates its title and directory', (tester) async {
    await pumpCanvas(tester, TestLibraryStore.withLibrary(_library()));
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    final library = canvasProvided<LibraryController>(tester);
    List<String> title() => tester.widget<CanvasTitle>(find.byType(CanvasTitle)).path;
    String directory() => tester.widget<CanvasView>(find.byType(CanvasView)).canvasDirectory;
    expect(title(), ['Draft']);
    expect(directory(), '');

    await library.rename('canvas', 'Map');
    await tester.pump();
    expect(title(), ['Map']);
    expect(find.text('Map'), findsOneWidget);

    await library.move('canvas', parentId: 'folder');
    await tester.pump();
    expect(title(), ['Projects', 'Map']);
    expect(directory(), 'Projects');

    await library.rename('folder', 'Work');
    await tester.pump();
    expect(title(), ['Work', 'Map']);
    expect(directory(), 'Work');
    expect(canvasSession(tester), same(session));

    final unrelated = await _rebuiltDuring(tester, () async {
      await library.rename('other', 'Notes 2');
      await tester.pump();
    });
    expect(unrelated, isNot(contains(CanvasPage)));
  });
}

/// The types of the widgets that rebuild while [action] runs.
Future<Set<Type>> _rebuiltDuring(WidgetTester tester, Future<void> Function() action) async {
  final types = <Type>{};
  await observeRebuilds(tester, action, (element) => types.add(element.widget.runtimeType));
  return types;
}

CanvasLibrary _library() => CanvasLibrary(
  currentId: 'canvas',
  files: [
    const CanvasFile(id: 'folder', name: 'Projects'),
    CanvasFile(id: 'other', name: 'Notes', document: CanvasLibrary.emptyDocument),
    CanvasFile(
      id: 'canvas',
      name: 'Draft',
      document: CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          ShapeElementData(
            id: 'shape',
            kind: ShapeKind.rectangle,
            position: const Offset(200, 200),
            size: const Size(100, 80),
            strokeColor: const ExactColor(0xff000000),
            fillColor: null,
            strokeWidth: 2,
          ),
        ],
      ),
    ),
  ],
);
