// Chooses the options panel for the selected or edited element or drawing tool and binds its edits.
// Used by CanvasPage; element panels and stroke controls stay independent of the canvas.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_actions.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/code/code_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/text/text_tool_settings.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_font_controls.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// ---------- Panel description ----------

/// The element a panel edits. Its lifetime differs after a deletion or in another session.
typedef _Target = ({String id, Object lifetime});
typedef _FrameOptions = ({CanvasColor color, bool inOutline, bool canFit});
typedef _TextOptions = ({TextNodeStyle style, bool inOutline});
typedef _CodeOptions = ({bool lineNumbers, BlockBackgroundKind background});
typedef _LabelOptions = ({String fontFamily, double fontSize, CanvasColor? color});
typedef _ShapeOptions = ({
  ShapeKind kind,
  CanvasColor strokeColor,
  CanvasColor? fillColor,
  double strokeWidth,
  _LabelOptions? label,
});
typedef _ArrowOptions = ({CanvasColor color, ArrowStrokeStyle strokeStyle, double strokeWidth});
typedef _PenOptions = ({CanvasColor color, double width, double? streamline});

/// Describes the panel to show: the element it edits and exactly the values it shows.
/// Equal descriptions need no rebuild, so content and geometry changes never reach the panels.
@immutable
sealed class _Panel<T extends _Target?, O extends Record> {
  const _Panel(this.target, this.options);
  final T target;
  final O options;

  @override
  bool operator ==(Object other) =>
      other is _Panel && other.runtimeType == runtimeType && other.target == target && other.options == options;

  @override
  int get hashCode => Object.hash(target, options);
}

final class _FramePanel extends _Panel<_Target, _FrameOptions> {
  const _FramePanel(super.target, super.options);
}

final class _TextPanel extends _Panel<_Target, _TextOptions> {
  const _TextPanel(super.target, super.options);
}

final class _CodePanel extends _Panel<_Target, _CodeOptions> {
  const _CodePanel(super.target, super.options);
}

/// Edits its target, or the defaults for new shapes when that is null.
final class _ShapePanel extends _Panel<_Target?, _ShapeOptions> {
  const _ShapePanel(super.target, super.options);
}

/// Edits its target, or the defaults for new arrows when that is null.
final class _ArrowPanel extends _Panel<_Target?, _ArrowOptions> {
  const _ArrowPanel(super.target, super.options);
}

/// Edits its target, or the defaults for new strokes when that is null.
final class _PenPanel extends _Panel<_Target?, _PenOptions> {
  const _PenPanel(super.target, super.options);
}

/// The label style of a shape, or null while it has no visible text to style.
_LabelOptions? _labelOf(ShapeElementData shape) => shape.text.trim().isEmpty
    ? null
    : (
        fontFamily: shape.labelFontFamily ?? defaultFontFamily,
        fontSize: shape.labelFontSize ?? defaultShapeLabelFontSize,
        color: shape.labelColor,
      );

_Panel? _panelOf(EditorSession session) {
  if (session.controlsId case final id?) {
    final target = (id: id, lifetime: session.elementLifetime(id)!);
    switch (session.element(id)) {
      case FrameElementData(:final color, :final locked):
        return _FramePanel(target, (
          color: color,
          inOutline: session.isElementInOutline(id),
          canFit: !locked && session.hasMembers(id),
        ));
      case TextElementData(:final style):
        return _TextPanel(target, (style: style, inOutline: session.isElementInOutline(id)));
      case CodeElementData(:final showLineNumbers, :final background):
        return _CodePanel(target, (lineNumbers: showLineNumbers, background: background));
      case final ShapeElementData shape:
        return _ShapePanel(target, (
          kind: shape.kind,
          strokeColor: shape.strokeColor,
          fillColor: shape.fillColor,
          strokeWidth: shape.strokeWidth,
          label: _labelOf(shape),
        ));
      case final ArrowElementData arrow:
        return _ArrowPanel(target, (
          color: arrow.color,
          strokeStyle: arrow.strokeStyle,
          strokeWidth: arrow.strokeWidth,
        ));
      case PenElementData(:final color, :final width):
        return _PenPanel(target, (color: color, width: width, streamline: null));
      case MediaElementData() || null:
        break;
    }
  }
  final defaults = session.defaults;
  return switch (session.tool) {
    CanvasTool.pen => _PenPanel(null, (color: defaults.color, width: defaults.width, streamline: defaults.streamline)),
    CanvasTool.shape => _ShapePanel(null, (
      kind: defaults.shapeKind,
      strokeColor: defaults.shapeColor,
      fillColor: defaults.shapeFill,
      strokeWidth: defaults.shapeWidth,
      label: null,
    )),
    CanvasTool.arrow => _ArrowPanel(null, (
      color: defaults.arrowColor,
      strokeStyle: defaults.arrowStyle,
      strokeWidth: defaults.arrowWidth,
    )),
    _ => null,
  };
}

