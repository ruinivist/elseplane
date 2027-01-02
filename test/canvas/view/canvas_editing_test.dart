// Verifies what opens and closes a text field and how its typing is grouped for undo.
// Exercises real fields on a mounted canvas.

import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/media_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_tool_options.dart';
import 'package:elseplane/canvas/view/element_transform_controls.dart';
import 'package:elseplane/ui/common/paste_into_field.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../test_helpers.dart';

void main() {
  // ---------- Undo grouping ----------

  // The inactive Code preview acts before the canvas sees the release, every other element after it.
  for (final next in ['empty canvas', 'shape', 'code']) {
    testWidgets('typing, then clicking $next, is one undo step', (tester) async {
      final editor = await _pump(tester);
      await clickAt(tester, _text);
      await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'typed');
      await clickAt(tester, switch (next) {
        'shape' => _shape,
        'code' => _codeBody,
        _ => _empty,
      });
      expect((editor.element('text')! as TextElementData).markdown, 'typed');
      expect(editor.controlsId, next == 'empty canvas' ? isNull : next);
      expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
      expect(_undoAll(editor), 1);
      expect((editor.element('text')! as TextElementData).markdown, 'text');
    });
  }

  testWidgets('typing in one element after another adds one step for each', (tester) async {
    final editor = await _pump(tester);
    for (final (position, texts) in [
      (_text, ['ty', 'typed']),
      (_codeBody, ['ty', 'typed']),
      (_text, ['typed ag', 'typed again']),
    ]) {
      await clickAt(tester, position);
      for (final text in texts) {
        if (position == _codeBody) {
          codeBlock(tester).controller.text = text;
        } else {
          await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), text);
        }
      }
    }
    await clickAt(tester, _empty);

    editor.undo();
    expect((editor.element('text')! as TextElementData).markdown, 'typed');
    expect((editor.element('code')! as CodeElementData).source, 'typed');
    editor.undo();
    expect((editor.element('text')! as TextElementData).markdown, 'typed');
    expect((editor.element('code')! as CodeElementData).source, 'code');
    expect(_undoAll(editor), 1);
    expect((editor.element('text')! as TextElementData).markdown, 'text');
  });

  testWidgets('switching between code source and title starts a new undo step', (tester) async {
    final editor = await _pump(tester);
    await clickAt(tester, _codeBody);
    expect(editor.editing, (id: 'code', field: EditorField.source));
    codeBlock(tester).controller.text = 'source';
    await doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('code-title-text'))));
    expect(editor.editing, (id: 'code', field: EditorField.title));
    await tester.enterText(find.byKey(const ValueKey('code-title-input')), 'title');
    await clickAt(tester, _codeBody);
    expect(editor.editing, (id: 'code', field: EditorField.source));
    codeBlock(tester).controller.text = 'source again';
    await clickAt(tester, _empty);

    (String, String) content() {
      final code = editor.element('code')! as CodeElementData;
      return (code.source, code.title);
    }

    editor.undo();
    expect(content(), ('source', 'title'));
    editor.undo();
    expect(content(), ('source', 'name'));
    expect(_undoAll(editor), 1);
    expect(content(), ('code', 'name'));
  });

  testWidgets('opening and leaving fields without typing adds no undo step', (tester) async {
    final editor = await _pump(tester);
    final document = editor.document;
    for (final position in [_text, _codeBody, _shape, _text, _empty]) {
      await clickAt(tester, position);
    }
    await _openShapeLabel(tester);
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('shape-block-handle'))));
    await clickAt(tester, _empty);
    expect(editor.document, document);
    expect(_undoAll(editor), 0);
  });

  // ---------- Opening a field ----------

  for (final (id, field) in [
    ('text', EditorField.markdown),
    ('shape', EditorField.markdown),
    ('frame', EditorField.frameName),
    ('code', EditorField.source),
    ('link', EditorField.mediaUrl),
  ]) {
    testWidgets('asking the canvas to edit $id opens its ${field.name} field', (tester) async {
      final editor = await _pump(tester);
      _input(tester).target(id).activateWithoutPress(edit: field);
      await tester.pumpAndSettle();
      expect(editor.controlsId, id);
      expect(editor.editing, (id: id, field: field));
      final key = _fields.firstWhere((entry) => entry.field == field).key;
      final focus = FocusManager.instance.primaryFocus!.context!;
      expect(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byWidget(focus.widget)), findsOneWidget);
      if (id != 'shape' && id != 'frame') return;

      TextEditingController controller() => tester
          .widget<EditableText>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText)))
          .controller;
      controller().selection = const TextSelection.collapsed(offset: 0);
      await tester.sendKeyEvent(id == 'shape' ? LogicalKeyboardKey.escape : LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(editor.editing, isNull);
      expect(find.byKey(ValueKey(key)), findsNothing);
      _input(tester).target(id).activateWithoutPress(edit: field);
      await tester.pumpAndSettle();
      expect(controller().selection, TextSelection.collapsed(offset: controller().text.length));
    });
  }

  testWidgets('activating an element opens no field', (tester) async {
    final editor = await _pump(tester);
    void activate(String id) => _input(tester).target(id).activateWithoutPress();
    for (final id in ['text', 'shape', 'frame', 'code', 'link', 'pdf']) {
      activate(id);
      await tester.pumpAndSettle();
      expect(editor.controlsId, id);
      expect(editor.editing, isNull);
    }
  });

  // ---------- Presses inside a field ----------

  // The code editor picks its desktop gestures once per process, so its own desktop test covers the source.
  for (final field in _fields.where((field) => field.field != EditorField.source)) {
    testWidgets('clicks and drags inside ${field.name} keep it open and select natively', (tester) async {
      final editor = await _pump(tester);
      await field.open(tester);
      final context = (id: field.id, field: field.field);
      expect(editor.editing, context);
      final focus = FocusManager.instance.primaryFocus;
      final input = find.descendant(of: find.byKey(ValueKey(field.key)), matching: find.byType(EditableText));
      final text = tester.getRect(input).deflate(2);
      bool selected() => !tester.widget<EditableText>(input).controller.selection.isCollapsed;

      final drag = await tester.startGesture(text.centerLeft, kind: PointerDeviceKind.mouse);
      expect(editor.editing, context);
      await drag.moveTo(text.center);
      await drag.moveTo(text.centerRight);
      await drag.up();
      await tester.pumpAndSettle();
      expect(selected(), isTrue);
      final word = field.id == 'shape' ? text.center : text.centerLeft + const Offset(8, 0);
      await tester.tapAt(word, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(selected(), isFalse);
      await doubleClickAt(tester, word);
      expect(selected(), isTrue);
      expect(editor.editing, context);
      expect(FocusManager.instance.primaryFocus, same(focus));
      await clickAt(tester, _empty);
      expect(_undoAll(editor), 0);
    });
  }

  testWidgets('the padding of a frame title belongs to its open field', (tester) async {
    final editor = await _pump(tester);
    final field = _fields.firstWhere((field) => field.id == 'frame');
    await field.open(tester);
    final tab = tester.getRect(find.byKey(const ValueKey('frame-title-input-tab')));
    await clickAt(tester, tab.centerLeft + const Offset(4, 0));
    expect(editor.editing, (id: 'frame', field: EditorField.frameName));
    await clickAt(tester, tab.bottomLeft + const Offset(1, 60));
    expect(editor.editing, isNull);
    expect(editor.controlsId, 'frame');
  });

  testWidgets('the buttons beside a media field keep its draft', (tester) async {
    final editor = await _pump(tester);
    await _openField(tester, 'link');
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), 'https://example.com/other');
    for (final button in ['media-open-link', 'media-device-picker']) {
      final press = await tester.startGesture(
        tester.getCenter(find.byKey(ValueKey(button))),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(editor.editing, (id: 'link', field: EditorField.mediaUrl));
      expect((editor.element('link')! as MediaElementData).url, _link);
      await press.cancel();
    }
  });

  // ---------- Presses outside a field ----------

  testWidgets('a click on the shape outside its label closes the label on release', (tester) async {
    final editor = await _pump(tester);
    await _openShapeLabel(tester);
    await tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'typed');
    final press = await tester.startGesture(_shapeEdge, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(editor.editing, (id: 'shape', field: EditorField.markdown));
    await press.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
    expect(editor.selectedIds, {'shape'});
    expect(_undoAll(editor), 1);
  });

  // ---------- Handles ----------

  for (final field in _fields) {
    testWidgets('dragging a handle from ${field.name} leaves the field and transforms in its own undo step', (
      tester,
    ) async {
      final editor = await _pump(tester);
      for (final (action, handle) in field.handles) {
        // Only Markdown changes size when it closes, so only there a frame during the drag matters.
        for (final frame in [if (field.field == EditorField.markdown) true, false]) {
          final reason = '$action, with a frame between $frame';
          final original = editor.element(field.id)!;
          await field.open(tester);
          await field.type?.call(tester);
          final typed = editor.element(field.id)!;
          final finder = find.byKey(ValueKey(handle));
          final start = tester.getCenter(finder);
          final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
          expect(editor.editing, (id: field.id, field: field.field), reason: reason);
          final center = _bodyCenter(tester, editor, field.id);
          await drag.moveBy(const Offset(30, 20));
          expect(editor.selectedIds, {field.id}, reason: reason);
          if (frame) await tester.pumpAndSettle();
          final settled = _bodyCenter(tester, editor, field.id);
          await drag.moveBy(const Offset(10, 20));
          await drag.up();
          await tester.pumpAndSettle();

          const delta = Offset(40, 40);
          final dragged = editor.element(field.id)!;
          switch (action) {
            case 'moving':
              expect(dragged, moveElement(typed, delta), reason: reason);
              expect(tester.getCenter(finder), offsetMoreOrLessEquals(start + delta, epsilon: 0.01), reason: reason);
            case 'resizing' when field.id == 'link':
              expect(
                (dragged as MediaElementData).width,
                greaterThan((typed as MediaElementData).width),
                reason: reason,
              );
            case 'resizing':
              expect(tester.getCenter(finder), offsetMoreOrLessEquals(start + delta, epsilon: 0.01), reason: reason);
            default:
              const first = Offset(30, 20);
              final angle =
                  (start + first - center).direction -
                  (start - center).direction +
                  (start + delta - settled).direction -
                  (start + first - settled).direction;
              expect(
                math.cos((dragged as RotatingMemberData).rotation - angle),
                moreOrLessEquals(1, epsilon: 1e-8),
                reason: reason,
              );
          }
          expect(
            FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>(),
            isNull,
            reason: reason,
          );
          expect(editor.selectedIds, {field.id}, reason: reason);
          editor.undo();
          expect(editor.element(field.id), typed, reason: reason);
          expect(_undoAll(editor), field.type == null ? 0 : 1, reason: reason);
          expect(editor.element(field.id), original, reason: reason);
          await tester.pumpAndSettle();
        }
      }
    });
  }

  testWidgets('code stays visible after a handle click ends typing, and a click resumes it', (tester) async {
    final editor = await _pump(tester);
    await clickAt(tester, _codeBody);
    await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('code-block-handle'))));
    expect(codeBlock(tester).focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.hasAnyClients, isFalse);
    await clickAt(tester, _codeBody);
    expect(codeBlock(tester).focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(editor.editing, (id: 'code', field: EditorField.source));
  });

  testWidgets('only objects that rotate have a Rotate button, and only while unlocked', (tester) async {
    final editor = await _pump(tester)
      ..insert([
        MediaElementData(id: 'empty', position: const Offset(700, 650), width: 300, url: ''),
        PenElementData(
          id: 'pen',
          position: const Offset(100, 700),
          points: const [PenPointData(Offset(4, 4), pressure: 0.5), PenPointData(Offset(40, 40), pressure: 0.5)],
          color: const ExactColor(0xff000000),
          width: 4,
        ),
        ArrowElementData(
          id: 'arrow',
          start: const Offset(300, 700),
          controls: const [Offset(400, 700)],
          end: const Offset(500, 700),
          color: const ExactColor(0xff000000),
          strokeStyle: ArrowStrokeStyle.solid,
          strokeWidth: 2,
        ),
      ]);
    final rotate = find.byWidgetPredicate(
      (widget) => widget.key.toString().contains('-block-rotate-control'),
    );
    for (final (id, rotates) in [
      ('text', true),
      ('code', true),
      ('shape', true),
      ('link', true),
      ('pdf', true),
      ('empty', false),
      ('frame', false),
      ('pen', false),
      ('arrow', false),
    ]) {
      editor.setSelection([id]);
      await tester.pumpAndSettle();
      expect(editor.controlsId, id);
      expect(find.byType(ElementTransformControls), findsOneWidget, reason: id);
      expect(rotate, rotates ? findsOneWidget : findsNothing, reason: id);
      editor.toggleLock({id});
      await tester.pumpAndSettle();
      expect(rotate, findsNothing, reason: 'locked $id');
    }
  });

  for (final (view, link, handles) in [
    (
      'a link',
      'https://example.com/other',
      ['media-block-handle', 'media-resize-handle', 'media-block-rotate-control'],
    ),
    ('an image that is not loaded', 'https://example.com/other.png', ['media-resize-handle']),
  ]) {
    for (final handle in handles) {
      testWidgets('dragging $handle only applies a typed link to $view', (tester) async {
        final editor = await _pump(tester);
        final original = editor.element('link')! as MediaElementData;
        await _openField(tester, 'link');
        await tester.enterText(find.byKey(const ValueKey('media-url-field')), link);
        expect(editor.element('link'), original);
        final drag = await _drag(tester, handle);
        await tester.pump();
        await drag.moveBy(const Offset(30, 20));
        await drag.up();
        await tester.pumpAndSettle();
        final applied = original.copyWith(url: link);
        expect(editor.element('link'), applied);
        expect(editor.controlsId, 'link');
        expect(editor.editing, isNull);

        final next = await _drag(tester, 'media-block-handle');
        await next.up();
        await tester.pumpAndSettle();
        expect(editor.element('link'), applied.copyWith(position: original.position + const Offset(60, 40)));
        editor.undo();
        expect(editor.element('link'), applied);
        expect(_undoAll(editor), 1);
        expect(editor.element('link'), original);
      });
    }
  }

  for (final typed in ['', 'https://example.com/other']) {
    testWidgets('the drag strip of an empty media panel ${typed.isEmpty ? 'drags' : 'only applies a typed link'}', (
      tester,
    ) async {
      final editor = await _pump(tester)
        ..setMediaUrl('link', '')
        ..finishOperation();
      final original = editor.element('link')! as MediaElementData;
      await _openField(tester, 'link');
      await tester.enterText(find.byKey(const ValueKey('media-url-field')), typed);
      final drag = await _drag(tester, 'media-panel-drag-strip');
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        editor.element('link'),
        typed.isEmpty ? moveElement(original, const Offset(60, 40)) : original.copyWith(url: typed),
      );
      expect(editor.editing, isNull);
      expect(editor.controlsId, 'link');
      editor.undo();
      expect(editor.element('link'), original);
    });
  }

  testWidgets('clicking the body of a link card applies a typed link without opening one', (tester) async {
    final launcher = installUrlLauncher();
    final editor = await _pump(tester);
    await _openField(tester, 'link');
    await tester.enterText(find.byKey(const ValueKey('media-url-field')), 'https://example.com/other');
    await clickAt(tester, _linkCard);
    expect((editor.element('link')! as MediaElementData).url, 'https://example.com/other');
    expect(launcher.launched, isEmpty);
    await clickAt(tester, _linkCard);
    expect(launcher.launched, ['https://example.com/other']);
  });

  testWidgets('clicking a left field before it disappears does not reopen it', (tester) async {
    final editor = await _pump(tester);
    await clickAt(tester, _text);
    // Neither click runs a frame, so the second one still reaches the editor.
    await tester.tapAt(_empty, kind: PointerDeviceKind.mouse);
    await tester.tapAt(_text, kind: PointerDeviceKind.mouse);
    FocusManager.instance.applyFocusChangesIfNeeded();
    expect(editor.controlsId, isNull);
    expect(editor.editing, isNull);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('text-markdown-editor')), findsNothing);
  });

  // ---------- Presses that are not edits ----------

  for (final field in _fields) {
    testWidgets('panning, fingers and zooming leave ${field.name} open and typing', (tester) async {
      final editor = await _pump(tester);
      final original = editor.element(field.id);
      await field.open(tester);
      final focus = FocusManager.instance.primaryFocus!;
      void expectOpen(String after) {
        expect(editor.editing, (id: field.id, field: field.field), reason: after);
        expect(editor.controlsId, field.id, reason: after);
        expect(focus.hasPrimaryFocus, isTrue, reason: after);
      }

      void type(String text) => field.field == EditorField.source
          ? codeBlock(tester).controller.text = text
          // Unlike WidgetTester.enterText, this does not give back a lost focus.
          : tester.testTextInput.enterText(text);

      final handle = tester.getCenter(find.byKey(ValueKey(field.handles.first.$2)));
      type('https://example.com/before');
      for (final position in [_shape, _text, _empty, handle]) {
        await tester.tapAt(position);
        await tester.pumpAndSettle();
        expectOpen('finger at $position');
        for (final buttons in [kSecondaryButton, kMiddleMouseButton]) {
          final offset = canvasController(tester).offset;
          final pan = await tester.startGesture(position, kind: PointerDeviceKind.mouse, buttons: buttons);
          await pan.moveBy(const Offset(30, 0));
          await pan.moveBy(const Offset(30, 0));
          expect(canvasController(tester).offset, isNot(offset));
          await pan.moveBy(const Offset(-60, 0));
          await pan.up();
          await tester.pumpAndSettle();
          expectOpen('pan with $buttons at $position');
        }
      }
      await clickAt(tester, tester.getCenter(find.byKey(const ValueKey('zoom-out'))));
      expectOpen('zoom');
      if (field.id == 'link') expect(editor.element('link'), original, reason: 'the draft is not applied yet');
      type('https://example.com/after');
      await clickAt(tester, _empty);
      expect(editor.editing, isNull);
      expect(_content(editor.element(field.id)!, field.field), 'https://example.com/after');
      expect(_undoAll(editor), 1);
      expect(editor.element(field.id), original);
    });
  }

  testWidgets('a right-click closes a field when its menu opens, not on press', (tester) async {
    final editor = await _pump(tester);
    await clickAt(tester, _text);
    final click = await tester.startGesture(_text, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
    await tester.pump();
    expect(editor.editing, (id: 'text', field: EditorField.markdown));
    await click.up();
    await tester.pumpAndSettle();
    expect(editor.editing, isNull);
    expect(editor.selectedIds, {'text'});
  });

  // ---------- Leaving a typed link ----------

  testWidgets('each link submitted with Enter is its own undo step', (tester) async {
    final editor = await _pump(tester);
    String url() => _content(editor.element('link')!, EditorField.mediaUrl);
    for (final link in ['https://example.com/a', 'https://example.com/b']) {
      await _openField(tester, 'link');
      tester.testTextInput.enterText(link);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(url(), link);
    }
    editor.undo();
    expect(url(), 'https://example.com/a');
    editor.undo();
    expect(url(), _link);
    expect(_undoAll(editor), 0);
  });

  testWidgets('a link that arrives late does not end a drag', (tester) async {
    final editor = await _pump(tester);
    await _openField(tester, 'link');
    final media = tester
        .widgetList<MediaElementView>(find.byType(MediaElementView))
        .firstWhere((view) => view.data.id == 'link')
        .resources;
    final before = (editor.element('shape')! as ShapeElementData).position;
    final drag = await tester.startGesture(_shape, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(30, 20));
    // What a slow paste does once the clipboard answers.
    pasteIntoField(media.controller, 'late');
    media.commitUrl();
    await drag.moveBy(const Offset(30, 20));
    await drag.up();
    await tester.pumpAndSettle();
    expect(media.data.url, contains('late'));
    expect((editor.element('shape')! as ShapeElementData).position, before + const Offset(60, 40));
  });

  for (final (id, field, title, locked) in [
    ('code', EditorField.title, 'code-title-text', false),
    ('pdf', EditorField.title, 'pdf-title-text', false),
    ('frame', EditorField.frameName, 'frame-name-preview', false),
    ('frame', EditorField.frameName, 'frame-name-preview', true),
  ]) {
    testWidgets('a ${locked ? 'locked ' : ''}$id title opens on a double-click and closes on Enter', (tester) async {
      final editor = await _pump(tester);
      if (locked) editor.toggleLock({id});
      await tester.pumpAndSettle();
      final position = tester.getCenter(find.byKey(ValueKey(title)));
      await clickAt(tester, position);
      expect(editor.controlsId, id);
      expect(editor.editing, isNull);

      await doubleClickAt(tester, position);
      expect(editor.editing, (id: id, field: field));
      tester.testTextInput.enterText('typed');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(editor.selectedIds, {id});
      expect(_content(editor.element(id)!, field), 'typed');
    });
  }

  for (final MapEntry(key: exit, value: leave) in <String, Future<void> Function(WidgetTester)>{
    'Escape': (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
    'choosing a tool': (tester) => tester.tap(find.byKey(const ValueKey('toolbar-shape'))),
    'opening its menu': (tester) => tester.tapAt(_linkCard, kind: PointerDeviceKind.mouse, buttons: kSecondaryButton),
    'opening Settings': (tester) => tester.tap(find.byKey(const ValueKey('settings-button'))),
    'opening Find': (tester) => pressCommand(tester, LogicalKeyboardKey.keyF),
    'another dialog': (tester) async {
      showDialog<void>(context: tester.element(find.byType(CanvasToolOptions)), builder: (_) => const SizedBox());
    },
    'another field': (tester) async => _input(tester).target('text').activateWithoutPress(edit: EditorField.markdown),
    'clicking away after scrolling it out of view': (tester) async {
      canvasController(tester).scrollBy(const Offset(20000, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-url-field')), findsNothing);
      await clickAt(tester, _empty);
    },
  }.entries) {
    testWidgets('$exit applies a typed link as one undo step', (tester) async {
      final editor = await _pump(tester);
      await _openField(tester, 'link');
      tester.testTextInput.enterText('https://example.com/other');
      await leave(tester);
      await tester.pumpAndSettle();
      expect(_content(editor.element('link')!, EditorField.mediaUrl), 'https://example.com/other');
      while ((editor.element('link')! as MediaElementData).url != _link) {
        final generation = editor.restorationGeneration;
        editor.undo();
        expect(editor.restorationGeneration, isNot(generation));
      }
      expect(_undoAll(editor), 0);
    });
  }

  testWidgets('Undo closes a link field without applying what was typed', (tester) async {
    final editor = await _pump(tester)
      ..move(['link'], const Offset(10, 0))
      ..finishOperation();
    final moved = editor.document.elements;
    await _openField(tester, 'link');
    tester.testTextInput.enterText('https://example.com/draft');
    await tester.pump();
    _input(tester).undo();
    await tester.pumpAndSettle();
    expect(editor.editing, isNull);
    expect((editor.element('link')! as MediaElementData).url, _link);
    _input(tester).redo();
    await tester.pumpAndSettle();
    expect(editor.document.elements, moved);
  });
}

// ---------- Helpers ----------

const _shapeEdge = Offset(540, 88);
const _linkCard = Offset(640, 415);
const _link = 'https://example.com/page';

typedef _Field = ({
  String name,
  String id,
  EditorField field,
  String key,
  Future<void> Function(WidgetTester tester) open,
  Future<void> Function(WidgetTester tester)? type,
  List<(String, String)> handles,
});

List<(String, String)> _handles(String type, {bool rotate = true}) => [
  ('moving', '$type-block-handle'),
  ('resizing', type == 'text' || type == 'code' ? '$type-block-resize-handle' : '$type-resize-handle'),
  if (rotate) ('rotating', '$type-block-rotate-control'),
];

/// Every kind of field, how to open it, and the handles of its element.
/// Typing a link has its own tests, because the handle press then only applies it.
final List<_Field> _fields = [
  (
    name: 'text',
    id: 'text',
    field: EditorField.markdown,
    key: 'text-markdown-editor',
    open: (tester) => clickAt(tester, _text),
    type: (tester) => tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), '# typed\n\n# lines\n\n\n'),
    handles: _handles('text'),
  ),
  (
    name: 'a shape label',
    id: 'shape',
    field: EditorField.markdown,
    key: 'text-markdown-editor',
    open: _openShapeLabel,
    type: (tester) => tester.enterText(find.byKey(const ValueKey('text-markdown-editor')), 'typed'),
    handles: _handles('shape'),
  ),
  (
    name: 'a frame title',
    id: 'frame',
    field: EditorField.frameName,
    key: 'frame-name',
    open: (tester) => doubleClickAt(tester, tester.getCenter(find.byKey(const ValueKey('frame-name-preview')))),
    type: (tester) => tester.enterText(find.byKey(const ValueKey('frame-name')), 'typed'),
    handles: _handles('frame', rotate: false),
  ),
  (
    name: 'code source',
    id: 'code',
    field: EditorField.source,
    key: 'code-block-preview-surface',
    open: (tester) => clickAt(tester, _codeBody),
    type: (tester) async => codeBlock(tester).controller.text = 'typed',
    handles: _handles('code'),
  ),
  (
    name: 'a code title',
    id: 'code',
    field: EditorField.title,
    key: 'code-title-input',
    open: (tester) => _openField(tester, 'code'),
    type: (tester) => tester.enterText(find.byKey(const ValueKey('code-title-input')), 'typed'),
    handles: _handles('code'),
  ),
  (
    name: 'a media link',
    id: 'link',
    field: EditorField.mediaUrl,
    key: 'media-url-field',
    open: (tester) => _openField(tester, 'link'),
    type: null,
    handles: _handles('media'),
  ),
  (
    name: 'a PDF title',
    id: 'pdf',
    field: EditorField.title,
    key: 'pdf-title-input',
    open: (tester) => _openField(tester, 'pdf'),
    type: (tester) => tester.enterText(find.byKey(const ValueKey('pdf-title-input')), 'typed'),
    handles: _handles('media'),
  ),
];

/// Opens a media link, which shows once its element is active, or a title.
Future<void> _openField(WidgetTester tester, String id) async {
  final String key;
  if (id == 'link') {
    key = 'media-url-field';
    canvasSession(tester).setSelection([id]);
    await tester.pumpAndSettle();
    await clickAt(tester, tester.getCenter(find.byKey(ValueKey(key))));
  } else {
    key = '$id-title-input';
    await doubleClickAt(tester, tester.getCenter(find.byKey(ValueKey('$id-title-text'))));
  }
  // WidgetTester.enterText would focus the field itself and hide a click that did not.
  final focus = FocusManager.instance.primaryFocus!.context!;
  expect(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byWidget(focus.widget)), findsOneWidget);
}

