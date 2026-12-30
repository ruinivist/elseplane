// Verifies that the page chrome shows current values and rebuilds only what changed.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/code/code_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/text/text_tool_settings.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_chrome.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_outline_panel.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_toolbar.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_helpers.dart';

void main() {
  testWidgets('the active arrow panel follows edits, undo and the next arrow', (tester) async {
    final session = await _pump(tester);
    ArrowToolSettings panel() => tester.widget(find.byType(ArrowToolSettings));
    void expectShown(ArrowElementData arrow) {
      expect(panel().color, arrow.color);
      expect(panel().strokeStyle, arrow.strokeStyle);
      expect(panel().strokeWidth, arrow.strokeWidth);
    }

    session.setSelection(['arrow']);
    await tester.pumpAndSettle();
    expectShown(_arrow);

    await tester.tap(find.byKey(const ValueKey('arrow-style-dashed')));
    panel()
      ..onColorChanged(const ExactColor(0xff4caf50))
      ..onStrokeWidthChanged(2.5);
    await tester.pumpAndSettle();
    expectShown(
      _arrow.copyWith(color: const ExactColor(0xff4caf50), strokeStyle: ArrowStrokeStyle.dashed, strokeWidth: 2.5),
    );

    session
      ..undo()
      ..setSelection(['arrow']);
    await tester.pumpAndSettle();
    expectShown(_arrow.copyWith(color: const ExactColor(0xff4caf50), strokeStyle: ArrowStrokeStyle.dashed));
    session
      ..undo()
      ..undo()
      ..setSelection(['arrow']);
    await tester.pumpAndSettle();
    expectShown(_arrow);

    session.setSelection(['other-arrow']);
    await tester.pumpAndSettle();
    expectShown(_otherArrow);
    panel().onStrokeWidthChanged(1.5);
    await tester.pumpAndSettle();
    expect((session.element('other-arrow')! as ArrowElementData).strokeWidth, 1.5);
    expect(session.element('arrow'), _arrow);
    await pumpPastSave(tester);
  });

  for (final id in ['shape', 'text', 'code']) {
    testWidgets('dragging the active $id rebuilds no chrome', (tester) async {
      final session = await _pump(tester);
      session.setSelection([id]);
      await tester.pumpAndSettle();
      expect(find.byType(CanvasOutlinePanel), findsOneWidget);
      expect(
        find.byType(switch (id) {
          'shape' => ShapeToolSettings,
          'text' => TextToolSettings,
          _ => CodeToolSettings,
        }),
        findsOneWidget,
      );
      final before = session.element(id);
      final drag = await tester.startGesture(
        id == 'code' ? tester.getCenter(find.byType(CodeElementView)) : _centerOf(before!),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(30, 0));
      await tester.pumpAndSettle();
      final started = session.element(id);
      expect(started, isNot(before));

      final rebuilt = await _rebuiltChrome(tester, () => drag.moveBy(const Offset(10, 5)));
      expect(session.element(id), isNot(started));
      expect(rebuilt, isEmpty);
      await drag.up();
      await pumpPastSave(tester);
    });
  }

  testWidgets('changing content or size leaves the options panel alone', (tester) async {
    final session = await _pump(tester);
    for (final (id, change) in <(String, VoidCallback)>[
      ('shape', () => session.setMarkdown('shape', 'Longer label')),
      ('text', () => session.setMarkdown('text', '# Changed')),
      ('text', () => session.resize('text', const Offset(20, 20))),
      ('code', () => session.setCodeSource('code', 'changed')),
      ('code', () => session.resize('code', const Offset(120, 60))),
    ]) {
      session.setSelection([id]);
      await tester.pumpAndSettle();
      final before = session.element(id);
      final rebuilt = await _rebuiltChrome(tester, () async => change());
      expect(session.element(id), isNot(before));
      expect(rebuilt.where((element) => element.findAncestorWidgetOfExactType<ToolOptions>() != null), isEmpty);
    }
    await pumpPastSave(tester);
  });

  testWidgets('outgoing options no longer edit a deactivated element', (tester) async {
    final session = await _pump(tester);
    session.setSelection(['code']);
    await tester.pumpAndSettle();
    final code = tester.widget<CodeToolSettings>(find.byType(CodeToolSettings));
    session.setSelection(['text']);
    await tester.pumpAndSettle();
    final text = tester.widget<TextToolSettings>(find.byType(TextToolSettings));
    session.setSelection(['shape']);
    await tester.pumpAndSettle();
    final shape = tester.widget<ShapeToolSettings>(find.byType(ShapeToolSettings));
    final label = tester.widget<ShapeLabelSettings>(find.byType(ShapeLabelSettings));
    session.setSelection(const []);
    await tester.pump();

    final document = session.document;
    code
      ..onLineNumbersChanged(!code.lineNumbers)
      ..onBackgroundChanged(BlockBackgroundKind.transparent);
    text
      ..onFontSizeChanged(48)
      ..onColorChanged(const ExactColor(0xff4caf50))
      ..onBackgroundChanged(BlockBackgroundKind.transparent)
      ..onOutline(!text.inOutline);
    shape.onStrokeWidthChanged(3);
    label
      ..onFontSizeChanged(48)
      ..onColorChanged(const ExactColor(0xff4caf50));
    expect(session.document, same(document));

    // The same choices apply while the element is active.
    session.setSelection(['text']);
    text.onFontSizeChanged(48);
    expect((session.element('text')! as TextElementData).style.fontSize, 48);
    await tester.pumpAndSettle();
    await pumpPastSave(tester);
  });

  testWidgets('a tool change rebuilds only the affected toolbar buttons', (tester) async {
    final session = await _pump(tester);
    Future<Set<Key?>> buttonsRebuiltBy(CanvasTool tool) async {
      final rebuilt = await _rebuiltChrome(tester, () async => session.chooseTool(tool));
      return {
        for (final element in rebuilt)
          if (element.widget is ToolbarButton && element.findAncestorWidgetOfExactType<CanvasToolbar>() != null)
            element.widget.key,
      };
    }

    bool selected(String key) => tester.widget<ToolbarButton>(find.byKey(ValueKey('toolbar-$key'))).selected;
    expect(await buttonsRebuiltBy(CanvasTool.pen), {const ValueKey('toolbar-draw')});
    expect(selected('draw'), isTrue);
    expect(await buttonsRebuiltBy(CanvasTool.shape), {
      const ValueKey('toolbar-draw'),
      const ValueKey('toolbar-shape'),
    });
    expect(selected('draw'), isFalse);
    expect(selected('shape'), isTrue);
  });

  testWidgets('an outline row follows its own element without rebuilding its neighbors', (tester) async {
    final session = await _pump(tester);
    Set<String> rows(List<Element> rebuilt) => {
      for (final element in rebuilt)
        if (element.widget case TreeDropRow(:final id)) id,
    };

    var rebuilt = await _rebuiltChrome(tester, () async => session.setMarkdown('text', '# Renamed'));
    expect(rows(rebuilt), {'text'});
    expect(find.descendant(of: find.byType(CanvasOutlinePanel), matching: find.text('Renamed')), findsOneWidget);

    rebuilt = await _rebuiltChrome(tester, () async => session.setFrameName('frame', 'Plan'));
    expect(rows(rebuilt), {'frame'});
    expect(find.descendant(of: find.byType(CanvasOutlinePanel), matching: find.text('Plan')), findsOneWidget);
    await pumpPastSave(tester);
  });

  testWidgets('frame options follow membership and lock state', (tester) async {
    final session = await _pump(tester);
    session.setSelection(['frame']);
    await tester.pumpAndSettle();
    bool canFit() => tester.widget<FrameToolSettings>(find.byType(FrameToolSettings)).onFit != null;
    expect(canFit(), isFalse);
    session.transfer({'shape'}, 'frame');
    await tester.pumpAndSettle();
    expect(canFit(), isTrue);
    session.toggleLock({'frame'});
    await tester.pumpAndSettle();
    expect(canFit(), isFalse);
    session
      ..toggleLock({'frame'})
      ..remove(['shape']);
    await tester.pumpAndSettle();
    expect(canFit(), isFalse);
    await pumpPastSave(tester);
  });

  for (final (id, panel) in [
    ('text', TextToolSettings),
    ('code', CodeToolSettings),
    ('shape', ShapeToolSettings),
    ('arrow', ArrowToolSettings),
    ('frame', FrameToolSettings),
  ]) {
    for (final replaced in [false, true]) {
      testWidgets('outgoing $id options keep their look after the ${replaced ? 'canvas' : 'element'} goes', (
        tester,
      ) async {
        setViewSize(tester, const Size(1400, 900));
        final session = testSession(_document())..setSelection([id]);
        await tester.pumpWidget(_page(session));
        await tester.pumpAndSettle();
        final outgoing = find.byType(panel);
        final texts = find.descendant(of: outgoing, matching: find.byType(Text));
        List<String?> look() => [for (final text in tester.widgetList<Text>(texts)) text.data];
        final size = tester.getSize(outgoing);
        final before = look();
        expect(before, isNotEmpty);

        var current = session;
        if (replaced) {
          // Its elements share their ids with the first canvas, but the options were not opened for them.
          current = testSession(_document());
          session.endLifetime();
          await tester.pumpWidget(_page(current));
        } else {
          session.remove([id]);
          await tester.pump();
        }
        final remaining = current.document;
        await tester.pump(const Duration(milliseconds: 20));
        expect(look(), before);
        expect(tester.getSize(outgoing), size);
        for (final toggle in tester.widgetList<LabeledSwitch>(find.byType(LabeledSwitch))) {
          toggle.onChanged!(!toggle.value);
        }
        switch (tester.widget(outgoing)) {
          case final ArrowToolSettings arrow:
            arrow.onStrokeWidthChanged(2.5);
          case final ShapeToolSettings shape:
            shape.onStrokeWidthChanged(3);
          default:
            break;
        }
        expect(current.document, same(remaining));
        await tester.pumpAndSettle();
        expect(outgoing, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the outline is unavailable under a dialog and until an interrupted press ends', (tester) async {
    final session = await _pump(tester);
    bool enabled() => tester.widgetList<TreeDropRow>(find.byType(TreeDropRow)).every((row) => row.enabled);
    expect(enabled(), isTrue);

    final navigator = Navigator.of(tester.element(find.byType(CanvasChrome)));
    showDialog<void>(context: navigator.context, builder: (_) => const Dialog()).ignore();
    await tester.pumpAndSettle();
    expect(enabled(), isFalse);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(enabled(), isTrue);

    final press = await tester.startGesture(const Offset(1100, 700), kind: PointerDeviceKind.mouse);
    await press.moveBy(const Offset(40, 40));
    session.chooseTool(CanvasTool.pen);
    await tester.pumpAndSettle();
    expect(enabled(), isFalse);
    await press.up();
    await tester.pumpAndSettle();
    expect(enabled(), isTrue);
  });
}

/// Runs [act] and one frame, and returns every widget rebuilt within the floating controls.
Future<List<Element>> _rebuiltChrome(WidgetTester tester, Future<void> Function() act) async {
  final rebuilt = <Element>[];
  await observeRebuilds(tester, act, (element) {
    if (element.widget is CanvasChrome || element.findAncestorWidgetOfExactType<CanvasChrome>() != null) {
      rebuilt.add(element);
    }
  });
  return rebuilt;
}

Future<EditorSession> _pump(WidgetTester tester) async {
  setViewSize(tester, const Size(1400, 900));
  await pumpCanvas(tester, TestLibraryStore(_document()));
  await tester.pumpAndSettle();
  return canvasSession(tester);
}

Widget _page(EditorSession session) => provideEditor(
  session: session,
  child: MaterialApp(
    theme: buildThemeData(starlessLight, SurfaceStyle.solid),
    home: CanvasPage(libraryPath: const ['Canvas'], onOpenLibrary: () async {}, onExportCanvas: () async => true),
  ),
);

Offset _centerOf(CanvasElementData element) => switch (element) {
  ShapeElementData(:final position) => position + const Offset(60, 40),
  TextElementData(:final position) => position + const Offset(100, 60),
  _ => throw ArgumentError.value(element),
};

final _arrow = ArrowElementData(
  id: 'arrow',
  start: const Offset(700, 200),
  controls: const [Offset(750, 180)],
  end: const Offset(800, 200),
  color: const ExactColor(0xfff44336),
  strokeStyle: ArrowStrokeStyle.solid,
  strokeWidth: 3,
);
final _otherArrow = ArrowElementData(
  id: 'other-arrow',
  start: const Offset(700, 260),
  controls: const [Offset(750, 240)],
  end: const Offset(800, 260),
  color: const ExactColor(0xff2196f3),
  strokeStyle: ArrowStrokeStyle.dashed,
  strokeWidth: 2,
);

CanvasDocument _document() => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [
    const FrameElementData(
      id: 'frame',
      position: Offset(900, 420),
      size: Size(240, 200),
      color: ExactColor(0xff000000),
    ),
    ShapeElementData(
      id: 'shape',
      kind: ShapeKind.rectangle,
      position: const Offset(300, 250),
      size: const Size(120, 80),
      strokeColor: const ExactColor(0xff000000),
      fillColor: const ExactColor(0xffffffff),
      strokeWidth: 2,
      text: 'Label',
    ),
    for (final (id, label, y) in [('text', 'First', 380.0), ('neighbor', 'Second', 520.0)])
      TextElementData(
        id: id,
        position: Offset(300, y),
        size: const Size(260, 110),
        markdown: '# $label',
        style: const TextNodeStyle(fontFamily: defaultFontFamily),
      ),
    CodeElementData(
      id: 'code',
      position: const Offset(600, 400),
      size: const Size(280, 240),
      language: CodeLanguage.dart,
      source: 'void main() {}',
      title: '',
      showLineNumbers: true,
    ),
    _arrow,
    _otherArrow,
  ],
  outline: [
    for (final id in ['text', 'neighbor', 'frame']) CanvasOutlineNode(elementId: id),
  ],
);
