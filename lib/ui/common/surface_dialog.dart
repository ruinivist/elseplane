// Provides themed dialog surfaces and confirmation layouts.
// Used by Settings, Find, Explorer and every question or form with buttons below it.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:material_ui/material_ui.dart';

Future<T?> showScaleDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dimmed = true,
  bool barrierDismissible = true,
}) => Navigator.of(context, rootNavigator: true).push(
  scaleDialogRoute(context: context, builder: builder, dimmed: dimmed, barrierDismissible: barrierDismissible),
);

/// The route of [showScaleDialog], for a dialog that the app itself removes again. Belongs on the root navigator.
Route<T> scaleDialogRoute<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dimmed = true,
  bool barrierDismissible = true,
}) => _ScaleDialogRoute<T>(
  context: context,
  builder: builder,
  barrierColor: dimmed ? BTheme.of(context).colors.backdrop : Colors.transparent,
  barrierDismissible: barrierDismissible,
  themes: InheritedTheme.capture(from: context, to: Navigator.of(context, rootNavigator: true).context),
  traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
);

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
    child: Surface(child: child),
  );
}

// ---------- Confirmation ----------

/// Asks a yes or no question. [danger] marks an answer that loses something.
Future<bool> showConfirmation(
  BuildContext context, {
  required String title,
  required Widget content,
  required String action,
  bool danger = false,
}) async =>
    await showScaleDialog<bool>(
      context: context,
      builder: (context) => SurfaceConfirmationDialog(
        title: Text(title),
        content: content,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            style: danger ? filledStyle(BTheme.of(context), danger: true) : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// A title, and content if there is any, above a row of buttons.
class SurfaceConfirmationDialog extends StatelessWidget {
  const SurfaceConfirmationDialog({
    required this.title,
    required this.actions,
    this.content,
    this.focusesContent = false,
    super.key,
  });

  static const double _maxWidth = 560;

  /// The width of content that keeps the dialog at its widest.
  static const double maxContentWidth = _maxWidth - 2 * BSpacing.dialog;

  final Widget title;
  final Widget? content;
  final List<Widget> actions;

  /// Whether the content or a button takes focus itself. Otherwise the dialog does, so Enter chooses nothing yet.
  final bool focusesContent;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return SurfaceDialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: _maxWidth),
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
                    padding: const EdgeInsets.fromLTRB(
                      BSpacing.dialog,
                      BSpacing.dialog,
                      BSpacing.dialog,
                      BSpacing.group,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          namesRoute: true,
                          child: DefaultTextStyle(style: theme.typo.label, child: title),
                        ),
                        if (content case final content?) ...[
                          const SizedBox(height: BSpacing.group),
                          DefaultTextStyle(style: theme.typo.body, child: content),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(BSpacing.dialog, 0, BSpacing.dialog, BSpacing.group),
                  child: OverflowBar(alignment: MainAxisAlignment.end, spacing: BSpacing.related, children: actions),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
