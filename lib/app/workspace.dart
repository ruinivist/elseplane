// Connects the canvas editor lifetime to library durability and file presentation.
// Used by the root app to compose injected storage, editor snapshots, and settings actions.

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/canvas_viewport.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/github/github_browser.dart';
import 'package:elseplane/github/github_sync.dart';
import 'package:elseplane/github/github_sync_settings.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/transfer/canvas_project_files.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

// ---------- Workspace ----------

class Workspace extends StatefulWidget {
  const Workspace({
    required this.libraryStore,
    required this.attachmentStore,
    required this.projectFiles,
    this.readClipboard,
    this.writeClipboardText,
    this.themeMode = ThemeMode.light,
    this.onSurfaceStyleChanged,
    this.onThemeModeChanged,
    this.githubApi,
    this.githubAppSlug,
    this.navigateGitHubAuthorization,
    this.consumeGitHubCompletion,
    this.openGitHubLink,
    this.showTitleActionWithoutHover,
    super.key,
  });

  final LibraryStore libraryStore;
  final AttachmentStore attachmentStore;
  final CanvasProjectFiles projectFiles;
  final Future<CanvasClipboardSnapshot> Function()? readClipboard;
  final Future<void> Function(String text)? writeClipboardText;
  final ThemeMode themeMode;
  final Future<void> Function(SurfaceStyle)? onSurfaceStyleChanged;
  final Future<void> Function(ThemeMode)? onThemeModeChanged;
  final GitHubApi? githubApi;
  final String? githubAppSlug;
  final void Function(Uri)? navigateGitHubAuthorization;
  final bool Function()? consumeGitHubCompletion;
  final void Function(String url)? openGitHubLink;
  final bool? showTitleActionWithoutHover;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  // ---------- Lifetime ----------

  late final web.MediaQueryList _touchOnly = web.window.matchMedia('(any-hover: none) and (any-pointer: coarse)');
  late final JSFunction _touchOnlyChanged = ((web.Event _) => setState(() {})).toJS;
  late final JSFunction _visibilityChanged = ((web.Event _) {
    if (web.document.hidden) _flushViewport();
  }).toJS;
  late final _library = LibraryController(
    store: widget.libraryStore,
    attachments: widget.attachmentStore,
    files: widget.projectFiles,
    onAttachmentPathsChanged: _invalidateAttachments,
  );
  late final _notifications = NotificationController();
  late final Widget _notificationHost = NotificationHost(controller: _notifications);
  late final GitHubSync? _github = widget.githubApi == null
      ? null
      : GitHubSync(
          api: widget.githubApi!,
          appSlug: widget.githubAppSlug!,
          library: _library,
          attachmentStore: widget.attachmentStore,
          notifications: _notifications,
          beginTransfer: _beginTransfer,
          endTransfer: _endTransfer,
          resumeCanvasInput: _resumeCanvasInput,
          prepareImport: _prepareGitHubImport,
          applyImport: _applyGitHubImport,
          navigate: widget.navigateGitHubAuthorization ?? navigateGitHubAuthorization,
          consumeCompletion: widget.consumeGitHubCompletion ?? consumeGitHubCompletion,
          openLink: widget.openGitHubLink ?? openGitHubLink,
        );
  EditorSession? _editor;
  VoidCallback? _documentListener;
  String? _fileId;
  CanvasViewport _initialViewport = defaultCanvasViewport;
  CanvasViewport _savedViewport = defaultCanvasViewport;
  CanvasViewport? _pendingViewport;
  ValueChanged<CanvasViewport>? _onViewportChanged;
  Timer? _viewportSaveTimer;
  Object? _reportedSaveError;
  var _blocked = false;
  var _transferActive = false;
  var _returnToSync = false;
  void Function(Set<String>)? _attachmentInvalidator;

