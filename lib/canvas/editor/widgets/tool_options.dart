// Provides the animated surface that hosts tool options, and the settings inside it.
// Used by the panel for each tool and element.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/pointer_scroll_boundary.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:flutter/widgets.dart';
import 'package:scroll_animator/scroll_animator.dart';

// ---------- Widgets ----------

class ToolOptions extends StatelessWidget {
  // ---------- Construction ----------

  const ToolOptions({required this.child, super.key});

  final Widget? child;

  // ---------- Geometry ----------

  static const contentWidth = 160.0;
  static const double outerWidth = contentWidth + BSpacing.panel * 2;

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: BMotion.reveal,
      reverseDuration: BMotion.dismiss,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topRight,
        clipBehavior: Clip.none,
        children: [...previousChildren, ?currentChild],
      ),
      transitionBuilder: (child, animation) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(animation),
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Surface(
              child: PointerScrollBoundary(
                child: AnimatedPrimaryScrollController(
                  child: SingleChildScrollView(
                    primary: true,
                    padding: const EdgeInsets.all(BSpacing.panel),
                    child: SizedBox(width: contentWidth, child: child),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// One named option in the panel.
class ToolSetting extends StatelessWidget {
  const ToolSetting(this.label, {required this.child, super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    spacing: BSpacing.tight,
    children: [
      Text(label, style: BTheme.of(context).typo.label),
      child,
    ],
  );
}

/// The background of a text or code block.
class BackgroundSetting extends StatelessWidget {
  const BackgroundSetting({required this.value, required this.onChanged, super.key});

  final BlockBackgroundKind value;
  final ValueChanged<BlockBackgroundKind> onChanged;

  @override
  Widget build(BuildContext context) => ToolSetting(
    'Background',
    child: Select<BlockBackgroundKind>(
      value: value,
      options: const [
        SelectOption(value: BlockBackgroundKind.transparent, label: 'Transparent'),
        SelectOption(value: BlockBackgroundKind.card, label: 'Card'),
        SelectOption(value: BlockBackgroundKind.glass, label: 'Glass'),
      ],
      onChanged: onChanged,
    ),
  );
}