// ---------- Tool options ----------

/// Shows the options for the selected or edited element, or for the drawing tool in use.
/// Keeps color pickers expanded while the user switches between panels.
class CanvasToolOptions extends StatefulWidget {
  const CanvasToolOptions({required this.enabled, this.loadFont = loadTextFont, super.key});

  /// Whether a live canvas accepts edits. The canvas and its session must be provided when true.
  final bool enabled;
  final Future<void> Function(String) loadFont;

  @override
  State<CanvasToolOptions> createState() => _CanvasToolOptionsState();
}

class _CanvasToolOptionsState extends State<CanvasToolOptions> {
  bool _penColorPickerExpanded = false;
  bool _shapeOutlineColorPickerExpanded = false;
  bool _shapeFillColorPickerExpanded = false;
  bool _shapeLabelColorPickerExpanded = false;
  bool _arrowColorPickerExpanded = false;
  bool _textColorPickerExpanded = false;
  bool _frameColorPickerExpanded = false;

  EditorSession get _session => context.read<EditorSession>();
  CanvasInput get _input => context.read<CanvasInput>();

  @override
  Widget build(BuildContext context) {
    // Null while there is no live canvas.
    final input = context.select<CanvasInput?, CanvasInput?>((input) => input);
    return Listener(
      onPointerDown: input?.optionsPointerDown,
      onPointerUp: input?.pointerUp,
      onPointerCancel: input?.pointerCancel,
      child: ToolOptions(child: widget.enabled ? _buildPanel(context.select(_panelOf)) : null),
    );
  }

  // ---------- Edits ----------

  void _setDefaults(DrawingDefaults Function(DrawingDefaults defaults) change) =>
      _session.setDrawingDefaults(change(_session.defaults));

  // An outgoing panel animates away after its element is deselected, deleted or replaced.
  bool _isCurrent(_Target target) =>
      _session.isLive &&
      _session.controlsId == target.id &&
      identical(_session.elementLifetime(target.id), target.lifetime);

  void _resumeTyping() => context.read<CanvasActions>().resumeEditorFocus();

  /// Runs [act] if [target] can still be edited. An open field stays open.
  void _act(_Target target, VoidCallback act) {
    if (!_isCurrent(target)) return;
    act();
    _resumeTyping();
  }

  // A target's lifetime ends when its element changes type, so a current target keeps the type of its panel.
  void _edit<T extends CanvasElementData>(_Target target, T Function(T) change) =>
      _act(target, () => _input.editOption(target.id, change));

  void _setInOutline(_Target target, {required bool included}) =>
      _act(target, () => _session.setElementInOutline(target.id, included: included));

  void _editText(_Target target, TextNodeStyle Function(TextNodeStyle style) change) =>
      _edit<TextElementData>(target, (text) => text.copyWith(style: change(text.style)));

  _LabelOptions? _currentLabel(_Target target) =>
      _isCurrent(target) ? _labelOf(_session.element(target.id)! as ShapeElementData) : null;

