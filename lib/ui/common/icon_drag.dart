// Provides elseplane's draggable icon control.
// Used by canvas controls that start pointer transformations.

import 'package:elseplane/theme/sizes.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

// ---------- Gestures ----------

GestureRecognizerFactoryWithHandlers<ImmediateMultiDragGestureRecognizer> immediateDragGestureFactory(
  GestureMultiDragStartCallback onStart,
) {
  return GestureRecognizerFactoryWithHandlers<ImmediateMultiDragGestureRecognizer>(
    () => ImmediateMultiDragGestureRecognizer(
      supportedDevices: const {
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      },
    ),
    (recognizer) => recognizer.onStart = onStart,
  );
}

class CallbackDrag extends Drag {
  CallbackDrag(this.onUpdate, {this.onEnd});

  final ValueChanged<Offset> onUpdate;
  final VoidCallback? onEnd;

  @override
  void update(DragUpdateDetails details) {
    // Flutter reports a zero delta on press, and a click must not count as a drag.
    if (details.delta != Offset.zero) onUpdate(details.delta);
  }

  @override
  void end(DragEndDetails details) => onEnd?.call();
}

// ---------- Widgets ----------

class IconDrag extends StatelessWidget {
  // ---------- Construction ----------

  const IconDrag({
    required this.icon,
    required this.semanticLabel,
    required this.onDragStart,
    this.createGestures,
    super.key,
  });

  final Widget icon;
  final String semanticLabel;
  final GestureMultiDragStartCallback onDragStart;
  final Map<Type, GestureRecognizerFactory> Function(BuildContext, GestureMultiDragStartCallback)? createGestures;

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Semantics(
        button: true,
        label: semanticLabel,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures:
              createGestures?.call(context, onDragStart) ??
              {
                ImmediateMultiDragGestureRecognizer: immediateDragGestureFactory(onDragStart),
              },
          child: SizedBox.square(
            dimension: BSizes.defaultIconButtonSize.width,
            child: Center(
              child: IconTheme.merge(
                data: const IconThemeData(size: BSizes.defaultIconSize),
                child: icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
