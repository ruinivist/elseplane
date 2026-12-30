// Provides the app's compact HSV color picker.
// Used by editor surfaces that need direct color selection.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Geometry ----------

const _popoverWidth = 232.0;
const _trackHeight = 10.0;
const _handleRadius = 7.0;
const _swatchSize = 20.0;

// ---------- Color control ----------

/// Presents preset colors and an expandable arbitrary color picker.
/// Reports the two apart, because a preset can change with the theme and a custom color never does.
class ColorControl<T extends Object> extends StatefulWidget {
  const ColorControl({
    required this.id,
    required this.presets,
    required this.selected,
    required this.color,
    required this.onPresetChanged,
    required this.onCustomChanged,
    super.key,
  });

  /// Names this control for the page, which keeps its picker open while the user switches between panels.
  final Object id;
  final List<({T value, String label, Color color})> presets;

  /// The chosen preset, or null for a custom color or none.
  final T? selected;

  /// Where a custom color starts.
  final Color color;
  final ValueChanged<T> onPresetChanged;
  final ValueChanged<Color> onCustomChanged;

  @override
  State<ColorControl<T>> createState() => _ColorControlState<T>();
}

class _ColorControlState<T extends Object> extends State<ColorControl<T>> {
  late bool _expanded = PageStorage.of(context).readState(context, identifier: widget.id) as bool? ?? false;

  void _toggle() {
    setState(() => _expanded = !_expanded);
    PageStorage.of(context).writeState(context, _expanded, identifier: widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          children: [
            for (final swatch in widget.presets)
              Tooltip(
                message: swatch.label,
                child: Semantics(
                  button: true,
                  selected: widget.selected == swatch.value,
                  label: 'Use ${swatch.label}',
                  child: IconButton(
                    key: ValueKey('color-preset-${swatch.label}'),
                    style: controlStyle(theme, current: widget.selected == swatch.value, marker: ControlMarker.ring)
                        .merge(
                          BSizes.compactIconButtonStyle,
                        ),
                    onPressed: () => widget.onPresetChanged(swatch.value),
                    icon: DecoratedBox(
                      decoration: BoxDecoration(
                        color: swatch.color,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.divider),
                      ),
                      child: const SizedBox.square(dimension: _swatchSize),
                    ),
                  ),
                ),
              ),
            IconButton(
              key: const ValueKey('color-picker-toggle'),
              tooltip: _expanded ? 'Hide custom color picker' : 'Show custom color picker',
              style: BSizes.compactIconButtonStyle,
              onPressed: _toggle,
              icon: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.raised,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.divider),
                ),
                child: SizedBox.square(
                  dimension: _swatchSize,
                  child: Center(child: Icon(_expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown)),
                ),
              ),
            ),
          ],
        ),
        AnimatedSwitcher(
          duration: BMotion.reveal,
          reverseDuration: BMotion.dismiss,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: [...previousChildren, ?currentChild],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(
              sizeFactor: animation,
              alignment: Alignment.topCenter,
              child: child,
            ),
          ),
          child: _expanded
              ? _ArbitraryColorPicker(
                  key: const ValueKey('color-picker-custom'),
                  color: widget.color,
                  onChanged: widget.onCustomChanged,
                )
              : const SizedBox(
                  key: ValueKey('color-picker-hidden'),
                  width: double.infinity,
                ),
        ),
      ],
    );
  }
}

// ---------- Arbitrary picker ----------

/// Renders a compact saturation, hue, alpha, and hex color editor.
class _ArbitraryColorPicker extends StatefulWidget {
  const _ArbitraryColorPicker({
    required this.color,
    required this.onChanged,
    super.key,
  });

  final Color color;
  final ValueChanged<Color> onChanged;

  @override
  State<_ArbitraryColorPicker> createState() => _ArbitraryColorPickerState();
}

class _ArbitraryColorPickerState extends State<_ArbitraryColorPicker> {
  // ---------- State ----------

  late HSVColor _hsv;
  late double _alpha;
  late final TextEditingController _hexController;
  final _hexFocusNode = FocusNode();

  // ---------- Lifecycle ----------

  @override
  void initState() {
    super.initState();
    _syncFrom(widget.color);
    _hexController = TextEditingController(text: _hex(widget.color));
    _hexFocusNode.addListener(_handleHexFocus);
  }

