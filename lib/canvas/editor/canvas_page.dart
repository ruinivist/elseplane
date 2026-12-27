// Composes the canvas with page chrome and application dialogs.
// Used by Workspace to present the open editor session.

import 'dart:async';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/canvas_search_client.dart';
import 'package:elseplane/canvas/editor/canvas_shortcuts.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/code/code_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/text/text_tool_settings.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_chrome.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_find_dialog.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_toolbar.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:elseplane/ui/common/surface_icon_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Canvas workspace ----------

/// Projects the editor session into the canvas, tools, and workspace controls.
/// Used as the application's primary interactive workspace.
class CanvasPage extends StatefulWidget {
  // ---------- Construction ----------

  const CanvasPage({
    required this.session,
    required this.attachmentStore,
    required this.libraryPath,
    required this.onOpenLibrary,
    required this.onExportCanvas,
    this.onViewportChanged,
    this.onImport,
    this.onExportLibrary,
    this.onError,
    this.canvasDirectory = '',
    this.onAttachmentInvalidatorChanged,
    this.blocked = false,
    this.readClipboard,
    this.writeClipboardText,
    this.themeMode = ThemeMode.light,
    this.onSurfaceStyleChanged,
    this.onThemeModeChanged,
    this.syncSettings,
    this.openSyncOnLaunch = false,
    this.titleIndicator,
    this.titleIndicatorLabel,
    this.titleActionLabel,
    this.onTitleAction,
    this.showTitleActionWithoutHover = false,
    this.notification,
    super.key,
  });

  final EditorSession? session;
  final ValueChanged<CanvasViewport>? onViewportChanged;
  final AttachmentStore attachmentStore;
  final List<String> libraryPath;
  final Future<void> Function() onOpenLibrary;
  final Future<bool> Function()? onImport;
  final Future<bool> Function() onExportCanvas;
  final Future<bool> Function()? onExportLibrary;
  final ValueChanged<String>? onError;
  final String canvasDirectory;
  final void Function(void Function(Set<String>)?)? onAttachmentInvalidatorChanged;
  final bool blocked;
  final Future<CanvasClipboardSnapshot> Function()? readClipboard;
  final Future<void> Function(String text)? writeClipboardText;
  final ThemeMode themeMode;
  final Future<void> Function(SurfaceStyle)? onSurfaceStyleChanged;
  final Future<void> Function(ThemeMode)? onThemeModeChanged;
  final Widget? syncSettings;
  final bool openSyncOnLaunch;
  final String? titleIndicator;
  final String? titleIndicatorLabel;
  final String? titleActionLabel;
  final void Function(BuildContext)? onTitleAction;
  final bool showTitleActionWithoutHover;
  final Widget? notification;

  @override
  State<CanvasPage> createState() => _CanvasPageState();
}

class _CanvasPageState extends State<CanvasPage> {
  EditorSession get _session => widget.session!;
  CanvasTool get _activeTool => widget.session?.tool ?? CanvasTool.select;
  CanvasBackgroundKind get _canvasBackgroundKind => _session.document.background;
  bool get _documentLoaded => widget.session?.isLive == true && !widget.blocked;
  bool _filePickerOpen = false;
  bool _settingsOpen = false;
  bool _findOpen = false;
  bool _penColorPickerExpanded = false;
  bool _shapeOutlineColorPickerExpanded = false;
  bool _shapeFillColorPickerExpanded = false;
  bool _shapeLabelColorPickerExpanded = false;
  bool _arrowColorPickerExpanded = false;
  bool _textColorPickerExpanded = false;

  @override
  void initState() {
    super.initState();
    if (widget.openSyncOnLaunch) _openSyncAfterFrame();
  }

