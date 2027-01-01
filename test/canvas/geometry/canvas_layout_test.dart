// Verifies the answers of a canvas layout that tests of the mounted canvas can't tell apart.

import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Tests ----------

void main() {
  test('a turned code block has different bounds, fitted bounds, body and centers', () {
    final code = CodeElementData(
      id: 'code',
      position: const Offset(100, 200),
      size: const Size(400, 300),
      rotation: math.pi / 2,
      language: CodeLanguage.dart,
      source: '',
      title: '',
      showLineNumbers: true,
    );
    final layout = _layout([code]);

    // The title tab is 34 high and, a quarter turn clockwise, to the right of the body.
    expect(layout.body(code), const Rect.fromLTWH(100, 200, 400, 300));
    expect(layout.center(code), const Offset(300, 350));
    expect(layout.bounds(code), _closeTo(const Rect.fromLTWH(117, 183, 400, 334)));
    expect((layout.jumpCenter(code) - const Offset(317, 350)).distance, lessThan(1e-9));
    expect(layout.fitBounds(code), _closeTo(const Rect.fromLTRB(150, 150, 484, 550)));
  });

  test('a frame is jumped to by its body but enclosed with its tab', () {
    const frame = FrameElementData(
      id: 'frame',
      position: Offset(100, 200),
      size: Size(400, 300),
      color: ExactColor(0xff000000),
    );
    final layout = _layout([frame]);
    expect(layout.jumpCenter(frame), const Offset(300, 350));
    expect(layout.fitBounds(frame), const Rect.fromLTRB(100, 166, 500, 500));
  });

  test('an arrow follows the link field height, and a preview never replaces the saved arrow', () {
    final media = MediaElementData(id: 'media', position: const Offset(100, 200), width: 300, url: '');
    final arrow = ArrowElementData(
      id: 'arrow',
      start: Offset.zero,
      controls: const [Offset(50, 300)],
      end: const Offset(1, 1),
      color: const ExactColor(0xff000000),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
      endAttachment: const ArrowAttachment(targetId: 'media', side: ArrowAnchorSide.bottom),
    );
    final layout = _layout([media, arrow], urlPanelHeight: 72);
    final preview = arrow.copyWith(start: const Offset(-500, 0));

    expect(layout.bounds(preview).left, lessThan(-400));
    expect(layout.resolveArrow(preview).end, const Offset(340, 272));
    expect(layout.arrow('arrow').start, Offset.zero);
    expect(layout.arrow('arrow').end, const Offset(340, 272));
    expect(layout.resolveArrow(preview).start, preview.start);
    expect(layout.bounds(arrow).left, greaterThan(-10));
  });
}

// ---------- Helpers ----------

CanvasLayout _layout(List<CanvasElementData> elements, {double urlPanelHeight = 48}) => CanvasLayout(
  CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements),
  urlPanelHeight: urlPanelHeight,
);

Matcher _closeTo(Rect expected) => predicate<Rect>(
  (actual) =>
      (actual.topLeft - expected.topLeft).distance < 1e-9 &&
      (actual.bottomRight - expected.bottomRight).distance < 1e-9,
  'is close to $expected',
);