  /// A closing panel must not style a label that has become blank.
  void _editLabel(_Target target, ShapeElementData Function(ShapeElementData shape) change) {
    if (_currentLabel(target) != null) _edit(target, change);
  }

  // ---------- Panels ----------

  Widget? _buildPanel(_Panel? panel) => switch (panel) {
    _FramePanel(:final target, :final options) => FrameToolSettings(
      key: ValueKey(target.id),
      color: options.color,
      inOutline: options.inOutline,
      colorPickerExpanded: _frameColorPickerExpanded,
      onColorChanged: (color) => _edit<FrameElementData>(target, (frame) => frame.copyWith(color: color)),
      onColorPickerExpandedChanged: (expanded) => setState(() => _frameColorPickerExpanded = expanded),
      onOutline: (included) => _setInOutline(target, included: included),
      onFit: options.canFit ? () => _act(target, () => context.read<CanvasActions>().fitFrame(target.id)) : null,
    ),
    _TextPanel(:final target, :final options) => TextToolSettings(
      key: ValueKey('text-settings-${target.id}'),
      style: options.style,
      inOutline: options.inOutline,
      fontSelect: CanvasFontSelect(
        selectKey: const ValueKey('text-font-select'),
        family: options.style.fontFamily,
        readFamily: () =>
            _isCurrent(target) ? (_session.element(target.id)! as TextElementData).style.fontFamily : null,
        loadFont: widget.loadFont,
        onChosen: _resumeTyping,
        onLoaded: (family) => _session.applyLoaded<TextElementData>(
          target.id,
          (text) => text.copyWith(style: text.style.copyWith(fontFamily: family)),
        ),
      ),
      colorPickerExpanded: _textColorPickerExpanded,
      onFontSizeChanged: (size) => _editText(
        target,
        (style) => (style.fontSize ?? defaultTextFontSize) == size ? style : style.copyWith(fontSize: size),
      ),
      onColorChanged: (color) => _editText(target, (style) => style.copyWith(color: color)),
      onBackgroundChanged: (background) => _editText(target, (style) => style.copyWith(background: background)),
      onOutline: (included) => _setInOutline(target, included: included),
      onColorPickerExpandedChanged: (expanded) => setState(() => _textColorPickerExpanded = expanded),
    ),
    _CodePanel(:final target, :final options) => CodeToolSettings(
      key: ValueKey('code-settings-${target.id}'),
      lineNumbers: options.lineNumbers,
      background: options.background,
      onLineNumbersChanged: (value) => _edit<CodeElementData>(target, (code) => code.copyWith(showLineNumbers: value)),
      onBackgroundChanged: (background) =>
          _edit<CodeElementData>(target, (code) => code.copyWith(background: background)),
    ),
    _ShapePanel(:final target, :final options) => _shapeSettings(target, options),
    _ArrowPanel(:final target, :final options) => _arrowSettings(target, options),
    _PenPanel(:final target, :final options) => PenToolSettings(
      key: const ValueKey('draw-settings-panel'),
      color: options.color,
      width: options.width,
      streamline: options.streamline,
      colorPickerExpanded: _penColorPickerExpanded,
      onColorChanged: (color) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(color: color))
          : _edit<PenElementData>(target, (pen) => pen.copyWith(color: color)),
      onColorPickerExpandedChanged: (expanded) => setState(() => _penColorPickerExpanded = expanded),
      onWidthChanged: (width) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(width: width))
          : _edit<PenElementData>(target, (pen) => pen.copyWith(width: width)),
      onStreamlineChanged: (streamline) => _setDefaults((defaults) => defaults.copyWith(streamline: streamline)),
    ),
    null => null,
  };

  Widget _labelSettings(_Target target, _ShapeOptions shape, _LabelOptions label) => ShapeLabelSettings(
    fontSize: label.fontSize,
    color: shapeLabelColor(
      BTheme.of(context).colors,
      label: label.color,
      outline: shape.strokeColor,
      fill: shape.fillColor,
    ),
    fontSelect: CanvasFontSelect(
      selectKey: const ValueKey('shape-label-font-select'),
      family: label.fontFamily,
      readFamily: () => _currentLabel(target)?.fontFamily,
      loadFont: widget.loadFont,
      onChosen: _resumeTyping,
      onLoaded: (family) =>
          _session.applyLoaded<ShapeElementData>(target.id, (shape) => shape.copyWith(labelFontFamily: family)),
    ),
    colorPickerExpanded: _shapeLabelColorPickerExpanded,
    onFontSizeChanged: (size) => _editLabel(
      target,
      (shape) =>
          (shape.labelFontSize ?? defaultShapeLabelFontSize) == size ? shape : shape.copyWith(labelFontSize: size),
    ),
    onColorChanged: (color) => _editLabel(target, (shape) => shape.copyWith(labelColor: color)),
    onUseOutlineColor: label.color == null
        ? null
        : () => _editLabel(target, (shape) => shape.copyWith(clearLabelColor: true)),
    onColorPickerExpandedChanged: (expanded) => setState(() => _shapeLabelColorPickerExpanded = expanded),
  );

  Widget _shapeSettings(_Target? target, _ShapeOptions options) {
    final settings = ShapeToolSettings(
      key: const ValueKey('shape-settings-panel'),
      kind: options.kind,
      strokeColor: options.strokeColor,
      fillColor: options.fillColor,
      strokeWidth: options.strokeWidth,
      outlineColorPickerExpanded: _shapeOutlineColorPickerExpanded,
      fillColorPickerExpanded: _shapeFillColorPickerExpanded,
      labelOptions: switch ((target, options.label)) {
        (final target?, final label?) => _labelSettings(target, options, label),
        _ => null,
      },
      onKindChanged: (kind) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeKind: kind))
          : _edit<ShapeElementData>(target, (shape) => shape.copyWith(kind: kind)),
      onStrokeColorChanged: (color) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeColor: color))
          : _edit<ShapeElementData>(target, (shape) => shape.copyWith(strokeColor: color)),
      onFillColorChanged: (color) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeFill: color, clearShapeFill: color == null))
          : _edit<ShapeElementData>(
              target,
              (shape) => shape.copyWith(fillColor: color, clearFillColor: color == null),
            ),
      onStrokeWidthChanged: (width) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeWidth: width))
          : _edit<ShapeElementData>(target, (shape) => shape.copyWith(strokeWidth: width)),
      onOutlineColorPickerExpandedChanged: (expanded) => setState(() => _shapeOutlineColorPickerExpanded = expanded),
      onFillColorPickerExpandedChanged: (expanded) => setState(() => _shapeFillColorPickerExpanded = expanded),
    );
    return target == null ? settings : KeyedSubtree(key: ObjectKey(target.lifetime), child: settings);
  }

  // One key for new and existing arrows keeps the panel in place when a drawn arrow becomes selected.
  Widget _arrowSettings(_Target? target, _ArrowOptions options) => ArrowToolSettings(
    key: const ValueKey('arrow-settings-panel'),
    color: options.color,
    strokeStyle: options.strokeStyle,
    strokeWidth: options.strokeWidth,
    colorPickerExpanded: _arrowColorPickerExpanded,
    onColorChanged: (color) => target == null
        ? _setDefaults((defaults) => defaults.copyWith(arrowColor: color))
        : _edit<ArrowElementData>(target, (arrow) => arrow.copyWith(color: color)),
    onStrokeStyleChanged: (style) => target == null
        ? _setDefaults((defaults) => defaults.copyWith(arrowStyle: style))
        : _edit<ArrowElementData>(target, (arrow) => arrow.copyWith(strokeStyle: style)),
    onStrokeWidthChanged: (width) => target == null
        ? _setDefaults((defaults) => defaults.copyWith(arrowWidth: width))
        : _edit<ArrowElementData>(target, (arrow) => arrow.copyWith(strokeWidth: width)),
    onColorPickerExpandedChanged: (expanded) => setState(() => _arrowColorPickerExpanded = expanded),
  );
}
