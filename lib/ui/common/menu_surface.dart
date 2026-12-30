// Provides a transparent native menu shell and one bounded themed surface.
// Used by selects, context menus, and their native submenus.

import 'dart:math' as math;

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/pointer_scroll_boundary.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scroll_animator/scroll_animator.dart';

// ---------- Native shell ----------

MenuStyle menuShellStyle({double Function()? width, AlignmentGeometry? alignment}) => MenuStyle(
  backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  shadowColor: const WidgetStatePropertyAll(Colors.transparent),
  elevation: const WidgetStatePropertyAll(0),
  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
  minimumSize: const WidgetStatePropertyAll(Size.zero),
  fixedSize: width == null ? null : WidgetStateProperty.resolveWith((_) => Size.fromWidth(width())),
  maximumSize: const WidgetStatePropertyAll(Size.infinite),
  visualDensity: VisualDensity.standard,
  side: const WidgetStatePropertyAll(BorderSide.none),
  shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
  alignment: alignment,
);

// ---------- Menu content ----------

class MenuSurface extends StatelessWidget {
  const MenuSurface({required this.children, this.scrollable = true, super.key});

  final List<Widget> children;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    return PointerScrollBoundary(
      child: Surface(
        borderRadius: BGeo.radiusMedium,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.max(0, media.size.height - media.padding.vertical - media.viewInsets.bottom - 48),
          ),
          child: scrollable
              ? AnimatedPrimaryScrollController(
                  child: SingleChildScrollView(
                    primary: true,
                    padding: const EdgeInsets.all(BSpacing.tight),
                    child: content,
                  ),
                )
              : Padding(padding: const EdgeInsets.all(BSpacing.tight), child: content),
        ),
      ),
    );
  }
}
