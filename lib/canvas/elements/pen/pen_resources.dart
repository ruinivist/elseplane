// Retains cached pen geometry for accepted stroke values.
// Used by stroke views while the session owns movement and selection.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/element_resources.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';

// ---------- Resources ----------

/// Adapts persisted pen data to a rendered path and canvas movement.
/// Used by selection, hit testing, and stroke rendering.
class PenResources extends ElementResources<PenElementData> {
  PenResources(super.session, super.data) {
    _measure();
  }

  /// The stroke's box, relative to its position.
  late Rect bounds;

  /// The painted line, relative to the corner of [bounds].
  late Path path;

  List<List<Offset>>? _edge;

  /// The edge of [path], worked out when a press first needs it.
  List<List<Offset>> get edge => _edge ??= pathLines(path);

  void _measure() {
    bounds = penBounds(data.points, data.width);
    path = createPenPath(data.points, data.width, data.streamline).shift(-bounds.topLeft);
    _edge = null;
  }

  @override
  void synchronizeData(PenElementData previous, {required bool restored}) {
    if (identical(previous.points, data.points) &&
        previous.width == data.width &&
        previous.streamline == data.streamline) {
      return;
    }
    _measure();
  }

  @override
  Offset get canvasPosition => data.position + bounds.topLeft;

  @override
  Size get canvasSize => bounds.size;
}
