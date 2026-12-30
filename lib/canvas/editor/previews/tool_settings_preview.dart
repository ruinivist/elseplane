// Interactive previews of element options and shared canvas controls.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_stroke_style_icon.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/code/code_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/text/text_tool_settings.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_font_controls.dart';
import 'package:elseplane/canvas/editor/widgets/stroke_settings.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/previews/theme_preview.dart';
import 'package:flutter/widget_previews.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

@Preview(name: 'PenToolSettings', size: Size(320, 620), theme: previewTheme)
Widget penToolSettingsPreview() => const _SettingsPreview(_SettingsKind.pen);

@Preview(name: 'ArrowToolSettings', size: Size(320, 620), theme: previewTheme)
Widget arrowToolSettingsPreview() => const _SettingsPreview(_SettingsKind.arrow);

@Preview(name: 'ShapeToolSettings', size: Size(320, 740), theme: previewTheme)
Widget shapeToolSettingsPreview() => const _SettingsPreview(_SettingsKind.shape);

@Preview(name: 'CodeToolSettings', size: Size(320, 400), theme: previewTheme)
Widget codeToolSettingsPreview() => const _SettingsPreview(_SettingsKind.code);

@Preview(name: 'TextToolSettings', size: Size(320, 620), theme: previewTheme)
Widget textToolSettingsPreview() => const _SettingsPreview(_SettingsKind.text);

@Preview(name: 'FrameToolSettings', size: Size(320, 520), theme: previewTheme)
Widget frameToolSettingsPreview() => const _SettingsPreview(_SettingsKind.frame);

@Preview(name: 'StrokeSettings', size: Size(320, 520), theme: previewTheme)
@Preview(name: 'ToolOptions', size: Size(320, 300), theme: previewTheme)
Widget strokeSettingsPreview() => const _SettingsPreview(_SettingsKind.stroke);

@Preview(name: 'ToolbarButton', size: Size(320, 160), theme: previewTheme)
Widget toolbarButtonPreview() {
  var selected = false;
  return StatefulBuilder(
    builder: (context, setState) => Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ToolbarButton(
            selected: selected,
            onPressed: () => setState(() => selected = !selected),
            child: const Icon(Icons.edit, semanticLabel: 'Draw'),
          ),
          const ToolbarButton(selected: false, onPressed: null, child: Icon(Icons.edit_off)),
        ],
      ),
    ),
  );
}

@Preview(name: 'ArrowStrokeStyleIcon', size: Size(200, 120), theme: previewTheme)
Widget arrowStrokeStyleIconPreview() => const Center(
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ArrowStrokeStyleIcon(style: ArrowStrokeStyle.solid),
      SizedBox(width: 20),
      ArrowStrokeStyleIcon(style: ArrowStrokeStyle.dashed),
    ],
  ),
);

enum _SettingsKind { pen, arrow, shape, code, text, frame, stroke }

class _SettingsPreview extends StatefulWidget {
  const _SettingsPreview(this.kind);
  final _SettingsKind kind;

  @override
  State<_SettingsPreview> createState() => _SettingsPreviewState();
}

