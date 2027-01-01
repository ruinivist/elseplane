// Holds what differs between element types on the canvas.
// Every switch names all types, so the compiler lists what a new type needs.

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/document/media_source.dart';
import 'package:elseplane/canvas/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/elements/element_resources.dart';
import 'package:elseplane/canvas/elements/frame/frame_editor_resources.dart';
import 'package:elseplane/canvas/elements/frame/frame_element_view.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/elements/media/media_resources.dart';
import 'package:elseplane/canvas/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/elements/pen/pen_resources.dart';
import 'package:elseplane/canvas/elements/shape/shape_editor_resources.dart';
import 'package:elseplane/canvas/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/canvas/geometry/shape_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/mounted_element.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/widgets.dart';

// ---------- Resources and widget ----------

/// What the element keeps while it is scrolled out of view. Arrows keep nothing.
ElementResources? createElementResources(CanvasElementData value, EditorSession session, Attachments attachments) =>
    switch (value) {
      FrameElementData() => FrameEditorResources(session, value),
      TextElementData() => TextEditorResources(session, value, attachments),
      CodeElementData() => CodeEditorResources(session, value),
      MediaElementData() => MediaResources(session, value, attachments),
      PenElementData() => PenResources(session, value),
      ShapeElementData() => ShapeEditorResources(session, value, attachments),
      ArrowElementData() => null,
    };

Widget buildElement(
  ElementRenderState state, {
  required ElementResources? resources,
  required CanvasInputTarget target,
  required EditorSession session,
}) => switch (state.data) {
  final FrameElementData a => FrameElementView(
    frame: a,
    resources: resources! as FrameEditorResources,
    onActivate: target.activate,
    onActivateWithoutPress: target.activateWithoutPress,
    selected: state.selected,
    highlight: state.candidate,
  ),
  final TextElementData a => TextElementView(
    data: a,
    resources: resources! as TextEditorResources,
    selected: state.selected,
    blurEnabled: state.blurEnabled,
    onActivate: target.activate,
    onEdit: () => target.activate(edit: EditorField.markdown),
    onInteract: target.interact,
  ),
  final CodeElementData a => CodeElementView(
    data: a,
    resources: resources! as CodeEditorResources,
    selected: state.selected,
    showControls: state.showControls,
    blurEnabled: state.blurEnabled,
    onActivate: target.activate,
    onEdit: () => target.activate(edit: EditorField.source),
    onInteract: target.interact,
    // An option counts as part of whichever field is open, so it stays open.
    onOptionPointerDown: (event) => target.pointerDown(event, control: true, field: session.editing?.field),
  ),
  final MediaElementData a => MediaElementView(
    data: a,
    resources: resources! as MediaResources,
    selected: state.selected,
    showControls: state.showControls,
    blurEnabled: state.blurEnabled,
    onActivate: target.activate,
    onEditUrl: () => target.activate(edit: EditorField.mediaUrl),
    onActivateLink: (openLink, {required fromPointer}) =>
        fromPointer ? target.activate(onReselect: openLink) : target.activateWithoutPress(onReselect: openLink),
    onControlPointerDown: (event) => target.pointerDown(event, control: true),
  ),
  final ShapeElementData a => ShapeElementView(
    data: a,
    resources: resources! as ShapeEditorResources,
    selected: state.selected,
    onActivate: target.activate,
  ),
  final PenElementData a => PenElementView(
    data: a,
    resources: resources! as PenResources,
    selected: state.selected,
    onTap: target.activate,
  ),
  final ArrowElementData a => ArrowElementView(
    data: a,
    geometry: state.arrowGeometry!,
    selected: state.selected,
    onActivate: target.activate,
  ),
};

// ---------- Presses ----------

typedef ElementActions = ({VoidCallback? onDoubleClick, VoidCallback? onSemanticTap});

/// What a double-click and an accessibility tap do, beyond what the element's own widget handles.
ElementActions elementActions(CanvasElementData value, ElementResources? resources, CanvasInputTarget target) {
  VoidCallback edit(EditorField field) =>
      () => target.activateWithoutPress(edit: field);
  return switch (value) {
    // A frame has its own action on its tab.
    FrameElementData() => (onDoubleClick: null, onSemanticTap: null),
    TextElementData() => (onDoubleClick: null, onSemanticTap: edit(EditorField.markdown)),
    CodeElementData() => (onDoubleClick: null, onSemanticTap: edit(EditorField.source)),
    MediaElementData() => (
      onDoubleClick: null,
      onSemanticTap: (resources! as MediaResources).canRotate
          ? target.activateWithoutPress
          : edit(EditorField.mediaUrl),
    ),
    ShapeElementData() => (
      onDoubleClick: () => target.activate(edit: EditorField.markdown),
      onSemanticTap: target.activateWithoutPress,
    ),
    PenElementData() || ArrowElementData() => (onDoubleClick: null, onSemanticTap: target.activateWithoutPress),
  };
}

