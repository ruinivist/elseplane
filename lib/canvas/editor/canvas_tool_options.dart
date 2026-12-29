// Chooses the options panel for the active element or drawing tool and binds its edits.
// Used by CanvasPage; element panels and stroke controls stay independent of the canvas.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_actions.dart';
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
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// ---------- Panel description ----------

/// The element a panel edits. Its lifetime differs after a deletion or in another session.
typedef _Target = ({String id, Object lifetime});
typedef _FrameOptions = ({bool inOutline, bool canFit});
typedef _TextOptions = ({TextNodeStyle style, bool inOutline});
typedef _CodeOptions = ({bool lineNumbers, BlockBackgroundKind background});
typedef _LabelOptions = ({String fontFamily, double fontSize, Color color, bool ownColor});
typedef _ShapeOptions = ({
  ShapeKind kind,
  Color strokeColor,
  Color? fillColor,
  double strokeWidth,
  _LabelOptions? label,
});
typedef _ArrowOptions = ({Color color, ArrowStrokeStyle strokeStyle, double strokeWidth});
typedef _PenOptions = ({Color color, double width, double streamline});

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

final class _PenPanel extends _Panel<Null, _PenOptions> {
  const _PenPanel(_PenOptions options) : super(null, options);
}

/// The label style of a shape, or null while it has no visible text to style.
_LabelOptions? _labelOf(ShapeElementData shape) => shape.text.trim().isEmpty
    ? null
    : (
        fontFamily: shape.labelFontFamily ?? defaultFontFamily,
        fontSize: shape.labelFontSize ?? defaultShapeLabelFontSize,
        color: shape.labelColor ?? shape.strokeColor,
        ownColor: shape.labelColor != null,
      );

