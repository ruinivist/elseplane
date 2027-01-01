// Shows the handles of the one selected arrow above the canvas content.
// Used by CanvasView.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/mounted_elements.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:flutter/widgets.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:provider/provider.dart';

class ArrowHandles extends StatelessWidget {
  const ArrowHandles({required this.elements, super.key});

  final MountedElements elements;

  @override
  Widget build(BuildContext context) {
    // The lifetime differs when undo restores an equal arrow, which is mounted anew.
    final shown = context.select<EditorSession, ({String id, Object? lifetime})?>((session) {
      final value = session.element(session.controlsId);
      return value is ArrowElementData && !session.isLocked(value.id)
          ? (id: value.id, lifetime: session.elementLifetime(value.id))
          : null;
    });
    if (shown == null) return const SizedBox.shrink();
    final gesture = context.select<CanvasInput, WidgetGesture?>(
      (input) => switch (input.gesture) {
        final WidgetGesture gesture when gesture.id == shown.id => gesture,
        _ => null,
      },
    );
    final element = elements[shown.id]!;
    final target = element.target(context.read<CanvasInput>());
    final grid = context.read<LazyCanvasController>();
    return ListenableBuilder(
      listenable: Listenable.merge([grid, element.state, gesture]),
      builder: (context, _) => Listener(
        onPointerDown: (event) => target.pointerDown(event, control: true),
        child: CanvasPressScope(
          entry: target,
          child: ArrowEditor(
            key: ValueKey(shown.id),
            geometry: element.state.value!.arrowGeometry!,
            snapPoint: gesture?.arrowEnd?.snapPoint,
            canvasOffset: grid.offset,
            canvasScale: grid.scale,
          ),
        ),
      ),
    );
  }
}
