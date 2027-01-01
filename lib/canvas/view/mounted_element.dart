// Groups what the canvas keeps for one element while the document has it.
// Owned by MountedElements, outside lazily culled widgets.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/element_resources.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/widgets.dart';

/// Everything an element's widget shows. Equal states rebuild nothing.
typedef ElementRenderState = ({
  CanvasElementData data,
  bool selected,
  bool locked,
  bool candidate,
  bool showControls,
  EditorField? editing,
  ArrowGeometry? arrowGeometry,
  bool blurEnabled,
});

class MountedElement {
  MountedElement(this.id, this.resources, {required this.size});

  final String id;

  /// Null for arrows, which draw directly from their values.
  final ElementResources? resources;

  /// The size the grid was last told.
  Size size;

  /// Finds the element's box on screen while it is not scrolled out of view.
  final GlobalKey key = GlobalKey();

  /// Null until the canvas first publishes it, before the next frame.
  final ValueNotifier<ElementRenderState?> state = ValueNotifier(null);

  CanvasInputTarget? _target;

  /// Where the element reports presses. Undo can restore the object under the same ID, which needs a new target.
  CanvasInputTarget target(CanvasInput input) {
    final target = _target;
    return target != null && target.attached ? target : _target = input.elementEntry(id);
  }

  /// Stops all work at once. Dispose only after the frame that removes the widgets.
  void detach() => resources?.detach();

  void dispose() {
    state.dispose();
    resources?.dispose();
  }
}
