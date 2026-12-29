// Verifies the shared outer selection ring's masking, visibility, and measured tab width.

import 'dart:typed_data';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/editor/widgets/selection_ring.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:elseplane/canvas/geometry/shape_geometry.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_helpers.dart';

const _background = Color(0xff101214);
final Color _accent = starlessDarkThemeData.extension<BTheme>()!.colors.accent;

Future<({Uint8List bytes, int width, int height})> _capture(
  WidgetTester tester,
  Size size,
  Widget child, {
  required Path Function(Size size) outline,
  double strokeWidth = 0,
  bool filled = true,
  bool rounded = false,
}) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: starlessDarkThemeData,
      home: ColoredBox(
        color: _background,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: _background,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SizedBox.fromSize(
                  size: size,
                  child: SelectionRing(
                    outline: outline,
                    strokeWidth: strokeWidth,
                    filled: filled,
                    rounded: rounded,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await tester.runAsync(boundary.toImage);
  addTearDown(image!.dispose);
  final data = await tester.runAsync(image.toByteData);
  return (bytes: data!.buffer.asUint8List(), width: image.width, height: image.height);
}

Color _pixel(({Uint8List bytes, int width, int height}) img, int x, int y) {
  final i = (y * img.width + x) * 4;
  return Color.fromARGB(img.bytes[i + 3], img.bytes[i], img.bytes[i + 1], img.bytes[i + 2]);
}

bool _closeTo(Color a, Color b, {int tolerance = 4}) =>
    ((a.r - b.r).abs() * 255 <= tolerance) &&
    ((a.g - b.g).abs() * 255 <= tolerance) &&
    ((a.b - b.b).abs() * 255 <= tolerance);

void main() {
  testWidgets('ring sits outside translucent shape, dashed arrow and visible titled tab', (tester) async {
    const strokeWidth = 4.0;
    const shapeSize = Size(80, 60);
    const strokeColor = Color(0x80ff0000);
    final shape = shapePath(ShapeKind.rectangle, Offset.zero & shapeSize);
    final shapeImg = await _capture(
      tester,
      shapeSize,
      CustomPaint(
        painter: _PaintCallback(
          (canvas) => paintShape(canvas, path: shape, color: strokeColor, fillColor: null, strokeWidth: strokeWidth),
        ),
      ),
      outline: (_) => shape,
      strokeWidth: strokeWidth,
    );
    // Padding is 20px; stroke spans +-2px; ring spans +2..+4px outside.
    expect(_closeTo(_pixel(shapeImg, 60, 23), _background), isTrue, reason: 'interior edge stays clear');
    expect(_closeTo(_pixel(shapeImg, 60, 20), Color.alphaBlend(strokeColor, _background)), isTrue);
    expect(_closeTo(_pixel(shapeImg, 60, 17), _accent), isTrue, reason: 'outer band is accent');
    expect(_closeTo(_pixel(shapeImg, 60, 14), _background), isTrue, reason: 'outside band stays clear');

    const arrowColor = Color(0x8000ff00);
    final arrow = ArrowGeometry(
      start: const Offset(10, 20),
      controls: const [Offset(50, 20)],
      end: const Offset(90, 20),
    );
    final arrowImg = await _capture(
      tester,
      const Size(100, 40),
      CustomPaint(
        painter: _PaintCallback(
          (canvas) => paintArrow(
            canvas,
            geometry: arrow,
            color: arrowColor,
            strokeStyle: ArrowStrokeStyle.dashed,
            strokeWidth: strokeWidth,
          ),
        ),
      ),
      outline: (_) => arrow.outlinePath,
      strokeWidth: strokeWidth,
      filled: false,
      rounded: true,
    );
    // Dash 8px, gap 6px (gap centered at x=41 after 20px padding).
    expect(_closeTo(_pixel(arrowImg, 34, 40), Color.alphaBlend(arrowColor, _background)), isTrue);
    expect(_closeTo(_pixel(arrowImg, 41, 40), _background), isTrue, reason: 'dash gap stays clear');
    expect(_closeTo(_pixel(arrowImg, 41, 37), _accent), isTrue, reason: 'ring above shaft');
    expect(_closeTo(_pixel(arrowImg, 41, 43), _accent), isTrue, reason: 'ring below shaft');
    expect(_closeTo(_pixel(arrowImg, 27, 40), _accent), isTrue, reason: 'ring wraps start end');
    expect(_closeTo(_pixel(arrowImg, 113, 40), _accent), isTrue, reason: 'ring wraps arrowhead tip');

    final titledImg = await _capture(
      tester,
      const Size(160, 100),
      const SizedBox.shrink(),
      outline: (size) => frameOutlinePath(size, const Size(80, elementTitleHeight), 8),
    );
    expect(_closeTo(_pixel(titledImg, 50, 19), _accent), isTrue, reason: 'visible tab top gets ring');
    expect(_closeTo(_pixel(titledImg, 50, 21), _background), isTrue, reason: 'tab interior edge stays clear');
    expect(_closeTo(_pixel(titledImg, 130, 53), _accent), isTrue, reason: 'body top right of tab gets ring');
    expect(_closeTo(_pixel(titledImg, 130, 19), _background), isTrue, reason: 'space right of tab stays clear');
  });

  testWidgets('every kind shows a ring only while selected', (tester) async {
    final elements = <CanvasElementData>[
      const FrameElementData(id: 'frame', position: Offset(400, 120), size: Size(200, 160), color: Color(0xffaa66ff)),
      ShapeElementData(
        id: 'shape',
        kind: ShapeKind.rectangle,
        position: const Offset(60, 120),
        size: const Size(120, 80),
        strokeColor: const Color(0xffff5500),
        fillColor: null,
        strokeWidth: 2,
      ),
      ArrowElementData(
        id: 'arrow',
        start: const Offset(60, 260),
        controls: const [Offset(140, 260)],
        end: const Offset(220, 260),
        color: const Color(0xff00cc88),
        strokeStyle: ArrowStrokeStyle.solid,
        strokeWidth: 2,
      ),
      positionStroke(
        (
          points: const [PenPointData(Offset(60, 290), pressure: 0.5), PenPointData(Offset(140, 290), pressure: 0.5)],
          color: const Color(0xff3399ff),
          width: 4,
          streamline: 0.5,
        ),
        id: 'pen',
        canvasOffset: Offset.zero,
        canvasScale: 1,
      ),
      TextElementData(
        id: 'text',
        position: const Offset(60, 340),
        width: 180,
        height: null,
        markdown: 'Hello',
        style: const TextNodeStyle(fontFamily: defaultFontFamily),
      ),
      CodeElementData(
        id: 'code',
        position: const Offset(300, 340),
        size: const Size(280, 240),
        language: CodeLanguage.dart,
        source: 'void main() {}',
        title: '',
        showLineNumbers: false,
      ),
      MediaElementData(id: 'media', position: const Offset(620, 120), width: 480, url: ''),
    ];
    await pumpCanvas(
      tester,
      TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements)),
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);
    final visibleRings = find.byWidgetPredicate((w) => w is SelectionRing && w.outline != null);

    expect(visibleRings, findsNothing);
    session.setSelection(elements.map((e) => e.id));
    await tester.pump();
    expect(visibleRings, findsNWidgets(elements.length));

    session.setSelection(const []);
    await tester.pump();
    expect(visibleRings, findsNothing);

    for (final field in <EditorContext>[
      (id: 'text', field: EditorField.markdown),
      (id: 'code', field: EditorField.source),
      (id: 'shape', field: EditorField.shapeText),
      (id: 'frame', field: EditorField.frameName),
      (id: 'media', field: EditorField.mediaUrl),
    ]) {
      session.editField(field);
      await tester.pump();
      expect(visibleRings, findsNothing, reason: field.id);
    }
    await pumpPastSave(tester);
  });

  testWidgets('measured title tab width matches laid-out Code and PDF tabs', (tester) async {
    const bodyWidth = 280.0;
    final code = CodeElementData(
      id: 'code',
      position: const Offset(40, 40),
      size: const Size(bodyWidth, 240),
      language: CodeLanguage.dart,
      source: '',
      title: 'A',
      showLineNumbers: false,
    );
    final pdf = MediaElementData(
      id: 'pdf',
      position: const Offset(360, 40),
      width: bodyWidth,
      url: 'attachments/11111111-1111-4111-8111-111111111111.pdf',
      pdf: (height: 160, position: (page: 1, offset: 0, zoom: 1), title: 'A'),
    );
    await pumpCanvas(
      tester,
      TestLibraryStore(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [code, pdf])),
    );
    await tester.pumpAndSettle();
    final session = canvasSession(tester);

    for (final title in ['A', 'Meeting notes', 'a' * 100]) {
      session
        ..setCodeTitle('code', title)
        ..setPdfTitle('pdf', title);
      await tester.pumpAndSettle();
      for (final owner in [find.byType(CodeElementView), find.byType(MediaElementView)]) {
        final tab = find.descendant(of: owner, matching: find.byType(BlockTitleTab));
        final context = tester.element(tab);
        final expected = measureBlockTitleTabWidth(
          title,
          style: blockTitleStyle(context),
          scaler: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
          borderWidth: 1,
        ).clamp(titleMinWidth, bodyWidth);
        expect(tester.getSize(tab).width, expected, reason: 'title length ${title.length}');
      }
    }
  });
}

class _PaintCallback extends CustomPainter {
  const _PaintCallback(this.onPaint);

  final void Function(Canvas canvas) onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint(canvas);

  @override
  bool shouldRepaint(_PaintCallback oldDelegate) => false;
}
