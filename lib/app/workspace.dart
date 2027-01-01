// Connects the canvas editor lifetime to library durability and file presentation.
// Used by the root app to compose injected storage, editor snapshots, and settings actions.

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:elseplane/app/app_platform.dart' as platform;
import 'package:elseplane/app/canvas_cover.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/app/platform_services.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/attachments/media_files.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/library/widgets/import_dialog.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/project/portable_paths.dart';
import 'package:elseplane/sync/sync.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// ---------- Workspace ----------

class Workspace extends StatefulWidget {
  const Workspace({
    required this.services,
    this.readClipboard,
    this.writeClipboardText,
    this.showTitleActionWithoutHover,
    super.key,
  });

  final PlatformServices services;
  final Future<CanvasClipboardSnapshot> Function()? readClipboard;
  final Future<void> Function(String text)? writeClipboardText;
  final bool? showTitleActionWithoutHover;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  static const _exporting = 'An export is still being saved.';

  // ---------- Lifetime ----------

  late final platform.WorkspaceEvents _events;
  late final _attachments = Attachments(widget.services.attachments);
  late final _library = LibraryController(
    store: widget.services.library,
    attachments: _attachments,
    files: widget.services.projectFiles,
    endField: _endField,
    // Stays until it is closed, because the person may be in the other window.
    report: (message) => _notifications.show(message, severity: NotificationSeverity.warning),
  );
  late final _notifications = NotificationController();
  Sync? _sync;
  SyncTitle? _syncTitle;
  EditorSession? _editor;
  VoidCallback? _documentListener;
  CanvasViewport? _pendingViewport;
  Timer? _viewportSaveTimer;

  /// Set while saves keep failing, even after the person closes the card.
  VoidCallback? _closeSaveError;

  /// How many actions block the canvas now.
  var _blockers = 0;

  /// Says for each action that leaving now would cut off that it still runs.
  final _unfinished = <String>[];
  Future<AppExitResponse>? _closing;
  var _returnToSync = false;
  Route<void>? _cover;
  var _pickerOpen = false;

  @override
  void initState() {
    super.initState();
    _events = platform.WorkspaceEvents(_autosave, _library.look, () => setState(() {}), _requestExit);
    _library.addListener(_libraryChanged);
    unawaited(_load());
  }

  /// Closing again while the canvas is still being saved waits for the same result.
  Future<AppExitResponse> _requestExit() => _closing ??= _close().whenComplete(() => _closing = null);

  Future<AppExitResponse> _close() async {
    if (_editor == null) return AppExitResponse.exit;
    if (!_mayLeave()) return AppExitResponse.cancel;
    return await _whileBlocked(() async {
      try {
        await _library.save();
      } on Object {
        _notifications.showError('Could not save canvas. Try closing again.');
        return AppExitResponse.cancel;
      }
      // Something else may have started during the save.
      if (!_mayLeave()) return AppExitResponse.cancel;
      _editor?.endLifetime();
      await platform.closeLibrary(widget.services.library);
      return AppExitResponse.exit;
    });
  }

  Future<void> _load() async {
    try {
      await _library.load();
    } on Object {
      unawaited(platform.closeLibrary(widget.services.library, startupFailed: true));
      if (mounted) _notifications.showError('Could not load saved canvas');
      return;
    }
    if (!mounted) return;
    _replaceEditor();
    try {
      _startSync();
    } on Object catch (error) {
      debugPrint('Could not start Sync: $error');
      _notifications.showError('Could not start Sync. Your canvases still open and save.');
    }
  }

  void _startSync() {
    final sync = widget.services.createSync?.call(
      SyncHost(
        library: _library,
        attachments: _attachments,
        notifications: _notifications,
        whileBlocked: _whileBlocked,
        mayLeave: _mayLeave,
        finishFirst: _finishFirst,
        showImport: _showImport,
      ),
    );
    if (sync == null) return;
    setState(() => _sync = sync);
    sync.changes.addListener(_syncChanged);
    _returnToSync = sync.start();
  }

  void _syncChanged() {
    final title = _sync?.title?.call();
    if (title != _syncTitle) setState(() => _syncTitle = title);
  }

  /// Otherwise says what has to finish first.
  bool _mayLeave() {
    if (_unfinished.isEmpty) return true;
    _notifications.show('${_unfinished.first} Try again when it is done.');
    return false;
  }

  Future<T> _finishFirst<T>(String message, Future<T> Function() action) async {
    _unfinished.add(message);
    try {
      return await action();
    } finally {
      _unfinished.remove(message);
    }
  }

  /// Blocks the canvas while [action] runs, because an edit made meanwhile would get lost.
  Future<T> _whileBlocked<T>(Future<T> Function() action) async {
    setState(() => _blockers++);
    try {
      return await action();
    } finally {
      if (mounted) setState(() => _blockers--);
    }
  }

  void _libraryChanged() {
    final editor = _editor;
    if (!mounted || editor == null) return;
    // The library opened another canvas, or an import replaced this one.
    if (!identical(editor.document, _library.document)) _replaceEditor();
    if (_library.saveError == null) {
      _closeSaveError?.call();
      _closeSaveError = null;
    } else {
      _closeSaveError ??= _notifications.showError('Could not save canvas');
    }
    _updateCover();
  }

