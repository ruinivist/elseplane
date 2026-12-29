// Renders the floating command strip for a multi-object selection and positions it beside the group.

import 'dart:math' as math;

import 'package:elseplane/canvas/editor/widgets/element_transform_controls.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Popup ----------

class SelectionPopup extends StatelessWidget {
  const SelectionPopup({
    required this.count,
    required this.lock,
    required this.onArrange,
    required this.onLock,
    required this.onFrame,
    required this.onDuplicate,
    required this.onDelete,
    super.key,
  });

  final int count;

  /// Whether [onLock] locks or unlocks.
  final bool lock;
  final ValueChanged<Rect> onArrange;
  final VoidCallback? onLock;
  final VoidCallback? onFrame;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  Widget _button(String tooltip, IconData icon, VoidCallback? onPressed) => SizedBox.fromSize(
    size: ElementTransformControls.size,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 20,
      padding: EdgeInsets.zero,
      icon: Icon(icon),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return Surface(
      child: SizedBox(
        width: ElementTransformControls.size.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: '$count selected',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  '$count',
                  style: theme.typo.label.copyWith(color: theme.colors.textSecondary),
                ),
              ),
            ),
            Builder(
              builder: (context) => _button(
                'Arrange',
                LucideIcons.layers,
                () {
                  final box = context.findRenderObject()! as RenderBox;
                  onArrange(box.localToGlobal(Offset.zero) & box.size);
                },
              ),
            ),
            _button(
              onLock == null
                  ? 'Locked by frame'
                  : lock
                  ? 'Lock'
                  : 'Unlock',
              lock && onLock != null ? Icons.lock_open : Icons.lock_outline,
              onLock,
            ),
            _button('Frame selection', LucideIcons.frame, onFrame),
            _button('Duplicate', LucideIcons.copy, onDuplicate),
            _button('Delete', Icons.delete_outline, onDelete),
          ],
        ),
      ),
    );
  }
}

// ---------- Layout ----------

class SelectionPopupLayout extends SingleChildLayoutDelegate {
  const SelectionPopupLayout({required this.group, required this.safeArea});

  /// Matches the gap beside ElementTransformControls.
  static const double gap = 10;

  final Rect group;
  final EdgeInsets safeArea;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = safeArea.left;
    final maxX = math.max(minX, size.width - safeArea.right - childSize.width);
    final minY = safeArea.top;
    final maxY = math.max(minY, size.height - safeArea.bottom - childSize.height);
    final left = group.left - gap - childSize.width;
    final right = group.right + gap;
    final x = left >= minX
        ? left
        : right <= maxX
        ? right
        : minX;
    return Offset(x.clamp(minX, maxX), group.top.clamp(minY, maxY));
  }

  @override
  bool shouldRelayout(SelectionPopupLayout oldDelegate) =>
      group != oldDelegate.group || safeArea != oldDelegate.safeArea;
}