typedef ElementLine = ({double width, List<List<Offset>> Function() points});

/// The visible line that a press may just miss, relative to the element's corner. Null if the whole box is solid.
ElementLine? elementLine(BuildContext context, ElementRenderState state, ElementResources? resources) =>
    switch (state.data) {
      PenElementData() => (width: 0, points: () => (resources! as PenResources).edge),
      ArrowElementData(:final strokeWidth) => (
        width: strokeWidth,
        points: () {
          final geometry = state.arrowGeometry!;
          return pathLines(geometry.shift(-geometry.bounds(strokeWidth).topLeft).outlinePath);
        },
      ),
      ShapeElementData(:final kind, :final size, :final strokeWidth) => (
        width: strokeWidth,
        points: () => pathLines(shapePath(kind, Offset.zero & size)),
      ),
      final FrameElementData a => (
        width: frameBorderWidth,
        points: () => pathLines(frameLayout(context, a, resources! as FrameEditorResources).outline),
      ),
      TextElementData() || CodeElementData() || MediaElementData() => null,
    };

// ---------- Controls ----------

typedef ResizeHandleSpec = ({Offset inset, String key, String semanticLabel, bool showCornerSurface});
typedef ElementControls = ({bool canRotate, ResizeHandleSpec? resizeHandle});

/// Which transforms the controls around the element offer.
ElementControls elementControls(CanvasElementData value, ElementResources? resources) {
  ResizeHandleSpec handle(String key, String label, {Offset inset = Offset.zero, bool cornerSurface = false}) =>
      (inset: inset, key: key, semanticLabel: label, showCornerSurface: cornerSurface);
  return switch (value) {
    TextElementData() => (
      canRotate: true,
      resizeHandle: handle('text-block-resize-handle', 'Resize text block', inset: const Offset(2, 2)),
    ),
    CodeElementData() => (
      canRotate: true,
      resizeHandle: handle('code-block-resize-handle', 'Resize code block'),
    ),
    ShapeElementData() => (canRotate: true, resizeHandle: handle('shape-resize-handle', 'Resize shape')),
    FrameElementData() => (canRotate: false, resizeHandle: handle('frame-resize-handle', 'Resize frame')),
    MediaElementData() when (resources! as MediaResources).canRotate => (
      canRotate: true,
      resizeHandle: handle('media-resize-handle', 'Resize media', cornerSurface: true),
    ),
    MediaElementData() || PenElementData() || ArrowElementData() => (canRotate: false, resizeHandle: null),
  };
}

// ---------- Glass ----------

/// How far the glass halo reaches past its surface, so neighbors under it keep their blur.
final double _glassHaloOutset =
    BGeo.glassShadow.offset.distance + BGeo.glassShadow.spreadRadius.abs() + 3 * BGeo.glassShadow.blurSigma;

typedef ElementBackdrop = ({bool glass, double paintOutset});

/// Whether the element blurs what is behind it, and how far it paints past its bounds.
/// Null for frames, which don't count as something behind glass.
ElementBackdrop? elementBackdrop(CanvasElementData value) {
  ElementBackdrop card(BlockBackgroundKind background) => switch (background) {
    BlockBackgroundKind.glass => (glass: true, paintOutset: _glassHaloOutset),
    BlockBackgroundKind.card => (glass: false, paintOutset: _glassHaloOutset),
    BlockBackgroundKind.transparent => (glass: false, paintOutset: 0),
  };
  return switch (value) {
    FrameElementData() => null,
    TextElementData(:final style) => card(style.background),
    CodeElementData(:final background) => card(background),
    MediaElementData(pdf: _?) => card(BlockBackgroundKind.card),
    MediaElementData(:final url) => card(
      isImageMediaSource(url) ? BlockBackgroundKind.transparent : BlockBackgroundKind.glass,
    ),
    // Default miter joins can extend to four times the stroke's half-width.
    ShapeElementData(:final strokeWidth) => (glass: false, paintOutset: 2 * strokeWidth),
    PenElementData() || ArrowElementData() => (glass: false, paintOutset: 0),
  };
}

// ---------- Find ----------

/// The type shown beside a Find result.
String elementFindLabel(CanvasElementData value) => switch (value) {
  TextElementData() => 'Markdown',
  CodeElementData() => 'Code',
  FrameElementData() => 'Frame',
  MediaElementData() => 'PDF',
  ShapeElementData() => 'Shape',
  // Neither has text to find.
  PenElementData() => 'Pen',
  ArrowElementData() => 'Arrow',
};
