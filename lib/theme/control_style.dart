// Draws every state of a control: hover, press, current, keyboard focus and disabled.
// Used by the button themes and by rows, tools and swatches.

import 'package:elseplane/theme/keyboard_focus.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Styles ----------

/// What a current item shows besides its color.
enum ControlMarker { bar, line, ring }

/// A control without its own look. [filled] gives it a background at rest, like an outlined button.
/// [quiet] text is supporting text until the control is used.
/// [focused] shows the keyboard outline on an item that keys reach while focus stays elsewhere.
ButtonStyle controlStyle(
  BTheme theme, {
  bool current = false,
  ControlMarker? marker,
  bool focused = false,
  bool danger = false,
  bool quiet = false,
  bool filled = false,
  BorderRadius radius = BGeo.radiusMedium,
}) {
  final colors = theme.colors;
  // The ring already marks a current color, so it has no background.
  final (rest, hover, pressed) = current && marker != ControlMarker.ring
      ? (colors.current, colors.currentHover, colors.pressed)
      : filled
      ? (colors.control, colors.controlHover, colors.controlPressed)
      : (Colors.transparent, colors.hover, colors.pressed);
  Color? foreground(Set<WidgetState> states, Color rest) => states.contains(WidgetState.disabled)
      ? colors.disabled
      : danger
      ? colors.danger
      : rest;
  return _baseStyle(colors.indicator, radius, marker: current ? marker : null, focused: focused).copyWith(
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      final active = current || states.contains(WidgetState.hovered) || states.contains(WidgetState.pressed);
      return foreground(
        states,
        active
            ? colors.strong
            : quiet
            ? colors.secondary
            : colors.text,
      );
    }),
    iconColor: WidgetStateProperty.resolveWith((states) => foreground(states, colors.secondary)),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return filled ? rest : Colors.transparent;
      if (states.contains(WidgetState.pressed)) return pressed;
      return states.contains(WidgetState.hovered) ? hover : rest;
    }),
  );
}

/// A full-width row in a list or menu. Pass [padding] when the row aligns with something else.
ButtonStyle rowStyle(
  BTheme theme, {
  bool current = false,
  ControlMarker? marker,
  bool focused = false,
  bool danger = false,
  BorderRadius radius = BGeo.radiusSmall,
  double height = BSizes.controlMedium,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: BSpacing.panel),
}) => controlStyle(theme, current: current, marker: marker, focused: focused, danger: danger, radius: radius).copyWith(
  textStyle: WidgetStatePropertyAll(theme.typo.body),
  padding: WidgetStatePropertyAll(padding),
  minimumSize: WidgetStatePropertyAll(Size(0, height)),
  alignment: AlignmentDirectional.centerStart,
);

/// The main button of a group, or with [danger] the one that confirms a loss.
ButtonStyle filledStyle(BTheme theme, {bool danger = false}) {
  final colors = theme.colors;
  final (fill, label) = danger ? (colors.dangerFill, colors.onDanger) : (colors.action, colors.onAction);
  final foreground = WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled) ? colors.disabled : label,
  );
  return _baseStyle(label, BGeo.radiusMedium).copyWith(
    foregroundColor: foreground,
    iconColor: foreground,
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return colors.inset;
      final strength = states.contains(WidgetState.pressed)
          ? 0.12
          : states.contains(WidgetState.hovered)
          ? 0.06
          : 0.0;
      return Color.lerp(fill, label, strength);
    }),
  );
}

// Material's own overlay would paint each state a second time, and its animation would delay a theme switch.
ButtonStyle _baseStyle(Color outline, BorderRadius radius, {ControlMarker? marker, bool focused = false}) =>
    ButtonStyle(
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      animationDuration: Duration.zero,
      mouseCursor: WidgetStateMouseCursor.clickable,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)),
      backgroundBuilder: (_, states, child) => CustomPaint(
        foregroundPainter: ControlPainter(
          outline,
          radius,
          marker: marker,
          focused: focused || states.contains(WidgetState.focused),
        ),
        child: child,
      ),
    );

// ---------- Outline and marker ----------

/// Draws the keyboard outline inside the edge, and the marker of a current item.
class ControlPainter extends CustomPainter {
  ControlPainter(this.color, this.radius, {required this.focused, this.marker}) : super(repaint: keyboardFocus);

  final Color color;
  final BorderRadius radius;
  final bool focused;
  final ControlMarker? marker;

  static const _outlineWidth = 2.0;

  bool get outlineVisible => focused && keyboardFocus.value;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final paint = Paint()..color = color;
    void drawPill(Rect rect) => canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(2)), paint);
    switch (marker) {
      case ControlMarker.bar:
        drawPill(Rect.fromLTRB(3, 4, 6, size.height - 4));
      case ControlMarker.line:
        drawPill(Rect.fromCenter(center: Offset(size.width / 2, size.height - 5), width: 8, height: 2));
      case ControlMarker.ring:
        final ring = RRect.fromRectAndRadius(bounds.deflate(2), Radius.circular(size.shortestSide));
        canvas.drawDRRect(ring, ring.deflate(_outlineWidth), paint);
      case null:
    }
    if (outlineVisible) {
      // On the edge itself, a button's clip or a Glass edge would fade the outline.
      final edge = radius.toRRect(bounds).deflate(1);
      canvas.drawDRRect(edge, edge.deflate(_outlineWidth), paint);
    }
  }

  @override
  bool shouldRepaint(ControlPainter oldDelegate) =>
      color != oldDelegate.color ||
      radius != oldDelegate.radius ||
      focused != oldDelegate.focused ||
      marker != oldDelegate.marker;
}
