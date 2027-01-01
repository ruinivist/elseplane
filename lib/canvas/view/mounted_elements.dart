// Projects the open document into the grid and keeps what each element shows up to date.
// Owned by CanvasView, one per open canvas.

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/gestures/arrow_end_drag.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/input/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/element_types.dart';
import 'package:elseplane/canvas/view/glass_backdrops.dart';
import 'package:elseplane/canvas/view/mounted_element.dart';
import 'package:elseplane/canvas/view/mounted_element_view.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';

/// The element being typed in, painted above the others. Frames stay below their members.
String? foregroundIdOf(EditorSession session) => switch (session.editing?.id) {
  final id? when session.element(id) is! FrameElementData => id,
  _ => null,
};

double _rotation(CanvasElementData value) => value is RotatingMemberData ? value.rotation : 0;

class MountedElements {
  MountedElements({required this.input, required this.grid, required this.attachments});

  final CanvasInput input;
  final LazyCanvasController grid;
  final Attachments attachments;

  /// The layout that the grid shows.
  CanvasLayout? _layout;
  final _byId = <String, MountedElement>{};
  final _glass = GlassBackdrops();

  /// The arrow that the grid shows with a dragged end.
  String? _draggedArrowId;

  /// The last element that showed its controls, which hosts them while they animate away.
  final ValueNotifier<String?> _controlsAnchorId = ValueNotifier(null);

  EditorSession get _session => input.session;
  List<CanvasElementData> get _elements => _layout?.elements ?? const [];

  MountedElement? operator [](String? id) => _byId[id];

  // ---------- Following the document ----------

  /// Shows the current document. Only a new layout moves, adds or removes elements.
  void update() {
    final layout = _session.layout;
    if (!identical(_layout, layout)) {
      _retire([
        for (final value in _elements)
          if (layout.element(value.id)?.runtimeType != value.runtimeType) value.id,
      ]);
      _layout = layout;
      for (final value in _elements) {
        _byId.containsKey(value.id) ? _syncGeometry(value) : _mount(value);
      }
      grid.setChildOrder([for (final value in _elements) value.id]);
      _updateBackdrops();
    } else {
      _glass.update(foregroundId: foregroundIdOf(_session));
    }
    if (_session.controlsId case final id?) _controlsAnchorId.value = id;
    if (_draggedArrowId != _arrowEnd?.id) _syncDraggedArrow();
    publish();
  }

  /// Shows an arrow where its end is dragged.
  void arrowEndMoved() {
    _syncDraggedArrow();
    publish();
  }

  /// Tells each element what it shows now. Only elements that changed rebuild.
  void publish() {
    final candidates = {
      ..._session.drops(input.moving).values,
      if (_arrowEnd?.arrow case final arrow? when _session.canDrop(arrow)) ..._session.resolveFrames([arrow]).values,
    };
    final editing = _session.editing;
    final controlsId = _session.controlsId;
    final selected = switch (input.gesture) {
      MarqueeGesture(:final ids?) => ids,
      _ => _session.selectedIds,
    };
    for (final value in _elements) {
      final id = value.id;
      _byId[id]!.state.value = (
        data: value,
        selected: selected.contains(id),
        locked: _session.isLocked(id),
        candidate: candidates.contains(id),
        showControls: controlsId == id,
        editing: editing?.id == id ? editing?.field : null,
        arrowGeometry: value is ArrowElementData ? _shownArrow(id) : null,
        blurEnabled: !_glass.isClear(id),
      );
    }
  }

  // ---------- Mounting ----------

  void _mount(CanvasElementData value) {
    final resources = createElementResources(value, _session, attachments)?..canFocus = input.enabled;
    final bounds = _shownBounds(value);
    final element = _byId[value.id] = MountedElement(value.id, resources, size: bounds.size);
    grid.addChild(
      bounds.topLeft,
      MountedElementView(element: element, controlsAnchorId: _controlsAnchorId),
      id: value.id,
      childSize: bounds.size,
      rotation: _rotation(value),
    );
  }

  void _retire(List<String> ids) {
    if (ids.isEmpty) return;
    if (ids.contains(_controlsAnchorId.value)) _controlsAnchorId.value = null;
    final retired = [for (final id in ids) _byId.remove(id)!..detach()];
    ids.forEach(grid.removeChild);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final element in retired) {
        element.dispose();
      }
    });
  }

  /// Takes every element off the grid. Their widgets let go of them in the next frame.
  void dispose() {
    _retire(_byId.keys.toList());
    _layout = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _controlsAnchorId.dispose());
  }

  // ---------- Geometry ----------

  ArrowEndDrag? get _arrowEnd => switch (input.gesture) {
    WidgetGesture(:final arrowEnd) => arrowEnd,
    _ => null,
  };

  /// The line on screen, which follows the pointer while one of its ends is dragged.
  ArrowGeometry _shownArrow(String id) => switch (_arrowEnd?.arrow) {
    final arrow? when arrow.id == id => _session.layout.resolveArrow(arrow),
    _ => _session.layout.arrow(id),
  };

  Rect _shownBounds(CanvasElementData value) =>
      value is ArrowElementData ? _shownArrow(value.id).bounds(value.strokeWidth) : _session.layout.bounds(value);

  /// Moves an arrow to where its end is dragged, or as it is saved once the drag is over.
  void _syncDraggedArrow() {
    final arrow = _session.element(_arrowEnd?.id ?? _draggedArrowId);
    _draggedArrowId = _arrowEnd?.id;
    if (arrow == null) return;
    _syncGeometry(arrow);
    _updateBackdrops();
  }

  void _syncGeometry(CanvasElementData value) {
    final element = _byId[value.id]!;
    final bounds = _shownBounds(value);
    grid.update(
      value.id,
      position: bounds.topLeft,
      rotation: _rotation(value),
      childSize: bounds.size != element.size ? bounds.size : null,
    );
    element.size = bounds.size;
  }

  void _updateBackdrops() => _glass.update(
    foregroundId: foregroundIdOf(_session),
    backToFront: [
      for (final value in _elements)
        if (elementBackdrop(value) case (:final glass, :final paintOutset))
          (
            value.id,
            (
              bounds: rotatedBackdropBounds(_shownBounds(value), _rotation(value)),
              paintOutset: paintOutset + 1,
              glass: glass,
            ),
          ),
    ],
  );

  // ---------- Hit testing ----------

  /// The elements at a point on screen, back to front, by what each of them lets through.
  Iterable<String> hitTest(Offset globalPosition) sync* {
    for (final value in _elements) {
      final box = _byId[value.id]!.key.currentContext?.findRenderObject();
      if (box is RenderBox && box.hitTest(BoxHitTestResult(), position: box.globalToLocal(globalPosition))) {
        yield value.id;
      }
    }
  }
}