class _SettingsPreviewState extends State<_SettingsPreview> {
  late final _session = EditorSession(
    CanvasDocument(
      background: CanvasBackgroundKind.dotGrid,
      elements: [
        TextElementData(
          id: 'text',
          position: Offset.zero,
          size: const Size(300, 120),
          markdown: 'Preview',
          style: const TextNodeStyle(fontFamily: defaultFontFamily),
        ),
        ShapeElementData(
          id: 'shape',
          kind: ShapeKind.roundedRectangle,
          position: Offset.zero,
          size: const Size(220, 120),
          strokeColor: defaultCanvasColor,
          fillColor: null,
          strokeWidth: 2,
          text: 'Example label',
          labelFontSize: 18,
        ),
        CodeElementData(
          id: 'code',
          position: Offset.zero,
          size: const Size(300, 240),
          language: CodeLanguage.dart,
          source: 'print("Hello");',
          title: 'Example',
          showLineNumbers: true,
        ),
        const FrameElementData(
          id: 'frame',
          position: Offset.zero,
          size: Size(300, 240),
          color: defaultCanvasColor,
        ),
      ],
    ),
  );
  bool _colorExpanded = false;
  bool _fillExpanded = false;
  bool _labelColorExpanded = false;

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  void _expandColor(bool expanded) => setState(() => _colorExpanded = expanded);

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => NotificationController()),
      ChangeNotifierProvider<EditorSession?>.value(value: _session),
    ],
    child: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Align(
          alignment: Alignment.topRight,
          child: ListenableBuilder(
            listenable: _session,
            builder: (context, _) => ToolOptions(child: _settings()),
          ),
        ),
      ),
    ),
  );

  void _editText(TextNodeStyle Function(TextNodeStyle) change) =>
      _session.editOption<TextElementData>('text', (text) => text.copyWith(style: change(text.style)));

  T _element<T extends CanvasElementData>() => _session.document.elements.whereType<T>().single;

  Widget _settings() {
    final defaults = _session.defaults;
    final shape = _element<ShapeElementData>();
    final code = _element<CodeElementData>();
    final style = _element<TextElementData>().style;
    final frame = _element<FrameElementData>();
    return switch (widget.kind) {
      _SettingsKind.pen => PenToolSettings(
        color: defaults.color,
        width: defaults.width,
        streamline: defaults.streamline,
        colorPickerExpanded: _colorExpanded,
        onColorChanged: (color) => _session.setDrawingDefaults(defaults.copyWith(color: color)),
        onWidthChanged: (width) => _session.setDrawingDefaults(defaults.copyWith(width: width)),
        onStreamlineChanged: (value) => _session.setDrawingDefaults(defaults.copyWith(streamline: value)),
        onColorPickerExpandedChanged: _expandColor,
      ),
      _SettingsKind.arrow => ArrowToolSettings(
        color: defaults.arrowColor,
        strokeStyle: defaults.arrowStyle,
        strokeWidth: defaults.arrowWidth,
        colorPickerExpanded: _colorExpanded,
        onColorChanged: (color) => _session.setDrawingDefaults(defaults.copyWith(arrowColor: color)),
        onStrokeStyleChanged: (style) => _session.setDrawingDefaults(defaults.copyWith(arrowStyle: style)),
        onStrokeWidthChanged: (width) => _session.setDrawingDefaults(defaults.copyWith(arrowWidth: width)),
        onColorPickerExpandedChanged: _expandColor,
      ),
      _SettingsKind.shape => ShapeToolSettings(
        kind: defaults.shapeKind,
        strokeColor: defaults.shapeColor,
        fillColor: defaults.shapeFill,
        strokeWidth: defaults.shapeWidth,
        outlineColorPickerExpanded: _colorExpanded,
        fillColorPickerExpanded: _fillExpanded,
        onKindChanged: (kind) => _session.setDrawingDefaults(defaults.copyWith(shapeKind: kind)),
        onStrokeColorChanged: (color) => _session.setDrawingDefaults(defaults.copyWith(shapeColor: color)),
        onFillColorChanged: (color) =>
            _session.setDrawingDefaults(defaults.copyWith(shapeFill: color, clearShapeFill: color == null)),
        onStrokeWidthChanged: (width) => _session.setDrawingDefaults(defaults.copyWith(shapeWidth: width)),
        onOutlineColorPickerExpandedChanged: _expandColor,
        onFillColorPickerExpandedChanged: (expanded) => setState(() => _fillExpanded = expanded),
        labelOptions: ShapeLabelSettings(
          fontSize: shape.labelFontSize ?? defaultShapeLabelFontSize,
          color: shapeLabelColor(
            BTheme.of(context).colors,
            label: shape.labelColor,
            outline: shape.strokeColor,
            fill: shape.fillColor,
          ),
          fontSelect: CanvasFontSelect(
            family: shape.labelFontFamily ?? defaultFontFamily,
            readFamily: () => _element<ShapeElementData>().labelFontFamily ?? defaultFontFamily,
            onLoaded: (family) =>
                _session.editOption<ShapeElementData>('shape', (shape) => shape.copyWith(labelFontFamily: family)),
          ),
          colorPickerExpanded: _labelColorExpanded,
          onFontSizeChanged: (size) =>
              _session.editOption<ShapeElementData>('shape', (shape) => shape.copyWith(labelFontSize: size)),
          onColorChanged: (color) =>
              _session.editOption<ShapeElementData>('shape', (shape) => shape.copyWith(labelColor: color)),
          onUseOutlineColor: shape.labelColor == null
              ? null
              : () => _session.editOption<ShapeElementData>('shape', (shape) => shape.copyWith(clearLabelColor: true)),
          onColorPickerExpandedChanged: (expanded) => setState(() => _labelColorExpanded = expanded),
        ),
      ),
      _SettingsKind.code => CodeToolSettings(
        lineNumbers: code.showLineNumbers,
        background: code.background,
        onLineNumbersChanged: (value) =>
            _session.editOption<CodeElementData>('code', (code) => code.copyWith(showLineNumbers: value)),
        onBackgroundChanged: (background) =>
            _session.editOption<CodeElementData>('code', (code) => code.copyWith(background: background)),
      ),
      _SettingsKind.text => TextToolSettings(
        style: style,
        inOutline: _session.isElementInOutline('text'),
        fontSelect: CanvasFontSelect(
          family: style.fontFamily,
          readFamily: () => _element<TextElementData>().style.fontFamily,
          onLoaded: (family) => _editText((style) => style.copyWith(fontFamily: family)),
        ),
        colorPickerExpanded: _colorExpanded,
        onFontSizeChanged: (size) => _editText((style) => style.copyWith(fontSize: size)),
        onColorChanged: (color) => _editText((style) => style.copyWith(color: color)),
        onBackgroundChanged: (background) => _editText((style) => style.copyWith(background: background)),
        onOutline: (included) => _session.setElementInOutline('text', included: included),
        onColorPickerExpandedChanged: _expandColor,
      ),
      _SettingsKind.frame => FrameToolSettings(
        color: frame.color,
        inOutline: _session.isElementInOutline('frame'),
        colorPickerExpanded: _colorExpanded,
        onColorChanged: (color) =>
            _session.editOption<FrameElementData>('frame', (frame) => frame.copyWith(color: color)),
        onColorPickerExpandedChanged: _expandColor,
        onOutline: (included) => _session.setElementInOutline('frame', included: included),
        onFit: () {},
      ),
      _SettingsKind.stroke => StrokeSettings(
        color: defaults.color,
        width: defaults.width,
        normalWidth: normalPenWidth,
        colorPickerExpanded: _colorExpanded,
        onColorChanged: (color) => _session.setDrawingDefaults(defaults.copyWith(color: color)),
        onWidthChanged: (width) => _session.setDrawingDefaults(defaults.copyWith(width: width)),
        onColorPickerExpandedChanged: _expandColor,
      ),
    };
  }
}