/// Where the element rotates around on screen, as it is laid out now.
Offset _bodyCenter(WidgetTester tester, EditorSession session, String id) => switch (session.element(id)!) {
  TextElementData() => tester.getCenter(find.byType(TextElementView)),
  CodeElementData(:final position, :final size) ||
  ShapeElementData(:final position, :final size) => position + size.center(Offset.zero),
  MediaElementData(:final position, :final width, :final pdf) =>
    position + Offset(width, pdf?.height ?? mediaLinkCardSize(_link, width).height) / 2,
  _ => Offset.zero,
};

String _content(CanvasElementData value, EditorField field) => switch (value) {
  TextElementData(:final markdown) => markdown,
  ShapeElementData(:final text) => text,
  FrameElementData(:final name) => name,
  CodeElementData(:final source, :final title) => field == EditorField.source ? source : title,
  MediaElementData(:final url, :final pdf) => pdf?.title ?? url,
  _ => '',
};

const _empty = Offset(620, 760);
const _text = Offset(200, 130);
const _shape = Offset(540, 130);
const _codeBody = Offset(300, 420);

Future<EditorSession> _pump(WidgetTester tester) async {
  setViewSize(tester, const Size(1400, 900));
  await pumpCanvas(
    tester,
    TestCanvasStore(
      CanvasDocument(
        background: CanvasBackgroundKind.plain,
        elements: [
          TextElementData(
            id: 'text',
            position: const Offset(100, 100),
            size: const Size(240, 120),
            markdown: 'text',
            style: const TextNodeStyle(fontFamily: 'JetBrains Mono'),
            autoArrange: false,
          ),
          ShapeElementData(
            id: 'shape',
            position: const Offset(460, 80),
            size: const Size(160, 100),
            kind: ShapeKind.ellipse,
            strokeColor: const ExactColor(0xff000000),
            strokeWidth: 2,
            text: 'label',
            fillColor: const ExactColor(0xffffffff),
            autoArrange: false,
          ),
          CodeElementData(
            id: 'code',
            position: const Offset(100, 300),
            size: const Size(400, 240),
            language: CodeLanguage.dart,
            source: 'code',
            title: 'name',
            showLineNumbers: false,
            autoArrange: false,
          ),
          const FrameElementData(
            id: 'frame',
            position: Offset(700, 150),
            size: Size(250, 150),
            name: 'frame name',
            color: ExactColor(0xff000000),
          ),
          MediaElementData(id: 'link', position: const Offset(580, 400), width: 240, url: _link, autoArrange: false),
          MediaElementData(
            id: 'pdf',
            position: const Offset(940, 440),
            width: 300,
            url: 'attachments/00000000-0000-4000-8000-000000000000.pdf',
            pdf: (title: 'pdf title', height: 200, position: initialPdfPosition),
            autoArrange: false,
          ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
  return canvasSession(tester);
}

Future<void> _openShapeLabel(WidgetTester tester) => doubleClickAt(tester, _shape);

Future<TestGesture> _drag(WidgetTester tester, String handle) async {
  final drag = await tester.startGesture(
    tester.getCenter(find.byKey(ValueKey(handle))),
    kind: PointerDeviceKind.mouse,
  );
  await drag.moveBy(const Offset(30, 20));
  await drag.moveBy(const Offset(30, 20));
  return drag;
}

CanvasInput _input(WidgetTester tester) => tester.element(find.byType(CanvasToolOptions)).read<CanvasInput>();

/// Undoes everything and returns how many steps that took.
int _undoAll(EditorSession session) {
  var steps = 0;
  while (true) {
    final before = (session.document, session.tool);
    session.undo();
    if ((session.document, session.tool) == before) return steps;
    steps++;
  }
}
