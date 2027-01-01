// Shows one element on the grid, with its click margin and its controls.
// The grid mounts it only near the viewport. What must survive that lives in MountedElement.

import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/element_controls.dart';
import 'package:elseplane/canvas/view/element_types.dart';
import 'package:elseplane/canvas/view/mounted_element.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:provider/provider.dart';

/// How far from its visible line an element can be pressed, in screen pixels.
const _clickMargin = 8.0;

class MountedElementView extends StatelessWidget {
  MountedElementView({required this.element, required this.controlsAnchorId}) : super(key: element.key);

  final MountedElement element;

  /// The element that hosts the controls, shared by all elements of the canvas.
  final ValueListenable<String?> controlsAnchorId;

  @override
  Widget build(BuildContext context) => _ClickMargin(
    closest: (position) => _closestInMargin(context, position),
    child: RepaintBoundary(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ValueListenableBuilder(
            valueListenable: element.state,
            builder: (context, state, _) =>
                state == null ? const SizedBox.shrink() : _ElementBody(element: element, state: state),
          ),
          Positioned.fill(
            child: ValueListenableBuilder(
              valueListenable: controlsAnchorId,
              builder: (context, anchorId, _) => anchorId != element.id
                  ? const SizedBox.shrink()
                  : ListenableBuilder(
                      listenable: Listenable.merge([element.state, ?element.resources]),
                      builder: (context, _) => element.state.value == null
                          ? const SizedBox.shrink()
                          // One key per canvas, so the controls animate from one element to the next.
                          : ElementControlsPortal(key: GlobalObjectKey(controlsAnchorId), element: element),
                    ),
            ),
          ),
        ],
      ),
    ),
  );

  /// The closest point of the element's visible line, or null if [position] is outside its click margin.
  Offset? _closestInMargin(BuildContext context, Offset position) {
    final state = element.state.value;
    final line = state == null ? null : elementLine(context, state, element.resources);
    if (line == null) return null;
    final reach = _clickMargin / context.read<LazyCanvasController>().scale + line.width / 2;
    if (!(Offset.zero & element.size).inflate(reach).contains(position)) return null;
    final point = closestPoint(position, line.points());
    return (point - position).distance <= reach ? point : null;
  }
}

/// Draws the element and takes its presses, which a tool or a held modifier leaves to the canvas.
class _ElementBody extends StatelessWidget {
  const _ElementBody({required this.element, required this.state});

  final MountedElement element;
  final ElementRenderState state;

  @override
  Widget build(BuildContext context) {
    final input = context.read<CanvasInput>();
    final session = input.session;
    final target = element.target(input);
    final actions = elementActions(state.data, element.resources, target);
    return Listener(
      onPointerDown: (event) {
        if (session.tool == CanvasTool.select) target.pointerDown(event, onDoubleClick: actions.onDoubleClick);
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([session.toolListenable, input.modifierPressed]),
        builder: (context, child) => _ShapedAbsorbPointer(
          absorbing: session.tool != CanvasTool.select || input.modifierPressed.value,
          child: child,
        ),
        child: CanvasPressScope(
          entry: target,
          onSemanticTap: actions.onSemanticTap,
          child: buildElement(state, resources: element.resources, target: target, session: session),
        ),
      ),
    );
  }
}

// ---------- Hit testing ----------

/// Presses its child at the [closest] point of its line when a press just misses it.
class _ClickMargin extends SingleChildRenderObjectWidget {
  const _ClickMargin({required this.closest, super.child});

  final Offset? Function(Offset position) closest;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderClickMargin(closest);
}

class _RenderClickMargin extends RenderProxyBox {
  _RenderClickMargin(this.closest);

  final Offset? Function(Offset position) closest;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (super.hitTest(result, position: position)) return true;
    final point = closest(position);
    if (point == null) return false;
    // A box does not count its own right and bottom edge.
    final inside = Offset(point.dx.clamp(0, size.width - 1e-6), point.dy.clamp(0, size.height - 1e-6));
    return super.hitTest(result, position: inside);
  }
}

/// Absorbs pointers only where [child] actually hits, instead of its whole box.
class _ShapedAbsorbPointer extends AbsorbPointer {
  const _ShapedAbsorbPointer({required super.absorbing, super.child});

  @override
  RenderAbsorbPointer createRenderObject(BuildContext context) => _RenderShapedAbsorbPointer(absorbing: absorbing);
}

class _RenderShapedAbsorbPointer extends RenderAbsorbPointer {
  _RenderShapedAbsorbPointer({super.absorbing});

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => absorbing
      ? child?.hitTest(BoxHitTestResult(), position: position) ?? false
      : super.hitTest(result, position: position);
}
