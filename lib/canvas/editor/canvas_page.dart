// Composes the canvas with page chrome and application dialogs.
// Used by Workspace to present the open editor session.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/canvas_search_client.dart';
import 'package:elseplane/canvas/editor/canvas_tool_options.dart';
import 'package:elseplane/canvas/editor/canvas_view.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_chrome.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_find_dialog.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_outline_panel.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_tool_button.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_toolbar.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:elseplane/settings/settings_dialog.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:elseplane/ui/common/surface_icon_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// ---------- Canvas workspace ----------

/// Projects the editor session into the canvas, tools, and workspace controls.
/// Used as the application's primary interactive workspace.
class CanvasPage extends StatefulWidget {
  // ---------- Construction ----------

  const CanvasPage({
    required this.libraryPath,
    required this.onOpenLibrary,
    required this.onExportCanvas,
    this.onViewportChanged,
    this.onImport,
    this.onExportLibrary,
    this.canvasDirectory = '',
    this.onAttachmentInvalidatorChanged,
    this.blocked = false,
    this.readClipboard,
    this.writeClipboardText,
    this.syncSettings,
    this.openSyncOnLaunch = false,
    this.titleIndicator,
    this.titleIndicatorLabel,
    this.titleActionLabel,
    this.onTitleAction,
    this.showTitleActionWithoutHover = false,
    super.key,
  });

  final ValueChanged<CanvasViewport>? onViewportChanged;
  final List<String> libraryPath;
  final Future<void> Function() onOpenLibrary;
  final Future<bool> Function()? onImport;
  final Future<bool> Function() onExportCanvas;
  final Future<bool> Function()? onExportLibrary;
  final String canvasDirectory;
  final void Function(void Function(Set<String>)?)? onAttachmentInvalidatorChanged;
  final bool blocked;
  final Future<CanvasClipboardSnapshot> Function()? readClipboard;
  final Future<void> Function(String text)? writeClipboardText;
  final Widget? syncSettings;
  final bool openSyncOnLaunch;
  final String? titleIndicator;
  final String? titleIndicatorLabel;
  final String? titleActionLabel;
  final void Function(BuildContext)? onTitleAction;
  final bool showTitleActionWithoutHover;

  @override
  State<CanvasPage> createState() => _CanvasPageState();
}

class _CanvasPageState extends State<CanvasPage> {
  EditorSession get _session => context.read<EditorSession>();
  CanvasBackgroundKind get _canvasBackgroundKind => _session.document.background;
  bool get _documentLoaded => context.read<EditorSession?>()?.isLive == true && !widget.blocked;
  bool _filePickerOpen = false;
  bool _settingsOpen = false;
  bool _findOpen = false;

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
        barrierColor: BTheme.of(context).colors.backdrop,
        builder: (_) => SettingsDialog(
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
    // Only a replaced session rebuilds the page; its edits reach the widgets that show them.
    final session = context.select<EditorSession?, EditorSession?>((session) => session);
    final enabled = session?.isLive == true && !widget.blocked;
    final blocked = widget.blocked || _filePickerOpen || _settingsOpen || _findOpen;
    if (session == null) return Scaffold(body: _buildChrome(context, enabled: enabled));
    return Scaffold(
      body: CanvasView(
        session: session,
        onViewportChanged: widget.onViewportChanged,
        canvasDirectory: widget.canvasDirectory,
        onAttachmentInvalidatorChanged: widget.onAttachmentInvalidatorChanged,
        blocked: blocked,
        libraryOpen: _filePickerOpen,
        readClipboard: widget.readClipboard,
        writeClipboardText: widget.writeClipboardText,
        onOpenLibrary: _showFilePicker,
        onOpenFind: _showFind,
        // Its own context finds the input that CanvasView provides.
        chrome: Builder(
          builder: (context) => _buildChrome(
            context,
            enabled: enabled,
            outline: CanvasOutlinePanel(key: ObjectKey(session), blocked: blocked),
          ),
        ),
      ),
    );
  }

  Widget _buildChrome(BuildContext context, {required bool enabled, Widget? outline}) {
    final action = widget.onTitleAction;
    return CanvasChrome(
      title: CanvasTitle(
        path: widget.libraryPath,
        onPressed: enabled ? () => _showFilePicker(context.read<CanvasInput>()) : null,
        indicator: widget.titleIndicator,
        indicatorLabel: widget.titleIndicatorLabel,
        actionLabel: widget.titleActionLabel,
        showActionWithoutHover: widget.showTitleActionWithoutHover,
        onAction: action == null || !enabled
            ? null
            : () {
                context.read<CanvasInput>().endInteraction();
                action(this.context);
              },
      ),
      toolbar: CanvasToolbar(
        buttonsBuilder: ({required compact}) => canvasToolButtons(enabled: enabled, compact: compact),
      ),
      settingsButton: SurfaceIconButton(
        key: const ValueKey('settings-button'),
        tooltip: 'Settings',
        onPressed: enabled ? () => _showSettingsDialog(input: context.read<CanvasInput>()) : null,
        icon: const Icon(LucideIcons.settings),
      ),
      toolOptions: CanvasToolOptions(enabled: enabled),
      notification: const NotificationHost(),
      outline: outline,
    );
  }
}
