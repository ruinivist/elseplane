// Captures self-contained selections and gives their copies fresh identities.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:uuid/uuid.dart';

/// Cut takes a frame's contents and Delete does not, on purpose; see docs/specs/frames.md.
List<CanvasElementData> captureElements(
  EditorSession session,
  Iterable<String> targets,
  ArrowGeometry Function(ArrowElementData) resolveArrow,
) {
  final ids = session.withFrameMembers(targets);
  final captured = <CanvasElementData>[];
  for (var value in session.document.elements) {
    if (!ids.contains(value.id)) continue;
    if (value is ArrowElementData) {
      final geometry = resolveArrow(value);
      value = value.copyWith(
        start: geometry.start,
        end: geometry.end,
        clearStartAttachment: !ids.contains(value.startAttachment?.targetId),
        clearEndAttachment: !ids.contains(value.endAttachment?.targetId),
      );
    }
    if (value is FrameMemberData && value.frameId != null && !ids.contains(value.frameId)) {
      value = value.copyWith(clearFrameId: true);
    }
    captured.add(value);
  }
  return captured;
}

/// The source is a captured selection or a validated clipboard payload.
({Map<String, String> ids, List<CanvasElementData> elements}) cloneElements(List<CanvasElementData> elements) {
  final ids = {for (final value in elements) value.id: const Uuid().v4()};
  ArrowAttachment? remap(ArrowAttachment? attachment) =>
      attachment == null ? null : ArrowAttachment(targetId: ids[attachment.targetId]!, side: attachment.side);
  return (
    ids: ids,
    elements: [
      for (final value in elements)
        if (value is ArrowElementData)
          value.copyWith(
            id: ids[value.id],
            locked: false,
            frameId: ids[value.frameId],
            startAttachment: remap(value.startAttachment),
            endAttachment: remap(value.endAttachment),
          )
        else if (value is FrameMemberData)
          value.copyWith(id: ids[value.id], locked: false, frameId: ids[value.frameId])
        else
          value.copyWith(id: ids[value.id], locked: false),
    ],
  );
}

/// The copies to select: a copied frame stands for the contents copied with it.
Set<String> topLevelIds(Iterable<CanvasElementData> copies) {
  final ids = {for (final value in copies) value.id};
  return {
    for (final value in copies)
      if (value is! FrameMemberData || !ids.contains(value.frameId)) value.id,
  };
}
