// Places the transform buttons and the resize handle around the element that shows its controls.
// Mounted inside that element, but painted above every other one.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/element_transform_controls.dart';
import 'package:elseplane/canvas/view/element_types.dart';
import 'package:elseplane/canvas/view/mounted_element.dart';
import 'package:elseplane/canvas/view/object_menu.dart';
import 'package:elseplane/canvas/view/resize_handle.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/icon_drag.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class ElementControlsPortal extends StatefulWidget {
  const ElementControlsPortal({required this.element, super.key});

  final MountedElement element;

  @override
  State<ElementControlsPortal> createState() => _ElementControlsPortalState();
}

class _ElementControlsPortalState extends State<ElementControlsPortal> {
  // Visibility belongs to each mounted portal, including after culling or deletion.
  final _controller = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) {
    final element = widget.element;
    return ListenableBuilder(
      listenable: Listenable.merge([element.state, ?element.resources]),
      builder: (context, _) => switch (element.state.value) {
        null => const SizedBox.shrink(),
        final state => OverlayPortal.overlayChildLayoutBuilder(
          controller: _controller,
          overlayChildBuilder: (context, layout) => _buildControls(context, layout.childPaintTransform, element, state),
          child: const SizedBox.shrink(),
        ),
      },
    );
  }

  Widget _buildControls(BuildContext context, Matrix4 transform, MountedElement element, ElementRenderState state) {
    final input = context.read<CanvasInput>();
    final session = input.session;
    final menu = context.read<ObjectMenuController>();
    final anchor = state.data;
    final target = element.target(input);
    final lock = session.lockChange({anchor.id});
    final body = session.layout.body(anchor).size;
    // A title tab sits above the body.
    final bodyOffset = Offset(0, session.layout.bounds(anchor).height - body.height);
    final controls = elementControls(anchor, element.resources);
    Widget place(Offset offset, Widget child) => Positioned(
      left: 0,
      top: 0,
      child: Transform(
        transform: transform,
        child: Transform.translate(offset: offset, child: child),
      ),
    );
    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          place(
            bodyOffset - Offset(ElementTransformControls.size.width + 10, 0),
            _reveal(
              scaleFrom: Alignment.centerLeft,
              child: state.showControls
                  ? _LiveControls(
                      key: ValueKey(anchor.id),
                      id: anchor.id,
                      target: target,
                      child: ElementTransformControls(
                        key: ValueKey(anchor.id),
                        elementName: anchor.type,
                        locked: state.locked,
                        onLock: lock.ids.isEmpty
                            ? null
                            : () => input.runCommand(
                                () => session
                                  ..endTyping()
                                  ..toggleLock({anchor.id}),
                              ),
                        rotation: anchor is RotatingMemberData ? anchor.rotation : 0,
                        onMove: target.move,
                        onArrange: (bounds) => menu.openArrange(input, bounds),
                        onRotate: controls.canRotate
                            ? (angle) => target.transform(() => session.rotate(anchor.id, angle))
                            : null,
                        onDelete: () => input.runCommand(() => session.delete([anchor.id])),
                        onTransformEnd: target.finish,
                        rotationCenter: () => _centerOnScreen(element, bodyOffset),
                      ),
                    )
                  : const SizedBox(key: ValueKey('text-editing-chrome-hidden')),
            ),
          ),
          if (controls.resizeHandle case final handle?)
            place(
              bodyOffset + body.bottomRight(-handle.inset),
              FractionalTranslation(
                translation: const Offset(-1, -1),
                child: _reveal(
                  stackAlignment: Alignment.bottomRight,
                  scaleFrom: Alignment.bottomRight,
                  child: state.showControls && !state.locked
                      ? _LiveControls(
                          key: ValueKey(anchor.id),
                          id: anchor.id,
                          target: target,
                          child: Builder(
                            builder: (context) => ResizeHandle(
                              key: ValueKey(handle.key),
                              semanticLabel: handle.semanticLabel,
                              showCornerSurface: handle.showCornerSurface,
                              gestures: canvasDragGestures(
                                context,
                                (_) => CallbackDrag(target.resize, onEnd: target.finish),
                              ),
                            ),
                          ),
                        )
                      : SizedBox(key: ValueKey('${handle.key}-hidden')),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The middle of the element's body, which its title tab moves by half of [bodyOffset].
Offset _centerOnScreen(MountedElement element, Offset bodyOffset) {
  final renderObject = element.key.currentContext?.findRenderObject();
  if (renderObject is! RenderBox) return Offset.zero;
  return renderObject.localToGlobal(renderObject.size.center(bodyOffset / 2));
}

/// Animates between [child] and the child before it if their keys differ.
Widget _reveal({
  required Widget child,
  required Alignment scaleFrom,
  AlignmentGeometry stackAlignment = AlignmentDirectional.topStart,
}) => AnimatedSwitcher(
  layoutBuilder: (current, previous) => Stack(alignment: stackAlignment, children: [...previous, ?current]),
  duration: BMotion.reveal,
  reverseDuration: BMotion.dismiss,
  switchInCurve: Curves.easeOutCubic,
  switchOutCurve: Curves.easeOutCubic,
  transitionBuilder: (child, animation) => FadeTransition(
    opacity: animation,
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
      alignment: scaleFrom,
      child: child,
    ),
  ),
  child: child,
);

/// Refuses presses once [id] no longer shows its controls, while they animate away.
class _LiveControls extends StatelessWidget {
  const _LiveControls({required this.id, required this.target, required this.child, super.key});

  final String id;
  final CanvasInputTarget target;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: context.select<EditorSession, bool>((session) => session.controlsId != id),
    child: Listener(
      onPointerDown: (event) => target.pointerDown(event, control: true),
      child: ValueListenableBuilder(
        valueListenable: context.read<CanvasInput>().modifierPressed,
        builder: (context, absorbing, child) => AbsorbPointer(absorbing: absorbing, child: child),
        child: CanvasPressScope(entry: target, child: child),
      ),
    ),
  );
}
