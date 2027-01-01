// Verifies local coordinate conversion and the closest point of a line.
// Covers the pure calculations used by editor transforms and hit testing.

import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/canvas/geometry/media_geometry.dart';
import 'package:elseplane/canvas/geometry/transforms.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Tests ----------

void main() {
  test('screen deltas follow local axes at the current zoom and rotation', () {
    final delta = screenDeltaToLocal(const Offset(20, 10), scale: 2, rotation: math.pi / 2);
    expect(delta.dx, closeTo(5, 1e-9));
    expect(delta.dy, closeTo(-10, 1e-9));
    expect(screenDeltaToLocal(Offset.zero, scale: 2, rotation: math.pi), Offset.zero);
  });

  test('the closest point of lines clamps at their ends and handles a single point', () {
    const lines = [
      [Offset.zero, Offset(10, 0), Offset(10, 10)],
      [Offset(50, 50)],
    ];
    for (final (position, closest) in const [
      (Offset(-3, 4), Offset.zero),
      (Offset(5, -4), Offset(5, 0)),
      (Offset(12, 6), Offset(10, 6)),
    ]) {
      expect(closestPoint(position, lines), closest);
    }
    expect(closestPoint(const Offset(3, 4), lines.sublist(1)), const Offset(50, 50));
  });

  test('the lines of a path follow its curves and corners', () {
    final path = Path()
      ..addOval(const Rect.fromLTWH(0, 0, 400, 100))
      ..addRect(const Rect.fromLTWH(1000, 0, 400, 100));
    final lines = pathLines(path);
    for (final metric in path.computeMetrics()) {
      for (var distance = 0.0; distance <= metric.length; distance += 0.5) {
        final point = metric.getTangentForOffset(distance)!.position;
        expect((closestPoint(point, lines) - point).distance, lessThan(0.15));
      }
    }
  });

  test('resizing a rotated element keeps the corner opposite its handle in place', () {
    const position = Offset(100, 50);
    const size = Size(400, 300);
    Offset topLeft(RotatingMemberData value) {
      final body = elementBounds(
        value,
        codeTitleHeight: 0,
        mediaSize: value is MediaElementData ? mediaBlockSize(value, urlPanelHeight: 48) : Size.zero,
      );
      return body.center + screenDeltaToLocal(body.topLeft - body.center, scale: 1, rotation: -value.rotation);
    }

    final image = MediaElementData(
      id: 'image',
      position: position,
      width: size.width,
      url: 'https://example.com/image.png',
    );
    for (final value in <RotatingMemberData>[
      TextElementData(
        id: 'text',
        position: position,
        size: size,
        markdown: '',
        style: const TextNodeStyle(fontFamily: 'Inter'),
      ),
      CodeElementData(
        id: 'code',
        position: position,
        size: size,
        language: CodeLanguage.dart,
        source: '',
        title: '',
        showLineNumbers: true,
      ),
      ShapeElementData(
        id: 'shape',
        position: position,
        size: size,
        kind: ShapeKind.rectangle,
        strokeColor: const ExactColor(0xff000000),
        strokeWidth: 4,
        fillColor: null,
      ),
      image,
      image.copyWith(id: 'pdf', pdf: (title: '', height: size.height, position: initialPdfPosition)),
    ]) {
      for (final rotation in [0.0, 0.7, math.pi]) {
        final turned = value.copyWith(rotation: rotation);
        // The second drag goes past the minimum size.
        for (final delta in const [Offset(60, 80), Offset(-900, -900)]) {
          final resized = turned is MediaElementData
              ? resizeMediaElement(turned, delta, size.aspectRatio)
              : resizeElement(turned, delta) as RotatingMemberData;
          expect(resized, isNot(turned));
          expect(
            (topLeft(resized) - topLeft(turned)).distance,
            lessThan(1e-9),
            reason: '${value.id} turned $rotation, dragged $delta',
          );
        }
      }
    }
  });

  test('media resizing clamps at 200px and allows growth', () {
    final shrunk = resizeMediaElement(
      MediaElementData(id: 'media', position: Offset.zero, width: 300, url: 'https://example.com/image.png'),
      const Offset(-200, -200),
      1,
    );
    expect(shrunk.width, 200);
    expect(resizeMediaElement(shrunk, const Offset(100, 100), 1).width, 300);
  });
}
