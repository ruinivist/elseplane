// Answers where everything in a document is.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_anchor_geometry.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/media_geometry.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';

/// The positions of one document's elements. Each answer is worked out when asked for.
///
/// Methods that take a value also accept one that isn't in the document, such as a preview.
/// Its arrow ends still attach to the document's elements.
class CanvasLayout {
  CanvasLayout(CanvasDocument document, {required this.urlPanelHeight}) : elements = document.elements;

  /// Back to front.
  final List<CanvasElementData> elements;

  /// The height of the link field, which a media block shows until it has usable media.
  final double urlPanelHeight;

  late final Map<String, CanvasElementData> _byId = {for (final value in elements) value.id: value};
  final _arrows = <String, ArrowGeometry>{};

  CanvasElementData? element(String? id) => _byId[id];

  // ---------- Elements ----------

  /// Everything the element occupies before it is rotated around the center of this rectangle.
  /// Includes the title tab of frames, code blocks and PDFs.
  Rect bounds(CanvasElementData value) => switch (value) {
    FrameElementData() => FrameGeometry.outerBounds(value),
    ArrowElementData() => _geometry(value).bounds(value.strokeWidth),
    _ => elementBounds(
      value,
      codeTitleHeight: elementTitleHeight,
      mediaSize: value is MediaElementData ? mediaBlockSize(value, urlPanelHeight: urlPanelHeight) : Size.zero,
    ),
  };

  /// The upright rectangle that a frame or a group around the element has to enclose.
  Rect fitBounds(CanvasElementData value) => switch (value) {
    ArrowElementData() => bounds(value),
    ShapeElementData() => rotatedBounds(bounds(value).inflate(value.strokeWidth / 2), value.rotation),
    TextElementData() ||
    CodeElementData() ||
    MediaElementData() ||
    FrameElementData() ||
    PenElementData() => rotatedBounds(bounds(value), _rotation(value)),
  };

  /// The element without its title tab, before it is rotated around the center of this rectangle.
  Rect body(CanvasElementData value) => switch (value) {
    FrameElementData() => frameBody(value),
    CodeElementData(:final position, :final size) => position & size,
    MediaElementData(:final position, :final width, pdf: final pdf?) => position & Size(width, pdf.height),
    TextElementData() ||
    MediaElementData() ||
    ShapeElementData() ||
    PenElementData() ||
    ArrowElementData() => bounds(value),
  };

  /// The point that decides which frame the element belongs to.
  Offset center(CanvasElementData value) => body(value).center;

  /// The point that Find and the outline bring to the middle of the window.
  Offset jumpCenter(CanvasElementData value) => value is FrameElementData ? center(value) : bounds(value).center;

  /// The body of a new or fitted frame around [values].
  Rect frameAround(Iterable<CanvasElementData> values) => fittedFrame(values.map(fitBounds));

  double _rotation(CanvasElementData value) => value is RotatingMemberData ? value.rotation : 0;

  // ---------- Arrows ----------

  /// The line of a saved arrow.
  ArrowGeometry arrow(String id) => _arrows[id] ??= resolveArrow(_byId[id]! as ArrowElementData);

  /// The line of any arrow. A preview shares the ID of the saved arrow, so this remembers nothing.
  ArrowGeometry resolveArrow(ArrowElementData value) => ArrowGeometry(
    start: anchor(value.startAttachment) ?? value.start,
    controls: value.controls,
    end: anchor(value.endAttachment) ?? value.end,
  );

  ArrowGeometry _geometry(ArrowElementData value) =>
      identical(_byId[value.id], value) ? arrow(value.id) : resolveArrow(value);

  /// Where [attachment] holds an arrow's end, or null without an element to hold it.
  Offset? anchor(ArrowAttachment? attachment) {
    final target = _byId[attachment?.targetId];
    return target != null && isArrowAttachmentTarget(target) ? _anchorFrame(target).point(attachment!.side) : null;
  }

  /// The attachment point that an arrow end at [requested] snaps to, with the view at [scale].
  ArrowSnap? snapArrow(Offset requested, {required double scale}) {
    ArrowSnap? best;
    var bestDistance = double.infinity;
    for (final value in elements.reversed) {
      if (!isArrowAttachmentTarget(value)) continue;
      final frame = _anchorFrame(value);
      final inside = frame.contains(requested);
      for (final side in ArrowAnchorSide.values) {
        final position = frame.point(side);
        final distance = (position - requested).distance * scale;
        if (distance < bestDistance && (inside || distance <= 12)) {
          bestDistance = distance;
          best = (attachment: ArrowAttachment(targetId: value.id, side: side), position: position);
        }
      }
    }
    return best;
  }

  ArrowAnchorFrame _anchorFrame(CanvasElementData value) => ArrowAnchorFrame(
    body: body(value),
    rotation: _rotation(value),
    shape: value is ShapeElementData ? value.kind : null,
  );

  // ---------- Stacking order ----------

  /// The back-to-front IDs after [action] moves [ids] together, or null if it changes nothing.
  List<String>? arrangedOrder(Set<String> ids, ArrangeAction action) {
    final order = [for (final value in elements) value.id];
    final moved = order.where(ids.contains).toList();
    if (moved.isEmpty) return null;
    final others = order.where((id) => !ids.contains(id)).toList();
    final index = switch (action) {
      ArrangeAction.front => others.length,
      ArrangeAction.back => 0,
      ArrangeAction.forward => switch (_nearestOverlap(moved, elements.skip(order.indexOf(moved.last) + 1))) {
        final id? => others.indexOf(id) + 1,
        null => null,
      },
      ArrangeAction.backward => switch (_nearestOverlap(
        moved,
        elements.reversed.skip(order.length - order.indexOf(moved.first)),
      )) {
        final id? => others.indexOf(id),
        null => null,
      },
    };
    if (index == null) return null;
    others.insertAll(index, moved);
    return order.indexed.every((entry) => others[entry.$1] == entry.$2) ? null : others;
  }

  /// The first of [candidates] that overlaps one of [ids].
  String? _nearestOverlap(List<String> ids, Iterable<CanvasElementData> candidates) {
    final outlines = [for (final id in ids) _outline(_byId[id]!)];
    return candidates
        .where((value) {
          final outline = _outline(value);
          return outlines.any((other) => _overlap(other, outline));
        })
        .firstOrNull
        ?.id;
  }

  /// The edge of [bounds], turned with the element.
  Path _outline(CanvasElementData value) {
    final rect = bounds(value);
    final center = rect.size.center(Offset.zero);
    final cosine = math.cos(_rotation(value));
    final sine = math.sin(_rotation(value));
    final matrix = Float64List(16)
      ..setAll(0, [cosine, sine])
      ..setAll(4, [-sine, cosine])
      ..[10] = 1
      ..setAll(12, [
        rect.left + center.dx - cosine * center.dx + sine * center.dy,
        rect.top + center.dy - sine * center.dx - cosine * center.dy,
        0,
        1,
      ]);
    return (Path()..addRect(Offset.zero & rect.size)).transform(matrix);
  }

  bool _overlap(Path a, Path b) =>
      a.getBounds().overlaps(b.getBounds()) && !Path.combine(PathOperation.intersect, a, b).getBounds().isEmpty;
}

enum ArrangeAction { forward, backward, front, back }
