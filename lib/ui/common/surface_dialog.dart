// Provides themed dialog surfaces and confirmation layouts.
// Used by application settings and canvas replacement or deletion prompts.

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:material_ui/material_ui.dart';

Future<T?> showScaleDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dimmed = true,
  bool barrierDismissible = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _ScaleDialogRoute<T>(
      context: context,
      builder: builder,
      barrierColor: dimmed ? BTheme.of(context).colors.backdrop : Colors.transparent,
      barrierDismissible: barrierDismissible,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
    ),
  );
}

class _ScaleDialogRoute<T> extends DialogRoute<T> {
  _ScaleDialogRoute({
    required super.context,
    required super.builder,
    required super.barrierColor,
    required super.barrierDismissible,
    required super.themes,
    required super.traversalEdgeBehavior,
  });

  // Flutter keeps the color from when the dialog opened. This one follows a theme change.
  @override
  Widget buildModalBarrier() => barrierColor == Colors.transparent
      ? super.buildModalBarrier()
      : Builder(
          builder: (context) => AnimatedModalBarrier(
            color: animation!.drive(
              ColorTween(
                begin: Colors.transparent,
                end: BTheme.of(context).colors.backdrop,
              ).chain(CurveTween(curve: barrierCurve)),
            ),
            dismissible: barrierDismissible,
            semanticsLabel: barrierLabel,
            barrierSemanticsDismissible: semanticsDismissible,
          ),
        );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => ScaleTransition(
    scale: animation.drive(Tween<double>(begin: 0.94, end: 1).chain(CurveTween(curve: Curves.easeOut))),
    child: child,
  );
}

// ---------- Dialog shell ----------

class SurfaceDialog extends StatelessWidget {
  const SurfaceDialog({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    insetPadding: const EdgeInsets.all(16),
    child: Surface(kind: SurfaceKind.dialog, child: child),
  );
}

// ---------- Confirmation ----------

class SurfaceConfirmationDialog extends StatelessWidget {
  const SurfaceConfirmationDialog({
    required this.title,
    required this.content,
    required this.actions,
    this.focusesContent = false,
    super.key,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;

  /// Whether the content takes focus itself. Otherwise the dialog does, so Enter chooses nothing yet.
  final bool focusesContent;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return SurfaceDialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
        child: IntrinsicWidth(
          child: Focus(
            autofocus: !focusesContent,
            canRequestFocus: !focusesContent,
            skipTraversal: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          namesRoute: true,
                          child: DefaultTextStyle(style: theme.typo.label, child: title),
                        ),
                        const SizedBox(height: 16),
                        DefaultTextStyle(style: theme.typo.body, child: content),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                  child: OverflowBar(alignment: MainAxisAlignment.end, spacing: 8, children: actions),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
