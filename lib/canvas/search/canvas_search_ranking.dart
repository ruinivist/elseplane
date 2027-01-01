// Turns the worker's hits into the results that Find lists.

import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/search/canvas_search_client.dart';
import 'package:elseplane/canvas/session/editor_session.dart';

typedef CanvasFindRow = ({
  CanvasElementData element,
  Object lifetime,
  String title,
  String excerpt,
});

/// Lists the elements that matched, nearest to [origin] first. Equal distances keep the document's order.
List<CanvasFindRow> rankCanvasSearch(EditorSession session, Offset origin, CanvasSearchResults results) {
  final ranked = <({CanvasFindRow row, double distance, int order})>[];
  for (final (order, element) in results.document.elements.indexed) {
    final hit = results.hits[element.id];
    final lifetime = session.elementLifetime(element.id);
    if (hit == null || lifetime == null) continue;
    ranked.add((
      row: (element: element, lifetime: lifetime, title: hit[1], excerpt: hit[2]),
      distance: (session.layout.jumpCenter(session.element(element.id)!) - origin).distanceSquared,
      order: order,
    ));
  }
  ranked.sort((a, b) {
    final nearby = a.distance.compareTo(b.distance);
    return nearby == 0 ? a.order.compareTo(b.order) : nearby;
  });
  return [for (final item in ranked) item.row];
}