  @override
  void initState() {
    super.initState();
    _touchOnly.addEventListener('change', _touchOnlyChanged);
    web.document.addEventListener('visibilitychange', _visibilityChanged);
    _library.addListener(_libraryChanged);
    _github?.addListener(_githubChanged);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _library.load();
      if (!mounted) return;
      _returnToSync = _github?.restore() ?? false;
      _replaceEditor();
    } on Object {
      if (mounted) {
        _notifications.show('Could not load saved canvas', severity: NotificationSeverity.error);
      }
    }
  }

  bool _beginTransfer() {
    if (_transferActive || _blocked || _editor == null) return false;
    setState(() {
      _transferActive = true;
      _blocked = true;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    return true;
  }

  void _endTransfer() {
    if (!mounted) return;
    setState(() {
      _transferActive = false;
      _blocked = false;
    });
  }

  void _resumeCanvasInput() {
    if (mounted) setState(() => _blocked = false);
  }

  void _libraryChanged() {
    if (!mounted) return;
    if (_library.hasDurableLibrary && _pendingViewport != null && _viewportSaveTimer == null) {
      _scheduleViewportSave();
    }
    final error = _library.saveError;
    if (error != null && !identical(error, _reportedSaveError)) {
      _notifications.show('Could not save canvas', severity: NotificationSeverity.error);
    }
    _reportedSaveError = error;
    _github?.updateCanvas();
    setState(() {});
  }

  void _githubChanged() {
    if (mounted) setState(() {});
  }

  void _invalidateAttachments(Set<String> paths) {
    _attachmentInvalidator?.call(paths);
    _github?.attachmentsChanged();
  }

  // Keep a stable callback tear-off so CanvasView does not re-register on every rebuild.
  // ignore: use_setters_to_change_properties
  void _registerAttachmentInvalidator(void Function(Set<String>)? invalidator) => _attachmentInvalidator = invalidator;

  String _viewportKey(String fileId) => 'elseplane.viewport.$fileId';

  // Keep restored positions within the range where the grid can step through cells on web.
  static bool _validViewportCoordinate(num value) => value.abs() <= 1e15;

  CanvasViewport _readViewport(String fileId) {
    if (!_library.hasDurableLibrary) return defaultCanvasViewport;
    try {
      final value = web.window.localStorage.getItem(_viewportKey(fileId));
      if (value == null) return defaultCanvasViewport;
      if (jsonDecode(value) case {'x': final num x, 'y': final num y, 'scale': final num scale}
          when _validViewportCoordinate(x) && _validViewportCoordinate(y) && scale.isFinite && scale > 0) {
        return (offset: Offset(x.toDouble(), y.toDouble()), scale: scale.toDouble());
      }
    } on Object {
      // View storage is best effort.
    }
    return defaultCanvasViewport;
  }

  void _scheduleViewportSave() {
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = Timer(const Duration(milliseconds: 300), _flushViewport);
  }

  void _flushViewport() {
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = null;
    final fileId = _fileId;
    final view = _pendingViewport;
    if (fileId == null || view == null || !_library.hasDurableLibrary) return;
    _pendingViewport = null;
    if (view == _savedViewport ||
        !_validViewportCoordinate(view.offset.dx) ||
        !_validViewportCoordinate(view.offset.dy) ||
        !_library.library.files.any((file) => file.id == fileId)) {
      return;
    }
    try {
      web.window.localStorage.setItem(
        _viewportKey(fileId),
        jsonEncode({'x': view.offset.dx, 'y': view.offset.dy, 'scale': view.scale}),
      );
      _savedViewport = view;
    } on Object {
      // View storage is best effort.
    }
  }

  void _openViewport(String fileId) {
    _flushViewport();
    _pendingViewport = null;
    _fileId = fileId;
    _initialViewport = _savedViewport = _readViewport(fileId);
    late final ValueChanged<CanvasViewport> onChanged;
    onChanged = (view) {
      if (!identical(_onViewportChanged, onChanged)) return;
      _pendingViewport = view;
      _scheduleViewportSave();
    };
    _onViewportChanged = onChanged;
  }

  void _replaceEditor() => setState(() {
    final previous = _editor;
    if (_documentListener != null) previous?.documentChanges.removeListener(_documentListener!);
    previous?.endLifetime();
    final fileId = _library.library.currentId;
    if (fileId != _fileId) _openViewport(fileId);
    final token = _library.documentToken;
    final editor = _editor = EditorSession(
      _library.library.current.document!,
      initialColor: defaultCanvasColor,
      defaults: previous?.defaults,
    );
    _documentListener = () {
      if (editor.isLive && identical(token, _library.documentToken)) {
        _library.updateDocument(fileId, editor.document);
        _github?.updateCanvas();
      }
    };
    editor.documentChanges.addListener(_documentListener!);
    if (previous != null) WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  });

  @override
  void dispose() {
    _touchOnly.removeEventListener('change', _touchOnlyChanged);
    web.document.removeEventListener('visibilitychange', _visibilityChanged);
    _viewportSaveTimer?.cancel();
    _onViewportChanged = null;
    if (_documentListener != null) _editor?.documentChanges.removeListener(_documentListener!);
    _editor?.dispose();
    _github?.dispose();
    _notifications.dispose();
    _library
      ..removeListener(_libraryChanged)
      ..dispose();
    super.dispose();
  }

  // ---------- File presentation ----------

  Future<void> _showLibrary() async {
    if (_github?.rejectDuringCommit() == true) return;
    if (_editor == null || _transferActive || _blocked) return;
    setState(() => _blocked = true);
    try {
      await _library.flush();
      if (!mounted) return;
      final github = _github;
      final selectedId = await showScaleDialog<String>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (_) {
          if (github == null) return CanvasFilePicker(controller: _library);
          return ListenableBuilder(
            listenable: github,
            builder: (_, _) => CanvasFilePicker(controller: _library, copyLinkFor: _copyLinkFor),
          );
        },
      );
      if (mounted && selectedId != null && selectedId != _fileId) _replaceEditor();
    } on Object {
      _showError('Could not open canvas. Your current canvas is still open.');
    } finally {
      if (mounted) setState(() => _blocked = false);
    }
  }

  VoidCallback? _copyLinkFor(String fileId) =>
      _github?.shareUriFor(fileId) == null ? null : () => unawaited(_copyLink(fileId));

  Future<void> _copyLink(String fileId) async {
    final uri = _github?.shareUriFor(fileId);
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
      _showError('Could not copy canvas link.');
    }
  }

  // ---------- Settings transfers ----------

  Future<bool> _exportCanvas() => _runExport(() => _library.exportCanvas(_fileId!));

  Future<bool> _exportLibrary() => _runExport(_library.exportLibrary);

  Future<bool> _runExport(Future<bool> Function() save) async {
    if (_github?.rejectDuringCommit() == true) return false;
    if (_fileId == null || !_beginTransfer()) return false;
    try {
      await _library.flush();
      return await save();
    } finally {
      _endTransfer();
    }
  }

  Future<bool> _import() async {
    if (_github?.rejectDuringCommit() == true) return false;
    if (_fileId == null || !_beginTransfer()) return false;
    try {
      final source = await _library.readTransferSource();
      if (!mounted || source == null) return false;
      final result = await _importTransfer(source);
      return result.failure == null && result.metadataSaved;
    } on Exception {
      await _showTransferReport(
        TransferImportResult(
          skippedCanvases: const [],
          writtenImagePaths: const [],
          metadataSaved: false,
          failure: const TransferFailure(reason: 'Could not prepare transfer', stage: TransferFailureStage.preparation),
        ),
      );
      return false;
    } finally {
      _endTransfer();
    }
  }

  Future<TransferImportResult> _importTransfer(TransferSource source) async {
    TransferImport? candidate;
    Future<void> presentResult(TransferImportResult result, {bool cancelled = false}) async {
      await _showTransferReport(result, candidate: candidate, cancelled: cancelled);
    }

    try {
      await _library.flush();
      candidate = await decodeTransfer(source);
      final merge = await _library.previewTransferImport(candidate);
      if (!mounted) {
        return _transferResult(candidate.skippedCanvases);
      }
      if (merge.overwritePaths.isNotEmpty && !await _confirmTransferOverwrite(merge.overwritePaths)) {
        final result = _transferResult(candidate.skippedCanvases);
        await presentResult(result, cancelled: true);
        return result;
      }
      if (!mounted) return _transferResult(candidate.skippedCanvases);

      final result = await _applyTransferImport(
        merge,
        confirmedOverwritePaths: merge.overwritePaths,
      );
      await presentResult(result);
      return result;
    } on Exception {
      final result = _transferResult(
        candidate?.skippedCanvases ?? const [],
        failure: const TransferFailure(reason: 'Could not prepare transfer', stage: TransferFailureStage.preparation),
      );
      await presentResult(result);
      return result;
    }
  }

  Future<TransferMerge?> _prepareGitHubImport(TransferSource source, bool Function() isCurrent) async {
    if (!mounted || !isCurrent()) return null;
    await _library.flush();
    if (!mounted || !isCurrent()) return null;
    final candidate = await decodeTransfer(source, maxConcurrentReads: 8, isCurrent: isCurrent);
    if (!mounted || !isCurrent()) return null;
    return await _library.previewTransferImport(candidate);
  }

  Future<TransferImportResult> _applyGitHubImport(
    TransferMerge merge,
    Set<String> confirmedOverwritePaths,
    GitHubDestination destination,
  ) => _applyTransferImport(
    merge,
    confirmedOverwritePaths: confirmedOverwritePaths,
    githubDestination: destination,
  );

  Future<TransferImportResult> _applyTransferImport(
    TransferMerge merge, {
    required Set<String> confirmedOverwritePaths,
    GitHubDestination? githubDestination,
  }) async {
    final token = _library.documentToken;
    final result = await _library.importTransfer(
      merge,
      confirmedOverwritePaths: confirmedOverwritePaths,
      githubDestination: githubDestination,
    );
    if (result.metadataSaved && !identical(token, _library.documentToken) && mounted) _replaceEditor();
    return result;
  }

  TransferImportResult _transferResult(
    List<TransferIssue> skipped, {
    TransferFailure? failure,
  }) => TransferImportResult(
    skippedCanvases: skipped,
    writtenImagePaths: const [],
    metadataSaved: false,
    failure: failure,
  );

  Future<bool> _confirmTransferOverwrite(Set<String> paths) async {
    if (!mounted) return false;
    return await showScaleDialog<bool>(
          context: context,
          builder: (context) => SurfaceConfirmationDialog(
            title: const Text('Overwrite canvases?'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'The following canvas paths already exist. Shared images may also change in other canvases.',
                ),
                const SizedBox(height: 12),
                for (final path in paths.toList()..sort()) Text(path),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Overwrite and import')),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _showTransferReport(
    TransferImportResult result, {
    TransferImport? candidate,
    bool cancelled = false,
  }) async {
    if (!mounted) return;
    final lines = <String>[
      if (cancelled) 'Import canceled.',
      if (!cancelled && result.metadataSaved)
        'Imported ${candidate?.canvases.length ?? 0} ${candidate?.canvases.length == 1 ? 'canvas' : 'canvases'}.',
      if (!cancelled && !result.metadataSaved && result.writtenImagePaths.isNotEmpty && result.failure == null)
        'Images changed; the library metadata was unchanged.',
      if (result.failure case final failure?) ...[
        if (failure.stage == TransferFailureStage.imageWrite ||
            (failure.stage == TransferFailureStage.publication && result.writtenImagePaths.isNotEmpty))
          'Images may have changed; imported canvases were not saved.',
        '${failure.reason}${failure.path == null ? '' : ': ${failure.path}'}',
      ],
      if (result.skippedCanvases.isNotEmpty) 'Skipped canvases:',
      for (final issue in result.skippedCanvases) '${issue.path}: ${issue.reason}',
      if (!cancelled && result.failure == null && !result.metadataSaved && result.writtenImagePaths.isEmpty)
        'No changes to import.',
    ];
    await showScaleDialog<void>(
      context: context,
      builder: (context) => SurfaceConfirmationDialog(
        title: const Text('Import result'),
        content: Text(lines.join('\n')),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    _notifications.show(message, severity: NotificationSeverity.error);
  }

  // ---------- Editor connection ----------

  @override
  Widget build(BuildContext context) {
    final fileId = _fileId;
    final fileExists = fileId != null && _library.library.files.any((file) => file.id == fileId);
    final github = _github;
    return CanvasPage(
      session: _editor,
      canvasId: fileId,
      initialViewport: _initialViewport,
      onViewportChanged: _onViewportChanged,
      blocked: _blocked,
      libraryPath: fileId == null
          ? const ['Untitled']
          : _library.library.path(_library.library.currentId).map((file) => file.name).toList(),
      attachmentStore: widget.attachmentStore,
      onError: _showError,
      onOpenLibrary: _showLibrary,
      onImport: _import,
      onExportCanvas: _exportCanvas,
      onExportLibrary: _exportLibrary,
      canvasDirectory: fileExists ? _library.library.parentDirectory(fileId) : '',
      onAttachmentInvalidatorChanged: _registerAttachmentInvalidator,
      readClipboard: widget.readClipboard,
      writeClipboardText: widget.writeClipboardText,
      themeMode: widget.themeMode,
      onSurfaceStyleChanged: widget.onSurfaceStyleChanged,
      onThemeModeChanged: widget.onThemeModeChanged,
      syncSettings: github == null ? null : GitHubSyncSettings(sync: github),
      openSyncOnLaunch: _returnToSync,
      titleIndicator: github?.uncommitted == true ? '*' : null,
      titleIndicatorLabel: 'Uncommitted changes',
      titleActionLabel: 'Commit',
      showTitleActionWithoutHover: widget.showTitleActionWithoutHover ?? _touchOnly.matches,
      onTitleAction:
          github != null && _editor != null && (github.commitInProgress || (github.canCommitCurrent && !github.busy))
          ? github.commit
          : null,
      notification: _notificationHost,
    );
  }
}
