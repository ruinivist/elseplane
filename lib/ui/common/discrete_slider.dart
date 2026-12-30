// Provides the themed discrete slider used for bounded numeric choices.
// Used by canvas tool settings that edit stepped values.

import 'package:elseplane/theme/keyboard_focus.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Geometry ----------

const _trackHeight = 4.0;
const _thumbDiameter = 16.0;

// ---------- Widgets ----------

/// Renders the stepped slider used for bounded numeric choices.
/// Used by tool settings that expose stepped numeric values.
class DiscreteSlider extends StatelessWidget {
  // ---------- Construction ----------

  const DiscreteSlider({
    required this.value,
    required this.onChanged,
    required this.min,
    required this.max,
    required this.stepSize,
    super.key,
  }) : assert(min < max, 'min must be less than max'),
       assert(stepSize > 0, 'stepSize must be greater than 0'),
       assert(
         value >= min && value <= max,
         'value must be between min and max',
       );

  final double value;
  final ValueChanged<double>? onChanged;
  final double min;
  final double max;
  final double stepSize;

  int get divisions => ((max - min) / stepSize).round();

  String _label(double value) => '${(value / stepSize).round()}';

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;

    return SizedBox(
      height: 56,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Focus(
          canRequestFocus: false,
          child: ListenableBuilder(
            listenable: keyboardFocus,
            builder: (context, _) => SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: colors.accent,
                inactiveTrackColor: colors.divider,
                disabledActiveTrackColor: colors.disabled,
                disabledInactiveTrackColor: colors.divider,
                trackHeight: _trackHeight,
                trackShape: const RoundedRectSliderTrackShape(),
                thumbShape: _DiscreteSliderThumbShape(
                  colors,
                  focused: keyboardFocus.value && Focus.of(context).hasFocus,
                ),
                overlayShape: SliderComponentShape.noOverlay,
                tickMarkShape: SliderTickMarkShape.noTickMark,
                valueIndicatorShape: _DiscreteSliderValueIndicatorShape(theme),
                showValueIndicator: ShowValueIndicator.onDrag,
              ),
              child: Slider(
                key: const ValueKey('discrete-slider'),
                value: value,
                min: min,
                max: max,
                divisions: divisions,
                label: _label(value),
                semanticFormatterCallback: _label,
                onChanged: onChanged == null ? null : (next) => onChanged!(next.clamp(min, max)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------- Slider shapes ----------

class _DiscreteSliderThumbShape extends SliderComponentShape {
  const _DiscreteSliderThumbShape(this.colors, {required this.focused});

  final BColors colors;
  final bool focused;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) {
    return const Size.square(_thumbDiameter);
  }

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final thumbPath = Path()
      ..addOval(
        Rect.fromCircle(
          center: center,
          radius: _thumbDiameter / 2,
        ),
      );
    canvas.drawShadow(thumbPath, colors.shadow, 2, true);

    final thumbColor = Color.lerp(
      colors.inset,
      Color.lerp(
        colors.raised,
        colors.surface,
        activationAnimation.value,
      ),
      enableAnimation.value,
    );
    canvas
      ..drawCircle(
        center,
        _thumbDiameter / 2,
        Paint()..color = thumbColor!,
      )
      ..drawCircle(
        center,
        _thumbDiameter / 2 - 0.5,
        Paint()
          ..color = Color.lerp(colors.divider, colors.controlBorder, enableAnimation.value)!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    if (focused) {
      canvas.drawCircle(
        center,
        _thumbDiameter / 2 + 3, // Leaves a 2 px gap.
        Paint()
          ..color = colors.indicator
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }
}

class _DiscreteSliderValueIndicatorShape extends SliderComponentShape {
  const _DiscreteSliderValueIndicatorShape(this.theme);

  final BTheme theme;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) {
    return const Size(48, 24);
  }

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final progress = activationAnimation.value.clamp(0.0, 1.0);
    final scale = 0.94 + progress * 0.06;
    final label = labelPainter.text?.toPlainText() ?? '';
    final numberPainter = _textPainter(
      label,
      theme.colors.accent,
      textDirection,
      textScaleFactor,
      progress,
    );
    const horizontalPadding = 9.0;
    const pillHeight = 24.0;
    const pillGap = 8.0;
    final pillWidth = numberPainter.width + horizontalPadding * 2;
    final bounds = sizeWithOverflow.isEmpty ? parentBox.size : sizeWithOverflow;
    final left = (center.dx - pillWidth / 2).clamp(
      0.0,
      (bounds.width - pillWidth).clamp(0.0, double.infinity),
    );
    final pillRect = Rect.fromLTWH(
      left,
      center.dy - pillHeight - pillGap,
      pillWidth,
      pillHeight,
    );
    final path = Path()..addRRect(BGeo.radiusMedium.toRRect(pillRect));
    final canvas = context.canvas;
    final drawPath = canvas.drawPath;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale, scale)
      ..translate(-center.dx, -center.dy);
    drawPath(
      path,
      Paint()..color = theme.colors.raised.withValues(alpha: progress),
    );
    drawPath(
      path,
      Paint()
        ..color = theme.colors.divider.withValues(alpha: progress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    final textTop = pillRect.top + (pillHeight - numberPainter.height) / 2;
    numberPainter.paint(
      canvas,
      Offset(pillRect.left + horizontalPadding, textTop),
    );
    canvas.restore();
  }

  TextPainter _textPainter(
    String text,
    Color color,
    TextDirection textDirection,
    double textScaleFactor,
    double opacity,
  ) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: theme.typo.caption.copyWith(color: color.withValues(alpha: opacity)),
      ),
      textDirection: textDirection,
      textScaler: TextScaler.linear(textScaleFactor),
    )..layout();
  }
}
