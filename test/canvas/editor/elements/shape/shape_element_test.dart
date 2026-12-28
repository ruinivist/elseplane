// Verifies persisted shape hit targets, options, and controls.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/canvas/geometry/shape_geometry.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/ui/common/color_picker.dart';
import 'package:elseplane/ui/common/discrete_slider.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../test_helpers.dart';

void main() {
  testWidgets('label options appear while editing and preserve the editor, style, and bounds', (tester) async {
    final original = _stylingShape();
    final store = await _pumpShape(tester, original);
    final shape = find.byType(ShapeElementView);
    await _doubleClick(tester, tester.getCenter(shape));
    final resources = tester.widget<ShapeElementView>(shape).resources;
    final editor = find.byKey(const ValueKey('shape-text-editor'));
    final size = find.byKey(const ValueKey('shape-label-size-select'));
    final color = find.byKey(const ValueKey('shape-label-color'));
    expect(size, findsNothing);
    await tester.enterText(editor, '   ');
    await tester.pumpAndSettle();
    expect(size, findsNothing);
    await tester.enterText(editor, 'Label');
    resources.controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pumpAndSettle();
    expect(size, findsOneWidget);
    expect(find.byKey(const ValueKey('shape-label-font-select')), findsOneWidget);
    expect(tester.widget<TextField>(editor).style!.fontSize, 13);
    expect(tester.widget<TextField>(editor).style!.color, original.strokeColor);

    final trigger = find.descendant(of: size, matching: find.byKey(const ValueKey('select-trigger')));
    await tester.ensureVisible(trigger);
    await tester.tap(trigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(resources.focusNode.hasFocus, isTrue);
    expect(resources.controller.selection, const TextSelection.collapsed(offset: 2));
    expect(tester.widget<TextField>(editor).style!.fontSize, 14);

    const custom = Color(0xff0000ff);
    tester.widget<ColorControl>(color).onChanged(custom);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(editor).style!.color, custom);
    await tester.enterText(editor, '');
    await tester.pumpAndSettle();
    expect(color, findsNothing);
    await tester.enterText(editor, 'Retyped');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(editor).style!.color, custom);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('shape-text-preview'));
    var style = tester.widget<Text>(preview).style!;
    expect(style.fontSize, 14);
    expect(style.color, custom);
    resources.session.setShapeOptions(original.id, strokeColor: Colors.red);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(preview).style!.color, custom);
    final reset = find.widgetWithText(TextButton, 'Use outline color');
    await tester.ensureVisible(reset);
    await tester.tap(reset, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    resources.session.setSelection([original.id]);
    await tester.pumpAndSettle();
    style = tester.widget<Text>(preview).style!;
    expect(style.color, Colors.red);
    expect(style.fontSize, 14);
    expect(resources.data.size, original.size);
    await pumpPastSave(tester);
    expect((store.persisted!.elements.single as ShapeElementData).labelFontSize, 14);
  });

  testWidgets('clearing a label invalidates a pending font choice before retyping', (tester) async {
    final shape = _stylingShape().copyWith(text: 'Label');
    final model = _shapeFixture(shape);
    final session = model.session..setActive(shape.id);
    final first = Completer<void>();
    final second = Completer<void>();
    await tester.pumpWidget(
      provideEditor(
        session: session,
        child: MaterialApp(
          theme: starlessLightThemeData,
          home: Scaffold(
            body: testToolOptions(loadFont: (family) => family == 'Abel' ? first.future : second.future),
          ),
        ),
      ),
    );
    void choose(String family) =>
        tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged!(family);
    choose('Abel');
    session
      ..setShapeText(shape.id, '')
      ..setShapeText(shape.id, 'New label');
    await tester.pump();
    choose('ABeeZee');
    await tester.pump();
    first.complete();
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect((session.element(shape.id)! as ShapeElementData).labelFontFamily, isNull);
    second.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect((session.element(shape.id)! as ShapeElementData).labelFontFamily, 'ABeeZee');
  });

  testWidgets('choosing the shown label style again keeps typing in one undo step', (tester) async {
    final original = _stylingShape().copyWith(text: 'Label');
    await _pumpShape(tester, original);
    await _doubleClick(tester, tester.getCenter(find.byType(ShapeElementView)));
    final session = canvasSession(tester);
    final editor = find.byKey(const ValueKey('shape-text-editor'));
    final size = find.byWidgetPredicate((widget) => widget is Select<double>);
    String text() => (session.element(original.id)! as ShapeElementData).text;

    await tester.enterText(editor, 'Label one');
    await tester.pumpAndSettle();
    tester.widget<Select<double>>(size).onChanged!(13);
    await tester.pumpAndSettle();
    await tester.enterText(editor, 'Label one two');
    await tester.pumpAndSettle();
    expect(session.editing, (id: original.id, field: EditorField.shapeText));
    session.undo();
    await tester.pumpAndSettle();
    expect(text(), 'Label');

    session.redo();
    await tester.pumpAndSettle();
    expect(text(), 'Label one two');
    await pumpPastSave(tester);
  });

  testWidgets('font search and custom label color take focus without closing the shape editor', (tester) async {
    final original = _stylingShape().copyWith(text: 'Label', labelFontFamily: 'Missing saved font');
    await _pumpShape(tester, original);
    final shape = find.byType(ShapeElementView);
    await _doubleClick(tester, tester.getCenter(shape));
    final resources = tester.widget<ShapeElementView>(shape).resources;
    final editor = find.byKey(const ValueKey('shape-text-editor'));
    resources.controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();

    final font = find.byKey(const ValueKey('shape-label-font-select'));
    final fontTrigger = find.descendant(of: font, matching: find.byKey(const ValueKey('searchable-select-trigger')));
    await tester.ensureVisible(fontTrigger);
    await tester.tap(fontTrigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('searchable-select-search'));
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    expect(editor, findsOneWidget);
    await tester.enterText(search, defaultFontFamily);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(resources.data.labelFontFamily, defaultFontFamily);
    expect(resources.focusNode.hasFocus, isTrue);
    expect(resources.controller.selection, const TextSelection.collapsed(offset: 2));

    final labelColor = find.byKey(const ValueKey('shape-label-color'));
    final custom = find.descendant(of: labelColor, matching: find.byKey(const ValueKey('color-picker-toggle')));
    await tester.ensureVisible(custom);
    await tester.tap(custom, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final hex = find.descendant(of: labelColor, matching: find.byType(TextField));
    await tester.ensureVisible(hex);
    await tester.tap(hex, kind: PointerDeviceKind.mouse);
    await tester.enterText(hex, '#112233');
    await tester.pumpAndSettle();
    expect(editor, findsOneWidget);
    expect(tester.widget<TextField>(hex).focusNode!.hasFocus, isTrue);
    expect(tester.widget<TextField>(editor).style!.color, const Color(0xff112233));
    expect(resources.controller.selection, const TextSelection.collapsed(offset: 2));
  });

  testWidgets('maximum label size fits the tray on a short viewport without resizing the shape', (tester) async {
    setViewSize(tester, const Size(800, 360));
    final small = _stylingShape().copyWith(
      size: const Size.square(32),
      text: 'Long plain label',
      labelFontFamily: 'Missing saved font',
    );
    await _pumpShape(tester, small);
    final shape = find.byType(ShapeElementView);
    await tester.tap(shape, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final trigger = find.descendant(
      of: find.byKey(const ValueKey('shape-label-size-select')),
      matching: find.byKey(const ValueKey('select-trigger')),
    );
    await tester.ensureVisible(trigger);
    await tester.pumpAndSettle();
    await tester.tap(trigger, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final maxSize = find.widgetWithText(MenuItemButton, '48');
    await tester.ensureVisible(maxSize);
    await tester.pumpAndSettle();
    await tester.tap(maxSize, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    final label = tester.widget<Text>(find.byKey(const ValueKey('shape-text-preview')));
    expect(label.style!.fontFamily, defaultFontFamily);
    expect(label.style!.fontSize, 48);
    expect(label.data, small.text);
    expect(tester.getSize(shape), small.size);
    expect(tester.takeException(), isNull);
  });

  for (final kind in ShapeKind.values) {
    testWidgets('minimum $kind shape focuses and saves native text', (tester) async {
      final value = _stylingShape().copyWith(kind: kind, size: const Size.square(32));
      final store = await _pumpShape(tester, value);
      final bounds = shapeTextBounds(value.kind, value.size, value.strokeWidth);
      expect(bounds.width, greaterThan(0));
      expect(bounds.height, greaterThan(0));

      final session = canvasSession(tester);
      final shape = find.byType(ShapeElementView);
      await _doubleClick(tester, tester.getCenter(shape) + const Offset(0, -12));
      final resources = tester.widget<ShapeElementView>(shape).resources;
      expect(session.editing, (id: value.id, field: EditorField.shapeText));
      expect(find.byKey(const ValueKey('shape-text-editor')), findsOneWidget);
      expect(resources.focusNode.hasFocus, isTrue);

      const text = 'native label input';
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await tester.pumpAndSettle();
      expect((session.element(value.id)! as ShapeElementData).text, text);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(session.editing, isNull);
      await pumpPastSave(tester);
      expect((store.persisted!.elements.single as ShapeElementData).text, text);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('wheel over a fitting shape label pans the canvas without leaving editing', (tester) async {
    final value = _stylingShape().copyWith(size: const Size(160, 100), text: 'Short label');
    await _pumpShape(tester, value);
    final canvas = canvasController(tester);
    final shape = find.byType(ShapeElementView);
    await _doubleClick(tester, tester.getCenter(shape));
    final resources = tester.widget<ShapeElementView>(shape).resources;
    final position = resources.scrollController.position;
    final canvasOffset = canvas.offset;
    expect(position.maxScrollExtent, position.minScrollExtent);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.byKey(const ValueKey('shape-text-editor'))),
        scrollDelta: const Offset(0, 20),
      ),
    );
    await tester.pump();

    expect(position.pixels, position.minScrollExtent);
    expect(canvas.offset, canvasOffset + const Offset(0, 20));
    expect(resources.focusNode.hasFocus, isTrue);
  });

  testWidgets('collapsed shape text field accepts keyboard input', (tester) async {
    final value = _stylingShape().copyWith(size: const Size.square(32), strokeWidth: 1000);
    final model = _shapeFixture(value);
    final session = model.session;
    final resources = ShapeEditorResources(session, value);
    addTearDown(resources.dispose);
    expect(shapeTextBounds(value.kind, value.size, value.strokeWidth).isEmpty, isTrue);

    session.setActive(value.id);
    resources.enterEditing();
    await tester.pumpWidget(
      MaterialApp(
        theme: starlessLightThemeData,
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: model.canvasSize,
              child: ShapeElementView(
                data: model.data,
                resources: resources,
                selected: model.selected,
                active: model.active,
                onActivate: () {},
                onMove: (_) {},
                onResize: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(session.editing, (id: value.id, field: EditorField.shapeText));
    final editor = find.byKey(const ValueKey('shape-text-editor'));
    expect(editor, findsOneWidget);
    expect(tester.getRect(editor).size, Size.zero);
    resources.focusNode.requestFocus();
    await tester.pump();
    expect(resources.focusNode.hasFocus, isTrue);

    const text = 'collapsed bounds input';
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
    await tester.pump();
    expect((session.element(value.id)! as ShapeElementData).text, text);
    expect(value.text, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(session.editing, isNull);
    expect(editor, findsNothing);
    expect(find.byKey(const ValueKey('shape-text-preview')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hollow shapes hit their full geometric area', (tester) async {
    final model = _shapeFixture(
      _stylingShape().copyWith(kind: ShapeKind.ellipse, size: const Size(200, 100)),
    );
    final resources = ShapeEditorResources(model.session, model.data);
    addTearDown(resources.dispose);
    var backgroundTaps = 0;
    var shapeTaps = 0;
    var topTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: starlessLightThemeData,
        home: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => backgroundTaps++,
              ),
            ),
            Positioned(
              left: 100,
              top: 100,
              child: SizedBox.fromSize(
                size: model.canvasSize,
                child: Listener(
                  onPointerDown: (_) => shapeTaps++,
                  child: ShapeElementView(
                    data: model.data,
                    resources: resources,
                    selected: model.selected,
                    active: model.active,
                    onActivate: () {},
                    onMove: (_) {},
                    onResize: (_) {},
                  ),
                ),
              ),
            ),
            Positioned(
              left: 175,
              top: 125,
              width: 50,
              height: 50,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => topTaps++,
                child: const Text('Top'),
              ),
            ),
          ],
        ),
      ),
    );

    final rect = tester.getRect(find.byType(ShapeElementView));
    await tester.tapAt(rect.center + const Offset(60, 0), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(shapeTaps, 1);
    expect(backgroundTaps, 0);

    await tester.tapAt(rect.center, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(topTaps, 1);
    expect(shapeTaps, 1);

    await tester.tapAt(rect.topLeft + const Offset(2, 2), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(shapeTaps, 1);
    expect(backgroundTaps, 1);
  });

  testWidgets('shape labels center in the shape and clip long text to its bounds', (tester) async {
    final value = _stylingShape().copyWith(size: const Size(300, 200), text: 'Centered label');
    await _pumpShape(tester, value);
    final shape = find.byType(ShapeElementView);
    final preview = find.byKey(const ValueKey('shape-text-preview'));
    expect(tester.widget<Text>(preview).data, value.text);
    expect(tester.getRect(preview).center.dx, closeTo(tester.getRect(shape).center.dx, 0.5));
    expect(tester.getRect(preview).center.dy, closeTo(tester.getRect(shape).center.dy, 0.5));

    final longText = List.filled(40, 'long label line').join('\n');
    canvasSession(tester).setShapeText(value.id, longText);
    await tester.pumpAndSettle();
    final overflow = tester.widget<Text>(preview);
    expect(overflow.data, longText);
    expect(overflow.overflow, TextOverflow.clip);
    final shapeBounds = tester.getRect(shape);
    final textBounds = shapeTextBounds(value.kind, value.size, value.strokeWidth);
    final previewBounds = tester.getRect(preview);
    expect(previewBounds.left, greaterThanOrEqualTo(shapeBounds.left + textBounds.left - 0.1));
    expect(previewBounds.top, greaterThanOrEqualTo(shapeBounds.top + textBounds.top - 0.1));
    expect(previewBounds.right, lessThanOrEqualTo(shapeBounds.left + textBounds.right + 0.1));
    expect(previewBounds.bottom, lessThanOrEqualTo(shapeBounds.top + textBounds.bottom + 0.1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('bounded shape editor centers fitting text and keeps overflow caret visible at zoom', (
    tester,
  ) async {
    setViewSize(tester, const Size(1200, 900));
    final value = _stylingShape().copyWith(size: const Size(300, 200), text: 'Centered label');
    await _pumpShape(tester, value);
    final canvas = canvasController(tester)..updateScalebyDelta(0.43, focalPoint: Offset.zero);
    await tester.pumpAndSettle();
    expect(canvas.scale, closeTo(1.43, 0.0001));

    final shape = find.byType(ShapeElementView);
    final preview = find.byKey(const ValueKey('shape-text-preview'));
    final previewCenter = tester.getRect(preview).center;
    await _doubleClick(tester, tester.getCenter(shape));
    final resources = tester.widget<ShapeElementView>(shape).resources;

    Offset caretCenter() {
      final editable = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
      final start = editable.getLocalRectForCaret(const TextPosition(offset: 0));
      final end = editable.getLocalRectForCaret(
        TextPosition(offset: resources.controller.selection.extentOffset),
      );
      return editable.localToGlobal(Offset((start.center.dx + end.center.dx) / 2, end.center.dy));
    }

    expect(caretCenter().dx, closeTo(previewCenter.dx, 1));
    expect(caretCenter().dy, closeTo(previewCenter.dy, 1));

    final longText = List.filled(40, 'overflow line').join('\n');
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: longText,
        selection: TextSelection.collapsed(offset: longText.length),
      ),
    );
    await tester.pumpAndSettle();
    final editorBounds = tester.getRect(find.byKey(const ValueKey('shape-text-editor')));
    final editable = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
    final caretRect = editable.getLocalRectForCaret(
      TextPosition(offset: resources.controller.selection.extentOffset),
    );
    final caretGlobal = Rect.fromPoints(
      editable.localToGlobal(caretRect.topLeft),
      editable.localToGlobal(caretRect.bottomRight),
    );
    expect(resources.scrollController.offset, greaterThan(0));
    expect(caretGlobal.top, greaterThanOrEqualTo(editorBounds.top - 1));
    expect(caretGlobal.bottom, lessThanOrEqualTo(editorBounds.bottom + 1));

    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: value.text,
        selection: TextSelection.collapsed(offset: value.text.length),
      ),
    );
    await tester.pumpAndSettle();
    expect(caretCenter().dx, closeTo(previewCenter.dx, 1));
    expect(caretCenter().dy, closeTo(previewCenter.dy, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shape text enters natively, preserves selection, and finishes on Enter', (tester) async {
    final value = _stylingShape().copyWith(size: const Size(300, 200), text: 'hello world');
    await _pumpShape(tester, value);
    final session = canvasSession(tester);
    final shape = find.byType(ShapeElementView);
    await tester.tapAt(tester.getCenter(shape), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(session.activeId, value.id);
    expect(session.editing, isNull);

    await tester.tapAt(const Offset(40, 120), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await _doubleClick(tester, tester.getCenter(shape));
    var view = tester.widget<ShapeElementView>(shape);
    final resources = view.resources;
    final editor = find.byKey(const ValueKey('shape-text-editor'));
    expect(session.editing, (id: value.id, field: EditorField.shapeText));
    expect(resources.focusNode.hasFocus, isTrue);
    expect(resources.controller.selection, TextSelection.collapsed(offset: value.text.length));

    await _doubleClick(tester, tester.getCenter(editor), start: 1000);
    expect(resources.controller.selection.isCollapsed, isFalse);

    resources.controller.value = const TextEditingValue(
      text: 'hello world',
      selection: TextSelection.collapsed(offset: 11),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(session.editing, (id: value.id, field: EditorField.shapeText));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'hello world\n', selection: TextSelection.collapsed(offset: 12)),
    );
    await tester.pump();
    expect(resources.controller.text, 'hello world\n');

    resources.controller.value = resources.controller.value.copyWith(
      composing: const TextRange(start: 0, end: 5),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(session.editing, (id: value.id, field: EditorField.shapeText));

    resources.controller.value = resources.controller.value.copyWith(composing: TextRange.empty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(session.editing, isNull);
    expect(session.activeId, value.id);
    expect(find.byKey(const ValueKey('shape-text-editor')), findsNothing);
    view = tester.widget<ShapeElementView>(shape);
    expect(view.data.text, 'hello world\n');
  });

  testWidgets('shape options and resize finish editing but keep the shape active', (tester) async {
    final value = _stylingShape().copyWith(size: const Size(300, 200), text: 'label');
    await _pumpShape(tester, value);
    final session = canvasSession(tester);
    final shape = find.byType(ShapeElementView);
    await _doubleClick(tester, tester.getCenter(shape));
    expect(session.editing, (id: value.id, field: EditorField.shapeText));

    tester.widget<ToolbarButton>(find.byKey(const ValueKey('shape-option-ellipse'))).onPressed?.call();
    await tester.pumpAndSettle();
    expect(session.editing, isNull);
    expect(session.activeId, value.id);
    expect((session.element(value.id)! as ShapeElementData).kind, ShapeKind.ellipse);

    await _doubleClick(tester, tester.getCenter(shape), start: 1000);
    expect(session.editing, (id: value.id, field: EditorField.shapeText));
    final position = (session.element(value.id)! as ShapeElementData).position;
    await tester.drag(
      find.byKey(const ValueKey('shape-block-handle')),
      const Offset(20, 10),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(session.editing, isNull);
    expect(session.activeId, value.id);
    expect((session.element(value.id)! as ShapeElementData).position, position + const Offset(20, 10));

    await _doubleClick(tester, tester.getCenter(shape), start: 2000);
    expect(session.editing, (id: value.id, field: EditorField.shapeText));
    final size = (session.element(value.id)! as ShapeElementData).size;
    final resize = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('shape-resize-handle'))),
      kind: PointerDeviceKind.mouse,
    );
    await resize.moveBy(const Offset(20, 10));
    await resize.up();
    await tester.pumpAndSettle();
    expect(session.editing, isNull);
    expect(session.activeId, value.id);
    expect((session.element(value.id)! as ShapeElementData).size, size + const Offset(20, 10));
  });

  testWidgets('focused shape paste keeps URL-looking content as label text', (tester) async {
    final attachments = TestAttachmentStore();
    final store = await _pumpShape(tester, _stylingShape().copyWith(text: 'label '), attachments: attachments);
    final shape = tester.widget<ShapeElementView>(find.byType(ShapeElementView));
    await _doubleClick(tester, tester.getCenter(find.byType(ShapeElementView)));
    expect(shape.resources.focusNode.hasFocus, isTrue);
    shape.resources.controller.selection = const TextSelection.collapsed(offset: 6);

    const url = 'https://example.com/article?source=paste';
    const pastedText = 'label $url';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData' ? const {'text': url} : null,
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.state<EditableTextState>(find.byType(EditableText)).pasteText(SelectionChangedCause.keyboard);
    await tester.pumpAndSettle();
    expect(shape.resources.controller.text, pastedText);
    expect(shape.resources.data.text, pastedText);
    expect(find.byType(MediaElementView), findsNothing);
    expect(attachments.files, isEmpty);
    await pumpPastSave(tester);
    expect((store.persisted!.elements.single as ShapeElementData).text, pastedText);
  });

  for (final width in [1200.0, 500.0]) {
    testWidgets('shape options fit four per row at ${width.toInt()}px', (tester) async {
      setViewSize(tester, Size(width, 800));
      await pumpCanvas(tester, TestLibraryStore());
      await tester.tap(find.byKey(const ValueKey('toolbar-shape')));
      await tester.pumpAndSettle();

      final options = [
        for (final kind in ShapeKind.values) tester.getRect(find.byKey(ValueKey('shape-option-${kind.name}'))),
      ];
      final rows = {for (final option in options) option.top};
      expect([for (final top in rows) options.where((option) => option.top == top).length], [4, 2]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('fill palette supports presets, custom alpha, clearing, and undo', (tester) async {
    setViewSize(tester, const Size(1200, 1000));
    final store = TestLibraryStore();
    await pumpCanvas(tester, store);
    await tester.tap(find.byKey(const ValueKey('toolbar-shape')));
    await tester.pumpAndSettle();
    final fill = find.byKey(const ValueKey('shape-fill-color'));
    final outline = find.byKey(const ValueKey('shape-outline-color'));
    Finder within(Finder control, String key) => find.descendant(of: control, matching: find.byKey(ValueKey(key)));

    expect(tester.widget<ColorControl>(fill).color, isNull);
    await tester.tap(within(fill, 'color-picker-toggle'));
    await tester.pumpAndSettle();
    expect(within(fill, 'color-picker-custom'), findsOneWidget);
    expect(within(outline, 'color-picker-custom'), findsNothing);
    expect(tester.widget<ColorControl>(fill).color, isNull);

    await tester.tap(within(outline, 'color-picker-toggle'));
    await tester.pumpAndSettle();
    expect(within(outline, 'color-picker-custom'), findsOneWidget);
    await tester.tap(within(outline, 'color-picker-toggle'));
    await tester.pumpAndSettle();
    expect(within(fill, 'color-picker-custom'), findsOneWidget);

    await tester.enterText(find.descendant(of: fill, matching: find.byType(TextField)), '#12345680');
    await tester.pump();
    final custom = tester.widget<ColorControl>(fill).color!;
    expect(custom.toARGB32(), 0x80123456);
    await tester.tap(within(fill, 'color-picker-toggle'));
    await tester.pumpAndSettle();
    await tester.tap(within(fill, 'color-preset-Blue'));
    await tester.pump();
    final blue = presetColors.firstWhere((swatch) => swatch.label == 'Blue').color;
    expect(tester.widget<ColorControl>(fill).color, blue);

    await tester.dragFrom(const Offset(100, 180), const Offset(140, 100), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    ElementFixture<ShapeElementData> model() =>
        canvasElement(tester, tester.widget<ShapeElementView>(find.byType(ShapeElementView)).data);
    expect(model().data.fillColor, blue);
    tester.widget<ColorControl>(fill).onChanged(custom);
    await tester.pump();
    expect(model().data.fillColor, custom);
    await tester.tap(find.byKey(const ValueKey('shape-fill-none')));
    await tester.pumpAndSettle();
    expect(model().data.fillColor, isNull);
    expect(tester.widget<ColorControl>(fill).color, isNull);
    await pumpPastSave(tester);
    expect((store.persisted!.elements.single as ShapeElementData).fillColor, isNull);

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    await tester.pumpAndSettle();
    expect(model().data.fillColor, custom);
    await pumpPastSave(tester);
    expect((store.persisted!.elements.single as ShapeElementData).fillColor, custom);
  });

  testWidgets('shape tool places one active shape per use and keeps its last options', (tester) async {
    await pumpCanvas(tester, TestLibraryStore());
    bool selected(String key) => tester.widget<ToolbarButton>(find.byKey(ValueKey(key))).selected;
    final shapes = find.byType(ShapeElementView);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();
    expect(selected('toolbar-shape'), isTrue);
    expect(selected('shape-option-roundedRectangle'), isTrue);
    final outline = tester.widget<ColorControl>(find.byKey(const ValueKey('shape-outline-color')));
    final blue = presetColors.firstWhere((swatch) => swatch.label == 'Blue').color;
    expect(outline.enableAlpha, isTrue);
    outline.onChanged(blue);
    await tester.pump();

    final firstDrag = await tester.startGesture(const Offset(100, 180), kind: PointerDeviceKind.mouse);
    await firstDrag.moveTo(const Offset(240, 280));
    await tester.pump();
    expect(find.byKey(const ValueKey('shape-preview')), findsOneWidget);
    await firstDrag.up();
    await tester.pump();
    final first = canvasElement(tester, tester.widget<ShapeElementView>(shapes).data);
    expect(first.data.kind, ShapeKind.roundedRectangle);
    expect(first.data.strokeColor, blue);
    expect(first.active, isTrue);
    expect(first.selected, isFalse);
    expect(selected('toolbar-shape'), isFalse);
    expect(find.byKey(const ValueKey('shape-settings-panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('shape-block-rotate-control')), findsNothing);

    await tester.dragFrom(const Offset(320, 180), const Offset(120, 80), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(shapes, findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toolbar-shape')));
    await tester.pump();
    expect(selected('shape-option-roundedRectangle'), isTrue);
    await tester.dragFrom(const Offset(500, 180), const Offset(120, 80), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(shapes, findsNWidgets(2));
    expect(tester.widget<ShapeElementView>(shapes.last).data.kind, ShapeKind.roundedRectangle);
    expect(tester.widget<ShapeElementView>(shapes.last).data.strokeColor, blue);
    expect(selected('toolbar-shape'), isFalse);
  });

  testWidgets('dragging a shape while zoomed out moves it in canvas units', (tester) async {
    final shape = _stylingShape();
    await _pumpShape(tester, shape);
    final controller = canvasController(tester)..updateScalebyDelta(-0.5, focalPoint: Offset.zero);
    await tester.pump();

    await tester.drag(find.byType(ShapeElementView), const Offset(30, 20), kind: PointerDeviceKind.mouse);
    await tester.pump();
    final model = canvasElement(tester, shape);
    expect(model.data.position, shape.position + const Offset(60, 40));
    expect(controller.getInfo(shape.id).gsPosition, model.canvasPosition);
  });

  testWidgets('active shape options edit, persist, undo, and follow selection rules', (tester) async {
    final store = await _pumpShape(tester, _stylingShape().copyWith(size: const Size(120, 80)));

    ElementFixture<ShapeElementData> model() =>
        canvasElement(tester, tester.widget<ShapeElementView>(find.byType(ShapeElementView)).data);

    final originalPosition = model().data.position;
    await tester.drag(find.byType(ShapeElementView), const Offset(60, 40), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model().data.position, originalPosition + const Offset(60, 40));
    expect(model().active, isFalse);
    expect(model().selected, isFalse);
    expect(find.byKey(const ValueKey('shape-settings-panel')), findsNothing);

    await tester.tap(find.byType(ShapeElementView), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(model().active, isTrue);
    expect(model().selected, isFalse);
    expect(
      find.byKey(const ValueKey('shape-settings-panel')),
      findsOneWidget,
    );

    tester.widget<ToolbarButton>(find.byKey(const ValueKey('shape-option-ellipse'))).onPressed?.call();
    await tester.pump();
    final green = presetColors.firstWhere((swatch) => swatch.label == 'Green').color;
    final red = presetColors.firstWhere((swatch) => swatch.label == 'Red').color;
    tester.widget<ColorControl>(find.byKey(const ValueKey('shape-outline-color'))).onChanged(green);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('shape-fill-color')),
        matching: find.byKey(const ValueKey('color-preset-Red')),
      ),
    );
    await tester.pump();
    tester.widget<DiscreteSlider>(find.byType(DiscreteSlider)).onChanged!(4);
    await tester.pump();

    final edited = model();
    expect(edited.data.kind, ShapeKind.ellipse);
    expect(edited.data.strokeColor, green);
    expect(edited.data.fillColor, red);
    expect(edited.data.strokeWidth, 4);
    expect(
      tester.widget<ToolbarButton>(find.byKey(const ValueKey('shape-option-ellipse'))).selected,
      isTrue,
    );
    await pumpPastSave(tester);
    expect(store.persisted!.elements.single.toJson(), edited.data.toJson());

    await controlClickAt(tester, tester.getCenter(find.byType(ShapeElementView)));
    expect(model().active, isTrue);
    expect(model().selected, isTrue);
    expect(find.byKey(const ValueKey('shape-settings-panel')), findsOneWidget);

    await controlClickAt(tester, tester.getCenter(find.byType(ShapeElementView)));
    expect(model().active, isTrue);
    expect(model().selected, isFalse);
    expect(find.byKey(const ValueKey('shape-settings-panel')), findsOneWidget);

    await tester.tapAt(const Offset(40, 120), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(model().active, isFalse);

    final marquee = await tester.startGesture(
      const Offset(100, 140),
      kind: PointerDeviceKind.mouse,
    );
    await marquee.moveTo(const Offset(300, 300));
    await marquee.up();
    await tester.pumpAndSettle();
    expect(model().selected, isTrue);
    expect(model().active, isFalse);
    expect(find.byKey(const ValueKey('shape-settings-panel')), findsNothing);

    await pressCommand(tester, LogicalKeyboardKey.keyZ);
    expect(model().data.strokeWidth, 2);
    expect(model().data.kind, ShapeKind.ellipse);
  });
}

ElementFixture<ShapeElementData> _shapeFixture(ShapeElementData shape) => ElementFixture(
  testSession(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [shape])),
  shape.id,
);

ShapeElementData _stylingShape() => ShapeElementData(
  id: 'styled-shape',
  kind: ShapeKind.rectangle,
  position: const Offset(140, 180),
  size: const Size(220, 120),
  strokeColor: const Color(0xff655a53),
  fillColor: null,
  strokeWidth: 2,
);

Future<TestLibraryStore> _pumpShape(
  WidgetTester tester,
  ShapeElementData shape, {
  TestAttachmentStore? attachments,
}) async {
  final store = TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [shape]));
  await pumpCanvas(tester, store, attachmentStore: attachments);
  return store;
}

Future<void> _doubleClick(WidgetTester tester, Offset position, {int start = 100}) async {
  final first = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await first.down(position, timeStamp: Duration(milliseconds: start));
  await first.up(timeStamp: Duration(milliseconds: start + 20));
  await tester.pump(const Duration(milliseconds: 80));
  final second = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await second.down(position, timeStamp: Duration(milliseconds: start + 100));
  await second.up(timeStamp: Duration(milliseconds: start + 120));
  await tester.pumpAndSettle();
}