_Panel? _panelOf(EditorSession session) {
  if (session.activeId case final id?) {
    final target = (id: id, lifetime: session.elementLifetime(id)!);
    switch (session.element(id)) {
      case FrameElementData(:final locked):
        return _FramePanel(target, (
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
      case MediaElementData() || PenElementData() || null:
        break;
    }
  }
  final defaults = session.defaults;
  return switch (session.tool) {
    CanvasTool.pen => _PenPanel((color: defaults.color, width: defaults.width, streamline: defaults.streamline)),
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

/// Shows the options for the active element, or for the drawing tool in use.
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

  EditorSession get _session => context.read<EditorSession>();
  CanvasInput get _input => context.read<CanvasInput>();

  @override
  Widget build(BuildContext context) =>
      ToolOptions(child: widget.enabled ? _buildPanel(context.select(_panelOf)) : null);

  // ---------- Edits ----------

  void _setDefaults(DrawingDefaults Function(DrawingDefaults defaults) change) =>
      _session.setDrawingDefaults(change(_session.defaults));

  // An outgoing panel animates away after its element is deactivated, deleted or replaced.
  bool _isCurrent(_Target target) =>
      _session.isLive &&
      _session.activeId == target.id &&
      identical(_session.elementLifetime(target.id), target.lifetime);

  /// Applies [change] as its own undo step if [target] can still be edited.
  void _edit(_Target target, void Function(EditorSession session) change, {bool closeEditor = true}) {
    if (!_isCurrent(target)) return;
    if (closeEditor) _closeEditor(target);
    final session = _session..finishOperation();
    change(session);
    session.finishOperation();
  }

  void _closeEditor(_Target target) {
    final editing = _session.editing;
    if (editing?.id != target.id) return;
    _session.editField(null);
    if (editing?.field == EditorField.shapeText) FocusManager.instance.primaryFocus?.unfocus();
  }

  void _setInOutline(_Target target, {required bool included}) {
    if (!_isCurrent(target)) return;
    _session
      ..editField(null)
      ..setElementInOutline(target.id, included: included);
  }

  // A target's lifetime ends when its element changes type, so a current target keeps the type of its panel.
  TextNodeStyle _textStyle(_Target target) => (_session.element(target.id)! as TextElementData).style;

  void _editText(_Target target, TextNodeStyle Function(TextNodeStyle style) change, {bool closeEditor = true}) =>
      _edit(
        target,
        (session) => session.setTextStyle(target.id, change(_textStyle(target))),
        closeEditor: closeEditor,
      );

  _LabelOptions? _currentLabel(_Target target) =>
      _isCurrent(target) ? _labelOf(_session.element(target.id)! as ShapeElementData) : null;

  /// Keeps the label editor open, so choosing the current value again must not split its typing into two undo steps.
  void _editLabel(_Target target, {double? fontSize, String? fontFamily, Color? color, bool clearColor = false}) {
    final label = _currentLabel(target);
    if (label == null) return;
    final sameColor = clearColor ? !label.ownColor : color == null || label.ownColor && color == label.color;
    if ((fontSize ?? label.fontSize) == label.fontSize &&
        (fontFamily ?? label.fontFamily) == label.fontFamily &&
        sameColor) {
      return;
    }
    _edit(
      target,
      (session) => session.setShapeLabelStyle(
        target.id,
        fontSize: fontSize,
        fontFamily: fontFamily,
        color: color,
        clearColor: clearColor,
      ),
      closeEditor: false,
    );
  }

  // ---------- Panels ----------

  Widget? _buildPanel(_Panel? panel) => switch (panel) {
    _FramePanel(:final target, :final options) => FrameToolSettings(
      key: ValueKey(target.id),
      inOutline: options.inOutline,
      onOutline: (included) => _setInOutline(target, included: included),
      onFit: options.canFit
          ? () {
              if (_isCurrent(target)) context.read<CanvasActions>().fitFrame(target.id);
            }
          : null,
    ),
    _TextPanel(:final target, :final options) => _cancelDoubleClickOnPress(
      key: ValueKey('text-settings-${target.id}'),
      child: TextToolSettings(
        style: options.style,
        inOutline: options.inOutline,
        fontSelect: CanvasFontSelect(
          selectKey: const ValueKey('text-font-select'),
          family: options.style.fontFamily,
          readFamily: () => _isCurrent(target) ? _textStyle(target).fontFamily : null,
          loadFont: widget.loadFont,
          onChosen: () => _closeEditor(target),
          // The editor may have been reopened while the font loaded.
          onLoaded: (family) => _editText(target, (style) => style.copyWith(fontFamily: family), closeEditor: false),
        ),
        colorPickerExpanded: _textColorPickerExpanded,
        onPointerDown: () => _closeEditor(target),
        onFontSizeChanged: (size) => _editText(
          target,
          (style) => (style.fontSize ?? defaultTextFontSize) == size ? style : style.copyWith(fontSize: size),
        ),
        onColorChanged: (color) => _editText(target, (style) => style.copyWith(color: color)),
        onBackgroundChanged: (background) => _editText(target, (style) => style.copyWith(background: background)),
        onOutline: (included) => _setInOutline(target, included: included),
        onColorPickerExpandedChanged: (expanded) {
          _closeEditor(target);
          setState(() => _textColorPickerExpanded = expanded);
        },
      ),
    ),
    _CodePanel(:final target, :final options) => _cancelDoubleClickOnPress(
      key: ValueKey('code-settings-${target.id}'),
      child: CodeToolSettings(
        lineNumbers: options.lineNumbers,
        background: options.background,
        onLineNumbersChanged: (value) =>
            _edit(target, (session) => session.setLineNumbers(target.id, value: value), closeEditor: false),
        onBackgroundChanged: (background) =>
            _edit(target, (session) => session.setCodeBackground(target.id, background), closeEditor: false),
      ),
    ),
    _ShapePanel(:final target, :final options) => _shapeSettings(target, options),
    _ArrowPanel(:final target, :final options) => _arrowSettings(target, options),
    _PenPanel(:final options) => PenToolSettings(
      key: const ValueKey('draw-settings-panel'),
      color: options.color,
      width: options.width,
      streamline: options.streamline,
      colorPickerExpanded: _penColorPickerExpanded,
      onColorChanged: (color) => _setDefaults((defaults) => defaults.copyWith(color: color)),
      onColorPickerExpandedChanged: (expanded) => setState(() => _penColorPickerExpanded = expanded),
      onWidthChanged: (width) => _setDefaults((defaults) => defaults.copyWith(width: width)),
      onStreamlineChanged: (streamline) => _setDefaults((defaults) => defaults.copyWith(streamline: streamline)),
    ),
    null => null,
  };

  Widget _cancelDoubleClickOnPress({required Key key, required Widget child}) => Listener(
    key: key,
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _input.cancelDoubleClick(),
    child: child,
  );

  Widget _labelSettings(_Target target, _LabelOptions label) {
    void resumeEditing() =>
        context.read<CanvasActions>().resumeEditorFocus((id: target.id, field: EditorField.shapeText));
    return ShapeLabelSettings(
      lifetime: target.lifetime,
      fontSize: label.fontSize,
      color: label.color,
      fontSelect: CanvasFontSelect(
        selectKey: const ValueKey('shape-label-font-select'),
        family: label.fontFamily,
        readFamily: () => _currentLabel(target)?.fontFamily,
        loadFont: widget.loadFont,
        onChosen: resumeEditing,
        onLoaded: (family) => _editLabel(target, fontFamily: family),
      ),
      colorPickerExpanded: _shapeLabelColorPickerExpanded,
      onFontSizeChanged: (size) {
        _editLabel(target, fontSize: size);
        resumeEditing();
      },
      onColorChanged: (color) => _editLabel(target, color: color),
      onUseOutlineColor: label.ownColor ? () => _editLabel(target, clearColor: true) : null,
      onColorPickerExpandedChanged: (expanded) => setState(() => _shapeLabelColorPickerExpanded = expanded),
    );
  }

  Widget _shapeSettings(_Target? target, _ShapeOptions options) {
    final settings = ShapeToolSettings(
      key: const ValueKey('shape-settings-panel'),
      kind: options.kind,
      strokeColor: options.strokeColor,
      fillColor: options.fillColor,
      strokeWidth: options.strokeWidth,
      outlineColorPickerExpanded: _shapeOutlineColorPickerExpanded,
      fillColorPickerExpanded: _shapeFillColorPickerExpanded,
      onDrawingPointerDown: target == null ? null : () => _closeEditor(target),
      labelOptions: switch ((target, options.label)) {
        (final target?, final label?) => _labelSettings(target, label),
        _ => null,
      },
      onKindChanged: (kind) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeKind: kind))
          : _edit(target, (session) => session.setShapeOptions(target.id, kind: kind)),
      onStrokeColorChanged: (color) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeColor: color))
          : _edit(target, (session) => session.setShapeOptions(target.id, strokeColor: color)),
      onFillColorChanged: (color) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeFill: color, clearShapeFill: color == null))
          : _edit(
              target,
              (session) => session.setShapeOptions(target.id, fillColor: color, clearFillColor: color == null),
            ),
      onStrokeWidthChanged: (width) => target == null
          ? _setDefaults((defaults) => defaults.copyWith(shapeWidth: width))
          : _edit(target, (session) => session.setShapeOptions(target.id, strokeWidth: width)),
      onOutlineColorPickerExpandedChanged: (expanded) => setState(() => _shapeOutlineColorPickerExpanded = expanded),
      onFillColorPickerExpandedChanged: (expanded) => setState(() => _shapeFillColorPickerExpanded = expanded),
    );
    return target == null ? settings : _cancelDoubleClickOnPress(key: ObjectKey(target.lifetime), child: settings);
  }

  // One key for new and active arrows keeps the panel in place when a drawn arrow becomes active.
  Widget _arrowSettings(_Target? target, _ArrowOptions options) => ArrowToolSettings(
    key: const ValueKey('arrow-settings-panel'),
    color: options.color,
    strokeStyle: options.strokeStyle,
    strokeWidth: options.strokeWidth,
    colorPickerExpanded: _arrowColorPickerExpanded,
    onColorChanged: (color) => target == null
        ? _setDefaults((defaults) => defaults.copyWith(arrowColor: color))
        : _edit(target, (session) => session.setArrowOptions(target.id, color: color)),
    onStrokeStyleChanged: (style) => target == null
        ? _setDefaults((defaults) => defaults.copyWith(arrowStyle: style))
        : _edit(target, (session) => session.setArrowOptions(target.id, strokeStyle: style)),
    onStrokeWidthChanged: (width) => target == null
        ? _setDefaults((defaults) => defaults.copyWith(arrowWidth: width))
        : _edit(target, (session) => session.setArrowOptions(target.id, strokeWidth: width)),
    onColorPickerExpandedChanged: (expanded) => setState(() => _arrowColorPickerExpanded = expanded),
  );
}