  @override
  void didUpdateWidget(covariant _ArbitraryColorPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color.toARGB32() == widget.color.toARGB32()) return;
    _syncFrom(widget.color);
    if (!_hexFocusNode.hasFocus) _setHexText(_hex(widget.color));
  }

  @override
  void dispose() {
    _hexFocusNode
      ..removeListener(_handleHexFocus)
      ..dispose();
    _hexController.dispose();
    super.dispose();
  }

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;

    return SizedBox(
      width: _popoverWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          AspectRatio(
            aspectRatio: 1,
            child: _SaturationValuePicker(
              hsv: _hsv,
              colors: colors,
              onChanged: _setSaturationValue,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 16,
            child: _HuePicker(
              hue: _hsv.hue,
              colors: colors,
              onChanged: _setHue,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 16,
            child: _AlphaPicker(
              alpha: _alpha,
              color: _hsv.withAlpha(1).toColor(),
              colors: colors,
              onChanged: _setAlpha,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox.square(
                dimension: _swatchSize,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(_color, colors.canvas),
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.divider),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _hexController,
                  focusNode: _hexFocusNode,
                  maxLength: 9,
                  autocorrect: false,
                  enableSuggestions: false,
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]'))],
                  style: theme.typo.caption,
                  decoration: const InputDecoration(
                    counterText: '',
                    contentPadding: EdgeInsets.all(BSpacing.related),
                  ),
                  onChanged: _setHex,
                  onSubmitted: (_) => _normalizeHex(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------- Changes ----------

  Color get _color => _hsv.withAlpha(_alpha).toColor();

  void _setSaturationValue(double saturation, double value) {
    _change(_hsv.withSaturation(saturation).withValue(value));
  }

  void _setHue(double hue) => _change(_hsv.withHue(hue));

  void _setAlpha(double alpha) {
    setState(() => _alpha = alpha);
    _setHexText(_hex(_color));
    widget.onChanged(_color);
  }

  void _setHex(String value) {
    final digits = value.startsWith('#') ? value.substring(1) : value;
    if (!RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(digits)) return;
    final color = Color(int.parse('ff${digits.substring(0, 6)}', radix: 16));
    final alpha = digits.length == 8 ? int.parse(digits.substring(6), radix: 16) / 255 : 1.0;
    setState(() {
      _alpha = alpha;
      _hsv = HSVColor.fromColor(color).withAlpha(alpha);
    });
    widget.onChanged(_color);
  }

  void _change(HSVColor hsv) {
    setState(() => _hsv = hsv.withAlpha(_alpha));
    _setHexText(_hex(_color));
    widget.onChanged(_color);
  }

  // ---------- Helpers ----------

  void _syncFrom(Color color) {
    _alpha = color.a;
    _hsv = HSVColor.fromColor(color);
  }

  void _handleHexFocus() {
    if (!_hexFocusNode.hasFocus) _normalizeHex();
  }

  void _normalizeHex() => _setHexText(_hex(_color));

  void _setHexText(String value) {
    _hexController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  String _hex(Color color) {
    final argb = color.toARGB32();
    final rgb = (argb & 0x00ffffff).toRadixString(16).padLeft(6, '0');
    final alpha = argb >>> 24;
    final alphaSuffix = alpha != 255 ? alpha.toRadixString(16).padLeft(2, '0') : '';
    return '#${(rgb + alphaSuffix).toUpperCase()}';
  }
}

// ---------- Picker surfaces ----------

class _SaturationValuePicker extends StatelessWidget {
  const _SaturationValuePicker({
    required this.hsv,
    required this.colors,
    required this.onChanged,
  });

  final HSVColor hsv;
  final BColors colors;
  final void Function(double saturation, double value) onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        void update(Offset position) {
          onChanged(
            (position.dx / constraints.maxWidth).clamp(0, 1),
            1 - (position.dy / constraints.maxHeight).clamp(0, 1),
          );
        }

        return Semantics(
          label: 'Saturation and brightness',
          value: '${(hsv.saturation * 100).round()}% saturation, ${(hsv.value * 100).round()}% brightness',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => update(details.localPosition),
              onPanStart: (details) => update(details.localPosition),
              onPanUpdate: (details) => update(details.localPosition),
              child: CustomPaint(
                painter: _SaturationValuePainter(hsv, colors.raised, colors.text),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HuePicker extends StatelessWidget {
  const _HuePicker({required this.hue, required this.colors, required this.onChanged});

  final double hue;
  final BColors colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        void update(Offset position) => onChanged((position.dx / constraints.maxWidth).clamp(0, 1) * 360);

        return Semantics(
          slider: true,
          label: 'Hue',
          value: '${hue.round()} degrees',
          increasedValue: '${(hue + 5).clamp(0, 360).round()} degrees',
          decreasedValue: '${(hue - 5).clamp(0, 360).round()} degrees',
          onIncrease: () => onChanged((hue + 5).clamp(0, 360)),
          onDecrease: () => onChanged((hue - 5).clamp(0, 360)),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => update(details.localPosition),
              onPanStart: (details) => update(details.localPosition),
              onPanUpdate: (details) => update(details.localPosition),
              child: CustomPaint(
                painter: _HuePainter(hue, colors.raised, colors.text),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AlphaPicker extends StatelessWidget {
  const _AlphaPicker({
    required this.alpha,
    required this.color,
    required this.colors,
    required this.onChanged,
  });

  final double alpha;
  final Color color;
  final BColors colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        void update(Offset position) => onChanged((position.dx / constraints.maxWidth).clamp(0, 1));

        return Semantics(
          slider: true,
          label: 'Alpha',
          value: '${(alpha * 100).round()}%',
          increasedValue: '${((alpha + 0.05).clamp(0, 1) * 100).round()}%',
          decreasedValue: '${((alpha - 0.05).clamp(0, 1) * 100).round()}%',
          onIncrease: () => onChanged((alpha + 0.05).clamp(0, 1)),
          onDecrease: () => onChanged((alpha - 0.05).clamp(0, 1)),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => update(details.localPosition),
              onPanStart: (details) => update(details.localPosition),
              onPanUpdate: (details) => update(details.localPosition),
              child: CustomPaint(
                painter: _AlphaPainter(alpha, color, colors.canvas, colors.divider, colors.raised, colors.text),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------- Painting ----------

// The picker draws color itself, so these never follow the theme.
// ignore: theme_lints/raw_color, the square mixes the hue with white and black
const Color _white = Colors.white;
// ignore: theme_lints/raw_color, the square mixes the hue with white and black
const Color _black = Colors.black;

class _SaturationValuePainter extends CustomPainter {
  const _SaturationValuePainter(this.hsv, this.handle, this.handleBorder);

  final HSVColor hsv;
  final Color handle;
  final Color handleBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas
      ..save()
      ..clipRRect(BGeo.radiusMedium.toRRect(rect))
      // Without a layer, the clip smooths each gradient apart and the color shows through the dark corners.
      ..saveLayer(rect, Paint())
      ..drawRect(rect, Paint()..color = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor())
      ..drawRect(
        rect,
        Paint()..shader = const LinearGradient(colors: [_white, Colors.transparent]).createShader(rect),
      )
      ..drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, _black],
          ).createShader(rect),
      )
      ..restore()
      ..restore();

    _paintHandle(
      canvas,
      Offset(
        (hsv.saturation * size.width).clamp(_handleRadius, size.width - _handleRadius),
        ((1 - hsv.value) * size.height).clamp(_handleRadius, size.height - _handleRadius),
      ),
      handle,
      handleBorder,
    );
  }

  @override
  bool shouldRepaint(_SaturationValuePainter oldDelegate) =>
      oldDelegate.hsv != hsv || oldDelegate.handle != handle || oldDelegate.handleBorder != handleBorder;
}

class _HuePainter extends CustomPainter {
  const _HuePainter(this.hue, this.handle, this.handleBorder);

  static final List<Color> _colors = [
    for (var hue = 0.0; hue <= 360; hue += 60) HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
  ];

  final double hue;
  final Color handle;
  final Color handleBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final track = Rect.fromLTWH(0, (size.height - _trackHeight) / 2, size.width, _trackHeight);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(track, Radius.circular(track.height / 2)))
      ..drawRect(track, Paint()..shader = LinearGradient(colors: _colors).createShader(track))
      ..restore();
    _paintHandle(
      canvas,
      Offset(
        (hue / 360 * size.width).clamp(_handleRadius, size.width - _handleRadius),
        size.height / 2,
      ),
      handle,
      handleBorder,
    );
  }

  @override
  bool shouldRepaint(_HuePainter oldDelegate) =>
      oldDelegate.hue != hue || oldDelegate.handle != handle || oldDelegate.handleBorder != handleBorder;
}

class _AlphaPainter extends CustomPainter {
  const _AlphaPainter(this.alpha, this.color, this.background, this.checker, this.handle, this.handleBorder);

  final double alpha;
  final Color color;
  final Color background;
  final Color checker;
  final Color handle;
  final Color handleBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final track = Rect.fromLTWH(0, (size.height - _trackHeight) / 2, size.width, _trackHeight);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(track, Radius.circular(track.height / 2)))
      ..drawRect(track, Paint()..color = background);
    _paintCheckerboard(canvas, track, checker, 5);
    canvas
      ..drawRect(
        track,
        Paint()..shader = LinearGradient(colors: [color.withValues(alpha: 0), color]).createShader(track),
      )
      ..restore();
    _paintHandle(
      canvas,
      Offset(
        (alpha * size.width).clamp(_handleRadius, size.width - _handleRadius),
        size.height / 2,
      ),
      handle,
      handleBorder,
    );
  }

  @override
  bool shouldRepaint(_AlphaPainter oldDelegate) =>
      oldDelegate.alpha != alpha ||
      oldDelegate.color != color ||
      oldDelegate.background != background ||
      oldDelegate.checker != checker ||
      oldDelegate.handle != handle ||
      oldDelegate.handleBorder != handleBorder;
}

void _paintCheckerboard(Canvas canvas, Rect rect, Color checker, double square) {
  for (var y = rect.top; y < rect.bottom; y += square) {
    for (var x = rect.left; x < rect.right; x += square) {
      if (((x - rect.left) ~/ square + (y - rect.top) ~/ square).isEven) {
        canvas.drawRect(Rect.fromLTWH(x, y, square, square), Paint()..color = checker);
      }
    }
  }
}

void _paintHandle(Canvas canvas, Offset center, Color fill, Color border) {
  canvas
    ..drawCircle(center.translate(0, 1), _handleRadius, Paint()..color = _black.withValues(alpha: 0.16))
    ..drawCircle(center, _handleRadius, Paint()..color = fill)
    ..drawCircle(
      center,
      _handleRadius - 0.5,
      Paint()
        ..color = border.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke,
    );
}
