// Renders shared movement, rotation, arrangement, and deletion controls for canvas elements.
// Used by the canvas overlay for the one object that shows its buttons.

import 'dart:math' as math;

import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/icon_drag.dart';
import 'package:flutter/gestures.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Controls ----------

class ElementTransformControls extends StatelessWidget {
  const ElementTransformControls({
    required this.elementName,
    required this.rotation,
    required this.onMove,
    required this.onDelete,
    required this.onArrange,
    required this.onTransformEnd,
    required this.rotationCenter,
    this.onRotate,
    this.onLock,
    this.locked = false,
    super.key,
  });

  final String elementName;
  final VoidCallback? onLock;
  final bool locked;
  final double rotation;
  final ValueChanged<Offset> onMove;
  final ValueChanged<double>? onRotate;
  final VoidCallback onDelete;
  final ValueChanged<Rect> onArrange;
  final VoidCallback onTransformEnd;
  final ValueGetter<Offset> rotationCenter;

  static const Size size = BSizes.defaultIconButtonSize;

  Widget _button(String action, String tooltip, IconData icon, VoidCallback? onPressed) => SizedBox.fromSize(
    size: size,
    child: IconButton(
      key: ValueKey('$elementName-block-$action-control'),
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 20,
      padding: EdgeInsets.zero,
      icon: Icon(icon),
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Keeps Tab from jumping between these buttons and the options panel.
    return FocusTraversalGroup(
      child: SizedBox(
        width: size.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!locked)
              IconDrag(
                createGestures: canvasDragGestures,
                key: ValueKey('$elementName-block-handle'),
                semanticLabel: 'Move $elementName block',
                onDragStart: (_) => CallbackDrag(onMove, onEnd: onTransformEnd),
                icon: const Icon(Icons.drag_indicator, size: 20),
              ),
            if (onRotate case final onRotate? when !locked)
              IconDrag(
                createGestures: canvasDragGestures,
                key: ValueKey('$elementName-block-rotate-control'),
                semanticLabel: 'Rotate $elementName block',
                onDragStart: (position) => _ElementRotateDrag(
                  position,
                  center: rotationCenter,
                  rotation: rotation,
                  onRotate: onRotate,
                  onEnd: onTransformEnd,
                ),
                icon: const Icon(Icons.rotate_right, size: 20),
              ),
            Builder(
              builder: (context) => _button(
                'arrange',
                'Arrange',
                LucideIcons.layers,
                () {
                  final box = context.findRenderObject()! as RenderBox;
                  onArrange(MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size));
                },
              ),
            ),
            _button(
              'lock',
              onLock == null
                  ? 'Locked by frame'
                  : locked
                  ? 'Unlock'
                  : 'Lock',
              locked && onLock != null ? Icons.lock_open : Icons.lock_outline,
              onLock,
            ),
            _button(
              'delete',
              'Delete',
              Icons.delete_outline,
              onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- Gestures ----------

class _ElementRotateDrag extends Drag {
  _ElementRotateDrag(
    this._pointer, {
    required this.center,
    required this._rotation,
    required this.onRotate,
    required this.onEnd,
  });

  /// Read on every update, because closing a field on press can still change the element's height.
  final ValueGetter<Offset> center;
  final ValueChanged<double> onRotate;
  final VoidCallback onEnd;
  Offset _pointer;
  double _rotation;

  @override
  void update(DragUpdateDetails details) {
    final center = this.center();
    var delta = _pointerAngle(details.globalPosition, center) - _pointerAngle(_pointer, center);
    if (delta > math.pi) delta -= math.pi * 2;
    if (delta < -math.pi) delta += math.pi * 2;
    _rotation += delta;
    _pointer = details.globalPosition;
    onRotate(_rotation);
  }

  @override
  void end(DragEndDetails details) => onEnd();
}

double _pointerAngle(Offset pointer, Offset center) => math.atan2(pointer.dy - center.dy, pointer.dx - center.dx);
