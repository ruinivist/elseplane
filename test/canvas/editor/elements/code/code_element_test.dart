// Verifies code editing, rendering resources, and asynchronous workflows.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../../../test_helpers.dart';

void main() {
  for (final intoTitle in [false, true]) {
    testWidgets('${intoTitle ? 'title' : 'source'} paste ignores a disposed target', (tester) async {
      final read = Completer<Map<String, Object>>();
      _mockClipboardRead(() => read.future);
      final model = _codeModel(source: 'old tail')
        ..setSelected(value: true)
        ..setTitle('old tail');
      model.controller.selection = _replacementSelection;
      model.titleController.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
      final paste = model.paste(intoTitle: intoTitle);
      model.dispose();
      read.complete({'text': 'NEW'});
      await tester.pump();
      await paste;
      expect(intoTitle ? model.title : model.data.source, 'old tail');
    });
  }

  testWidgets('pending code paste uses live content and selection after ordinary edits', (tester) async {
    final read = Completer<Map<String, Object>>();
    _mockClipboardRead(() => read.future);
    final model = _codeModel(source: 'a long original line\nand another line');
    addTearDown(model.dispose);
    final controller = model.controller;
    final paste = model.paste();
    controller
      ..text = 'short'
      ..selection = const CodeLineSelection(baseIndex: 0, baseOffset: 1, extentIndex: 0, extentOffset: 3);
    read.complete({'text': 'NEW'});
    await tester.pump();
    await paste;
    expect(model.data.source, 'sNEWrt');
    expect(model.controller, same(controller));
  });

  testWidgets('code paste reports a current failure and permits retry', (tester) async {
    final read = Completer<Map<String, Object>>();
    _mockClipboardRead(() => read.future);
    final model = _codeModel(source: 'old tail')..setSelected(value: true);
    addTearDown(model.dispose);
    final paste = model.paste();
    final checked = expectLater(paste, throwsA(isA<PlatformException>()));
    read.completeError(PlatformException(code: 'clipboard-denied'));
    await tester.pump();
    await checked;
    expect(model.data.source, 'old tail');
    model.setSelected(value: true);
    _mockClipboardRead(() async => {'text': 'NEW'});
    model.controller.selection = _replacementSelection;
    final retry = model.paste();
    await tester.pump();
    await retry;
    expect(model.data.source, 'NEW tail');
  });

  test('title changes publish the synchronized controller and value once', () {
    final model = _codeModel();
    addTearDown(model.dispose);
    final changes = <(String, String)>[];
    model.session.documentChanges.addListener(() => changes.add((model.title, model.titleController.text)));
    model.setTitle('New title');
    expect(changes, [('New title', 'New title')]);
  });

  test('separates presentation and document changes', () {
    final model = _codeModel();
    addTearDown(model.dispose);
    var rebuilds = 0;
    var documentChanges = 0;
    model.addListener(() => rebuilds++);
    model.session.documentChanges.addListener(() => documentChanges++);

    model.setSelected(value: true);
    expect((rebuilds, documentChanges), (1, 0));

    rebuilds = 0;
    model.controller.text = 'void main() {}';
    expect((rebuilds, documentChanges), (1, 1));

    model.session.editOption<CodeElementData>('code', (code) => code.copyWith(language: CodeLanguage.python));
    expect((rebuilds, documentChanges), (2, 2));

    model.session.editOption<CodeElementData>('code', (code) => code.copyWith(background: BlockBackgroundKind.glass));
    expect((rebuilds, documentChanges), (3, 3));
    model.session.editOption<CodeElementData>('code', (code) => code.copyWith(background: BlockBackgroundKind.glass));
    expect((rebuilds, documentChanges), (3, 3));
  });

  testWidgets('active code selection drag interacts without moving or clearing the editor', (tester) async {
    final model = _codeModel(source: 'one two three four five')
      ..setSelected(value: true)
      ..session.editField((id: 'code', field: EditorField.source));
    addTearDown(model.dispose);
    var interactions = 0;
    await tester.pumpWidget(
      _codeView(
        model,
        onEdit: () => fail('Active code must not be reactivated'),
        onInteract: () => interactions++,
        onMove: (_) => fail('Editor selection must not move the block'),
      ),
    );
    await tester.pumpAndSettle();
    final start = tester.getTopLeft(find.byType(CodeEditor)) + const Offset(30, 20);
    await tester.tapAt(start, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model.focusNode.hasFocus, isTrue);
    expect(interactions, 1);
    interactions = 0;
    final mobile = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    final drag = await tester.startGesture(start, kind: mobile ? PointerDeviceKind.touch : PointerDeviceKind.mouse);
    if (mobile) await tester.pump(kLongPressTimeout + const Duration(milliseconds: 1));
    await tester.pump();
    await drag.moveBy(const Offset(50, 0));
    await tester.pump();
    await drag.moveBy(const Offset(50, 0));
    await tester.pump();
    final selection = model.controller.selection;
    expect(selection.isCollapsed, isFalse);
    await drag.up();
    await tester.pumpAndSettle();
    expect(model.controller.selection, selection);
    expect(model.focusNode.hasFocus, isTrue);
    expect(interactions, 1);
  });

  testWidgets('uncolored code repaints in a new theme', (tester) async {
    final model = _codeModel(source: 'plain words', language: CodeLanguage.plainText);
    addTearDown(model.dispose);
    final block = find.byKey(const ValueKey('code-block-surface'));
    await tester.pumpWidget(_codeView(model, theme: starlessDark));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_codeView(model));
    await tester.pumpAndSettle();
    final switched = (await tester.runAsync(() => captureImage(tester.element(block))))!;
    addTearDown(switched.dispose);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_codeView(model));
    await tester.pumpAndSettle();
    await expectLater(block, matchesReferenceImage(switched));
  });

  testWidgets('backgrounds and interaction states keep code in place, with borders when needed', (tester) async {
    final model = _codeModel(source: 'void main() {}')..setTitle('main.dart');
    model.session.editOption<CodeElementData>('code', (code) => code.copyWith(showLineNumbers: true));
    addTearDown(model.dispose);
    await tester.pumpWidget(_codeView(model));
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('code-block-surface'));
    final bounds = tester.getRect(surface);

    BorderSide border() {
      if (model.background == BlockBackgroundKind.transparent) {
        return (tester.widget<Material>(surface).shape! as RoundedRectangleBorder).side;
      }
      final edge = find.descendant(
        of: surface,
        matching: find.byWidgetPredicate((w) => w is DecoratedBox && w.position == DecorationPosition.foreground),
      );
      final decoration = tester.widget<DecoratedBox>(edge.first).decoration as BoxDecoration;
      return (decoration.border! as Border).top;
    }

    for (final background in BlockBackgroundKind.values) {
      model.session.editOption<CodeElementData>('code', (code) => code.copyWith(background: background));
      for (final (editing, selected) in [(false, false), (true, false), (false, true)]) {
        editing ? model.session.editField((id: 'code', field: EditorField.source)) : model.setSelected(value: selected);
        await tester.pumpAndSettle();
        expect(tester.getRect(surface), bounds);
        expect(tester.testTextInput.hasAnyClients, editing);
        final borderless = background == BlockBackgroundKind.transparent && !editing;
        expect(border(), borderless ? BorderSide.none : isNot(BorderSide.none));
        final filters = tester.widgetList<BackdropFilter>(find.byType(BackdropFilter));
        expect(filters.map((filter) => filter.enabled), switch (background) {
          BlockBackgroundKind.transparent => isEmpty,
          BlockBackgroundKind.card => [false, false],
          BlockBackgroundKind.glass => [true, true],
        }, reason: 'only Glass shows what is behind the title and body');
      }
    }
    model
      ..session.endTyping()
      ..setTitle('');
    await tester.pumpAndSettle();
    expect(tester.getRect(surface), bounds, reason: 'a hidden title keeps its strip');
  });

  for (final background in BlockBackgroundKind.values) {
    testWidgets('inactive ${background.name} code distinguishes editing clicks from drags', (
      tester,
    ) async {
      final model = _codeModel(source: 'first line\nsecond line')
        ..session.editOption<CodeElementData>('code', (code) => code.copyWith(background: background));
      addTearDown(model.dispose);
      var movement = Offset.zero;
      await tester.pumpWidget(
        _codeView(
          model,
          onEdit: () => model.session.editField((id: 'code', field: EditorField.source)),
          onMove: (delta) => movement += delta,
        ),
      );
      await tester.pump();
      model.controller.selection = const CodeLineSelection.collapsed(
        index: 1,
        offset: 11,
      );

      final surface = tester.getRect(
        find.byKey(const ValueKey('code-block-surface')),
      );
      final start = surface.topLeft + const Offset(40, 20);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: start);
      await mouse.down(start);
      await mouse.up();
      await tester.pump();
      await tester.pump();

      expect(model.focusNode.hasFocus, isTrue);
      expect(
        model.controller.selection,
        const CodeLineSelection.collapsed(index: 0, offset: 2),
      );

      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.text,
      );

      model.session.endTyping();
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.basic,
      );
      await mouse.removePointer();

      const delta = Offset(80, 60);
      final drag = await tester.startGesture(
        surface.topLeft + const Offset(40, 20),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(delta / 2);
      await tester.pump();
      expect(model.controller.selection.isCollapsed, isTrue);
      await drag.moveBy(delta / 2);
      await tester.pump();
      expect(model.controller.selection.isCollapsed, isTrue);
      await drag.up();
      await tester.pump();

      expect(movement, delta);
      expect(model.focusNode.hasFocus, isFalse);
      await tester.pump(const Duration(milliseconds: 600));
    });
  }
}