  /// Covers the canvas while this window does not have it. An open file picker stays in front until it closes.
  void _updateCover() {
    final navigator = Navigator.of(context, rootNavigator: true);
    final cover = _cover;
    if (_library.state == OpenCanvasState.open) {
      if (cover != null) navigator.removeRoute(cover);
      _cover = null;
    } else if (cover == null && !_pickerOpen) {
      final route = _cover = scaleDialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CanvasCover(library: _library, onChooseCanvas: _showPicker),
      );
      navigator.push(route);
    }
  }

  void _viewportChanged(CanvasViewport view) {
    _pendingViewport = view;
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = Timer(const Duration(milliseconds: 300), _autosave);
  }

  /// Saves the pending view and edits without waiting for the autosave delay.
  void _autosave() {
    _flushViewport();
    unawaited(_library.autosave());
  }

  void _flushViewport() {
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = null;
    final view = _pendingViewport;
    _pendingViewport = null;
    if (view != null && _library.state == OpenCanvasState.open) _editor?.setViewport(view);
  }

  void _endField() {
    _flushViewport();
    _editor
      ?..finishOperation()
      ..endTyping();
  }

  void _replaceEditor() => setState(() {
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = null;
    _pendingViewport = null;
    final previous = _editor;
    if (_documentListener != null) previous?.documentChanges.removeListener(_documentListener!);
    previous?.endLifetime();
    final editor = _editor = EditorSession(
      _library.document,
      defaults: previous?.defaults,
    );
    _documentListener = () {
      if (editor.isLive) _library.update(editor.document);
    };
    editor.documentChanges.addListener(_documentListener!);
    if (previous != null) WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  });

  @override
  void dispose() {
    _events.dispose();
    _viewportSaveTimer?.cancel();
    if (_documentListener != null) _editor?.documentChanges.removeListener(_documentListener!);
    _editor?.dispose();
    _sync?.dispose();
    _notifications.dispose();
    _library
      ..removeListener(_libraryChanged)
      ..dispose();
    super.dispose();
  }

  // ---------- File presentation ----------

  Future<void> _showPicker() async {
    if (_pickerOpen) return;
    _pickerOpen = true;
    // The view belongs to this canvas, and the picker may open another one before it is saved.
    _flushViewport();
    await _library.look();
    if (!mounted) return;
    await showScaleDialog<void>(
      context: context,
      dimmed: false,
      builder: (_) => ListenableBuilder(
        listenable: Listenable.merge([_library, _sync?.changes]),
        builder: (_, _) => CanvasFilePicker(controller: _library, copyLinkFor: _copyLinkFor),
      ),
    );
    _pickerOpen = false;
    if (mounted) _updateCover();
  }

  VoidCallback? _copyLinkFor(String fileId) =>
      _sync?.shareUriFor?.call(fileId) == null ? null : () => unawaited(_copyLink(fileId));

  Future<void> _copyLink(String fileId) async {
    final uri = _sync?.shareUriFor?.call(fileId);
    if (uri == null) return;
    try {
      final text = uri.toString();
      final write = widget.writeClipboardText;
      if (write == null) {
        await Clipboard.setData(ClipboardData(text: text));
      } else {
        await write(text);
      }
    } on Object {
      _notifications.showError('Could not copy canvas link.');
    }
  }

  // ---------- Imports ----------

  /// Picks a file and imports it. Returns false if nothing was imported.
  Future<bool> _importFile() async {
    final ({String name, Uint8List bytes})? file;
    try {
      file = await widget.services.projectFiles.open();
    } on Object catch (error, stackTrace) {
      return await _showImport('', (_) => Future.error(error, stackTrace));
    }
    if (file == null) return false;
    final (:name, :bytes) = file;
    return await _showImport(name, (_) async => transferSourceFromFile(name: name, bytes: bytes));
  }

  Future<bool> _showImport(
    String name,
    Future<TransferSource> Function(bool Function() isCurrent) open, {
    GitHubDestination? destination,
  }) async {
    if (!mounted) return false;
    return await showImportDialog(
      context,
      library: _library,
      name: name,
      open: open,
      destination: destination,
      whileSaving: (save) => _finishFirst('An import is still being saved.', () => _whileBlocked(save)),
    );
  }

  // ---------- Editor connection ----------

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider<NotificationController>.value(value: _notifications),
      Provider<Attachments>.value(value: _attachments),
      ChangeNotifierProvider<EditorSession?>.value(value: _editor),
      ChangeNotifierProvider<LibraryController>.value(value: _library),
    ],
    child: Builder(builder: _buildPage),
  );

  // Library notifications rebuild the page only when one of these selected values changes.
  Widget _buildPage(BuildContext context) {
    final openPath = context.select<LibraryController, String>((controller) => controller.openPath);
    final covered = context.select<LibraryController, bool>((library) => library.state != OpenCanvasState.open);
    return CanvasPage(
      onViewportChanged: _viewportChanged,
      blocked: _blockers > 0 || covered,
      libraryPath: openPath.substring(0, openPath.length - canvasFileSuffix.length).split('/'),
      onOpenLibrary: _showPicker,
      onImport: _importFile,
      onExportCanvas: () => _finishFirst(_exporting, _library.exportCanvas),
      onExportLibrary: () => _finishFirst(_exporting, _library.exportLibrary),
      readClipboard: widget.readClipboard,
      writeClipboardText: widget.writeClipboardText,
      syncSettings: widget.services.createSync == null ? platform.syncNotice : _sync?.settings,
      openSyncOnLaunch: _returnToSync,
      titleIndicator: _syncTitle?.uncommitted ?? false ? '*' : null,
      titleIndicatorLabel: 'Uncommitted changes',
      titleActionLabel: 'Commit',
      showTitleActionWithoutHover: widget.showTitleActionWithoutHover ?? _events.touchOnly,
      onTitleAction: _syncTitle?.commit,
    );
  }
}