  @override
  void didUpdateWidget(covariant CanvasPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openSyncOnLaunch && !oldWidget.openSyncOnLaunch) _openSyncAfterFrame();
  }

  void _openSyncAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) unawaited(_showSettingsDialog(openSync: true));
  });

  CanvasElementData? get _activeElement => _session.activeId == null ? null : _session.element(_session.activeId!);
  TextElementData? get _activeTextBlock => switch (_activeElement) {
    final TextElementData data => data,
    _ => null,
  };
  CodeElementData? get _activeCodeBlock => switch (_activeElement) {
    final CodeElementData data => data,
    _ => null,
  };
  ShapeElementData? get _activeShape => switch (_activeElement) {
    final ShapeElementData data => data,
    _ => null,
  };
  ArrowElementData? get _activeArrow => switch (_activeElement) {
    final ArrowElementData data => data,
    _ => null,
  };
  bool get _penEnabled => _activeTool == CanvasTool.pen;
  bool get _shapeEnabled => _activeTool == CanvasTool.shape;
  bool get _arrowEnabled => _activeTool == CanvasTool.arrow;
  Color get _penColor => _session.defaults.color;
  double get _penWidth => _session.defaults.width;
  double get _penStreamline => _session.defaults.streamline;

  void _finishHistoryOperation() => _session.finishOperation();

  void _editElement(CanvasElementData value, VoidCallback edit) {
    if (_session.element(value.id) == null) return;
    if (value is ShapeElementData) _endShapeTextEditing(value);
    _session.finishOperation();
    edit();
    _session.finishOperation();
  }

  void _endShapeTextEditing(ShapeElementData value) {
    if (_session.editing != (id: value.id, field: EditorField.shapeText)) return;
    _session.editField(null);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _setCanvasBackground(CanvasBackgroundKind kind) {
    if (!_documentLoaded) return;
    _session
      ..finishOperation()
      ..setBackground(kind)
      ..finishOperation();
  }

  Future<void> _showFilePicker(CanvasInput input) async {
    if (!_documentLoaded || _filePickerOpen) return;
    input.endInteraction();
    setState(() => _filePickerOpen = true);
    try {
      await widget.onOpenLibrary();
    } finally {
      if (mounted) setState(() => _filePickerOpen = false);
    }
  }

  Future<void> _showSettingsDialog({CanvasInput? input, bool openSync = false}) async {
    if (!_documentLoaded || _filePickerOpen || _settingsOpen) return;
    input?.endInteraction();
    setState(() => _settingsOpen = true);
    try {
      await showScaleDialog<void>(
        context: context,
        barrierColor: BTheme.of(context).colors.scrim,
        builder: (_) => SettingsDialog(
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          onSurfaceStyleChanged: widget.onSurfaceStyleChanged,
          canvasBackgroundKind: _canvasBackgroundKind,
          onCanvasBackgroundChanged: _setCanvasBackground,
          onImport: widget.onImport,
          onExportCanvas: widget.onExportCanvas,
          onExportLibrary: widget.onExportLibrary,
          syncContent: widget.syncSettings,
          openSync: openSync,
        ),
      );
    } finally {
      if (mounted) setState(() => _settingsOpen = false);
    }
  }

  Future<CanvasFindChoice?> _showFind(
    CanvasSearchClient search,
    List<CanvasFindRow> Function(CanvasSearchResults) rank,
  ) async {
    if (!_documentLoaded || _findOpen || _filePickerOpen || _settingsOpen) return null;
    setState(() => _findOpen = true);
    try {
      return await showScaleDialog<CanvasFindChoice>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (_) => CanvasFindDialog(search: search, rank: rank),
      );
    } finally {
      if (mounted) setState(() => _findOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    if (session == null) return Scaffold(body: _buildChrome(context, null, null, null));
    return Scaffold(
      body: CanvasView(
        session: session,
        onViewportChanged: widget.onViewportChanged,
        onError: widget.onError,
        attachmentStore: widget.attachmentStore,
        canvasDirectory: widget.canvasDirectory,
        onAttachmentInvalidatorChanged: widget.onAttachmentInvalidatorChanged,
        blocked: widget.blocked || _filePickerOpen || _settingsOpen || _findOpen,
        libraryOpen: _filePickerOpen,
        readClipboard: widget.readClipboard,
        writeClipboardText: widget.writeClipboardText,
        onOpenLibrary: _showFilePicker,
        onOpenFind: _showFind,
        chromeBuilder: _buildChrome,
      ),
    );
  }

  Widget _buildChrome(
    BuildContext context,
    CanvasInput? input,
    CanvasChromeActions? actions,
    Widget? outline,
  ) {
    final action = widget.onTitleAction;
    return CanvasChrome(
      title: CanvasTitle(
        path: widget.libraryPath,
        onPressed: _documentLoaded && input != null ? () => _showFilePicker(input) : null,
        indicator: widget.titleIndicator,
        indicatorLabel: widget.titleIndicatorLabel,
        actionLabel: widget.titleActionLabel,
        showActionWithoutHover: widget.showTitleActionWithoutHover,
        onAction: action == null || !_documentLoaded || input == null
            ? null
            : () {
                input.endInteraction();
                action(this.context);
              },
      ),
      toolbar: CanvasToolbar(
        buttonsBuilder: ({required compact}) => _buildToolbarButtons(input, compact: compact),
      ),
      settingsButton: SurfaceIconButton(
        key: const ValueKey('settings-button'),
        tooltip: 'Settings',
        onPressed: !_documentLoaded || input == null ? null : () => _showSettingsDialog(input: input),
        icon: const Icon(LucideIcons.settings),
      ),
      toolOptions: !_documentLoaded || input == null || actions == null ? null : _buildToolOptions(input, actions),
      notification: widget.notification,
      outline: outline,
    );
  }

  // ---------- Canvas chrome content ----------

  List<Widget> _buildToolbarButtons(CanvasInput? input, {required bool compact}) => [
    for (final (tool, key, message, icon, label) in const [
      (CanvasTool.text, 'text', 'Place text', LucideIcons.type, 'Text'),
      (CanvasTool.code, 'code', 'Place code block', LucideIcons.codeXml, 'Code'),
      (CanvasTool.media, 'media', 'Place media', LucideIcons.image, 'Media'),
      (CanvasTool.frame, 'frame', 'Draw frame', LucideIcons.frame, 'Frame'),
      (CanvasTool.shape, 'shape', 'Draw rounded rectangle', LucideIcons.squareRoundCorner, 'Rect'),
      (CanvasTool.pen, 'draw', 'Draw with pen', LucideIcons.pencil, 'Draw'),
      (CanvasTool.eraser, 'erase', 'Erase elements', LucideIcons.eraser, 'Erase'),
      (CanvasTool.arrow, 'arrow', 'Draw an arrow', LucideIcons.arrowUpRight, 'Arrow'),
    ])
      Tooltip(
        message: '$message (${CanvasShortcuts.toolKeys[tool]!.keyLabel})',
        child: ToolbarButton(
          compact: compact,
          key: ValueKey('toolbar-$key'),
          selected: _activeTool == tool,
          onPressed: !_documentLoaded || input == null ? null : () => input.toggleTool(tool),
          child: Icon(icon, semanticLabel: label),
        ),
      ),
  ];

  Widget? _buildToolOptions(CanvasInput input, CanvasChromeActions actions) {
    final resumeEditorFocus = actions.resumeEditorFocus;
    final activeTextBlock = _activeTextBlock;
    final activeCodeBlock = _activeCodeBlock;
    final activeShape = _activeShape;
    final activeArrow = _activeArrow;
    if (_activeElement case final FrameElementData frame) {
      final id = frame.id;
      return FrameToolSettings(
        key: ValueKey(id),
        onRename: () => input.target(id).activate(edit: true),
        inOutline: _session.isElementInOutline(id),
        onOutline: (included) {
          _session
            ..editField(null)
            ..setElementInOutline(id, included: included);
        },
        onFit: frame.locked || _session.members(id).isEmpty ? null : () => actions.fitFrame(id),
        onUngroup: () => _session.ungroup({id}),
      );
    }
    return activeTextBlock != null
        ? TextToolSettings(
            key: ValueKey('text-settings-${activeTextBlock.id}'),
            session: _session,
            id: activeTextBlock.id,
            onError: widget.onError,
            onChangeBoundary: _finishHistoryOperation,
            onPointerDown: input.cancelQuickText,
            colorPickerExpanded: _textColorPickerExpanded,
            onColorPickerExpandedChanged: (expanded) => setState(
              () => _textColorPickerExpanded = expanded,
            ),
          )
        : activeCodeBlock != null
        ? Listener(
            key: ValueKey('code-settings-${activeCodeBlock.id}'),
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => input.cancelQuickText(),
            child: CodeToolSettings(
              session: _session,
              id: activeCodeBlock.id,
              onChangeBoundary: _finishHistoryOperation,
            ),
          )
        : activeShape != null
        ? Listener(
            key: ObjectKey(_session.elementLifetime(activeShape.id)),
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => input.cancelQuickText(),
            child: ShapeToolSettings(
              key: const ValueKey('shape-settings-panel'),
              kind: activeShape.kind,
              strokeColor: activeShape.strokeColor,
              fillColor: activeShape.fillColor,
              strokeWidth: activeShape.strokeWidth,
              outlineColorPickerExpanded: _shapeOutlineColorPickerExpanded,
              fillColorPickerExpanded: _shapeFillColorPickerExpanded,
              onDrawingPointerDown: () => _endShapeTextEditing(activeShape),
              labelOptions: ShapeLabelSettings(
                key: ValueKey(activeShape.id),
                session: _session,
                id: activeShape.id,
                onError: widget.onError,
                colorPickerExpanded: _shapeLabelColorPickerExpanded,
                onColorPickerExpandedChanged: (expanded) => setState(() => _shapeLabelColorPickerExpanded = expanded),
                onDropdownChosen: () => resumeEditorFocus((id: activeShape.id, field: EditorField.shapeText)),
              ),
              onKindChanged: (kind) =>
                  _editElement(activeShape, () => _session.setShapeOptions(activeShape.id, kind: kind)),
              onStrokeColorChanged: (color) =>
                  _editElement(activeShape, () => _session.setShapeOptions(activeShape.id, strokeColor: color)),
              onFillColorChanged: (color) => _editElement(
                activeShape,
                () => _session.setShapeOptions(activeShape.id, fillColor: color, clearFillColor: color == null),
              ),
              onStrokeWidthChanged: (width) =>
                  _editElement(activeShape, () => _session.setShapeOptions(activeShape.id, strokeWidth: width)),
              onFillColorPickerExpandedChanged: (expanded) => setState(
                () => _shapeFillColorPickerExpanded = expanded,
              ),
              onOutlineColorPickerExpandedChanged: (expanded) => setState(
                () => _shapeOutlineColorPickerExpanded = expanded,
              ),
            ),
          )
        : activeArrow != null
        ? ListenableBuilder(
            key: const ValueKey('arrow-settings-panel'),
            listenable: _session,
            builder: (context, _) => ArrowToolSettings(
              color: activeArrow.color,
              strokeStyle: activeArrow.strokeStyle,
              strokeWidth: activeArrow.strokeWidth,
              colorPickerExpanded: _arrowColorPickerExpanded,
              onColorChanged: (color) =>
                  _editElement(activeArrow, () => _session.setArrowOptions(activeArrow.id, color: color)),
              onStrokeStyleChanged: (style) =>
                  _editElement(activeArrow, () => _session.setArrowOptions(activeArrow.id, strokeStyle: style)),
              onStrokeWidthChanged: (width) =>
                  _editElement(activeArrow, () => _session.setArrowOptions(activeArrow.id, strokeWidth: width)),
              onColorPickerExpandedChanged: (expanded) => setState(() => _arrowColorPickerExpanded = expanded),
            ),
          )
        : _penEnabled
        ? PenToolSettings(
            key: const ValueKey('draw-settings-panel'),
            color: _penColor,
            width: _penWidth,
            streamline: _penStreamline,
            colorPickerExpanded: _penColorPickerExpanded,
            onColorChanged: input.pen.setColor,
            onColorPickerExpandedChanged: (expanded) => setState(
              () => _penColorPickerExpanded = expanded,
            ),
            onWidthChanged: input.pen.setStrokeWidth,
            onStreamlineChanged: input.pen.setStreamline,
          )
        : _shapeEnabled
        ? ListenableBuilder(
            key: const ValueKey('shape-settings-panel'),
            listenable: input.shape,
            builder: (context, _) => ShapeToolSettings(
              kind: input.shape.kind,
              strokeColor: input.shape.strokeColor,
              fillColor: input.shape.fillColor,
              strokeWidth: input.shape.strokeWidth,
              outlineColorPickerExpanded: _shapeOutlineColorPickerExpanded,
              fillColorPickerExpanded: _shapeFillColorPickerExpanded,
              onKindChanged: input.shape.setKind,
              onStrokeColorChanged: input.shape.setStrokeColor,
              onFillColorChanged: input.shape.setFillColor,
              onStrokeWidthChanged: input.shape.setStrokeWidth,
              onFillColorPickerExpandedChanged: (expanded) => setState(
                () => _shapeFillColorPickerExpanded = expanded,
              ),
              onOutlineColorPickerExpandedChanged: (expanded) => setState(
                () => _shapeOutlineColorPickerExpanded = expanded,
              ),
            ),
          )
        : _arrowEnabled
        ? ListenableBuilder(
            key: const ValueKey('arrow-settings-panel'),
            listenable: input.arrow,
            builder: (context, _) => ArrowToolSettings(
              color: input.arrow.color,
              strokeStyle: input.arrow.strokeStyle,
              strokeWidth: input.arrow.strokeWidth,
              colorPickerExpanded: _arrowColorPickerExpanded,
              onColorChanged: input.arrow.setColor,
              onStrokeStyleChanged: input.arrow.setStrokeStyle,
              onStrokeWidthChanged: input.arrow.setStrokeWidth,
              onColorPickerExpandedChanged: (expanded) => setState(() => _arrowColorPickerExpanded = expanded),
            ),
          )
        : null;
  }
}