// ---------- Fixtures ----------

const _replacementSelection = CodeLineSelection(baseIndex: 0, baseOffset: 0, extentIndex: 0, extentOffset: 3);

void _mockClipboardRead(Future<Map<String, Object>> Function() read) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? await read() : null,
  );
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

/// Mounts one code block without a canvas. Moving fails the test unless [onMove] is set.
Widget _codeView(
  CodeEditorResources model, {
  VoidCallback? onEdit,
  VoidCallback? onInteract,
  ValueChanged<Offset>? onMove,
  ThemeDefinition theme = starlessLight,
}) => provideEditor(
  session: model.session,
  child: MaterialApp(
    theme: buildThemeData(theme),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: ListenableBuilder(
          listenable: model.session,
          builder: (context, _) => CodeElementView(
            resources: model,
            data: model.data,
            selected: model.selected,
            showControls: model.showControls,
            onActivate: () {},
            onEdit: onEdit ?? () => fail('Code must not be activated'),
            onInteract: onInteract,
            onMove: onMove ?? (_) => fail('Code must not move'),
            onChangeBoundary: () {},
          ),
        ),
      ),
    ),
  ),
);

CodeEditorResources _codeModel({String source = '', CodeLanguage language = CodeLanguage.dart}) {
  final data = CodeElementData(
    id: 'code',
    position: Offset.zero,
    size: const Size(280, 240),
    language: language,
    source: source,
    title: '',
    showLineNumbers: false,
  );
  final document = CanvasDocument(background: CanvasBackgroundKind.plain, elements: [data]);
  return CodeEditorResources(testSession(document), data);
}
