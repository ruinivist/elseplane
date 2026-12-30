// Connects the canvas editor lifetime to library durability and file presentation.
// Used by the root app to compose injected storage, editor snapshots, and settings actions.

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:elseplane/app/app_platform.dart' as platform;
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/github/github_api.dart';
import 'package:elseplane/github/github_sync.dart';
import 'package:elseplane/github/github_sync_settings.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/library/transfer/canvas_project_files.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/widgets/canvas_file_picker.dart';
import 'package:elseplane/publishing/publisher.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// ---------- Workspace ----------

class Workspace extends StatefulWidget {
  const Workspace({
    required this.libraryStore,
    required this.attachmentStore,
    required this.projectFiles,
    this.publisher,
    this.readClipboard,
    this.writeClipboardText,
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
  final PublisherFactory? publisher;
  final Future<CanvasClipboardSnapshot> Function()? readClipboard;
  final Future<void> Function(String text)? writeClipboardText;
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

  late final platform.WorkspaceEvents _events;
  late final _library = LibraryController(
    store: widget.libraryStore,
    attachments: widget.attachmentStore,
    files: widget.projectFiles,
    onAttachmentPathsChanged: _invalidateAttachments,
  );
  late final _notifications = NotificationController();
  Publisher? _publisher;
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
          navigate: widget.navigateGitHubAuthorization!,
          consumeCompletion: widget.consumeGitHubCompletion!,
          openLink: widget.openGitHubLink!,
        );
  EditorSession? _editor;
  VoidCallback? _documentListener;
  String? _fileId;
  CanvasViewport? _pendingViewport;
  Timer? _viewportSaveTimer;
  Object? _reportedSaveError;
  var _blocked = false;
  var _transferActive = false;
  var _returnToSync = false;
  void Function(Set<String>)? _attachmentInvalidator;

  @override
  void initState() {
    super.initState();
    _events = platform.WorkspaceEvents(_autosaveViewport, () => setState(() {}), _requestExit);
    _library.addListener(_libraryChanged);
    unawaited(_load());
  }

  Future<AppExitResponse> _requestExit() async {
    if (_editor == null) return AppExitResponse.exit;
    if (_blocked || _transferActive) return AppExitResponse.cancel;
    setState(() => _blocked = true);
    try {
      _flushViewport();
      await _library.flush();
    } on Object {
      if (mounted) {
        setState(() => _blocked = false);
        _notifications.showError('Could not save canvas. Try closing again.');
      }
      return AppExitResponse.cancel;
    }
    _editor?.endLifetime();
    platform.closeLibrary(widget.libraryStore);
    return AppExitResponse.exit;
  }

  Future<void> _load() async {
    try {
      await _library.load();
      if (!mounted) return;
      _returnToSync = _github?.restore() ?? false;
      _replaceEditor();
      final publisher = widget.publisher?.call(
        library: _library,
        attachments: widget.attachmentStore,
        beginTransfer: _beginTransfer,
        endTransfer: _endTransfer,
        resumeInput: _resumeCanvasInput,
        report: _notifications.showError,
      );
      setState(() => _publisher = publisher);
    } on Object {
      if (_editor == null) platform.closeLibrary(widget.libraryStore, startupFailed: true);
      if (mounted) {
        _notifications.showError('Could not load saved canvas');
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
    _flushViewport();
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
      _notifications.showError('Could not save canvas');
    }
    _reportedSaveError = error;
    _github?.updateCanvas();
  }

  void _invalidateAttachments(Set<String> paths) {
    _attachmentInvalidator?.call(paths);
    _github?.attachmentsChanged();
    _publisher?.attachmentsChanged(paths);
  }

  // Keep a stable callback tear-off so CanvasView does not re-register on every rebuild.
  // ignore: use_setters_to_change_properties
  void _registerAttachmentInvalidator(void Function(Set<String>)? invalidator) => _attachmentInvalidator = invalidator;

  bool get _hasPendingViewport {
    final view = _pendingViewport;
    return view != null && view != _editor?.document.viewport && isValidCanvasViewport(view);
  }

  /// What the title shows about uncommitted work, including a viewport that is not saved yet.
  ({bool uncommitted, bool canCommit}) _commitState(GitHubSync? sync) {
    if (sync == null) return (uncommitted: false, canCommit: false);
    final viewportDirty = _hasPendingViewport && sync.destination != null;
    return (
      uncommitted: sync.uncommitted || viewportDirty,
      canCommit: sync.commitInProgress || (!sync.busy && (sync.canCommitCurrent || (viewportDirty && sync.canCommit))),
    );
  }

  void _viewportChanged(CanvasViewport view) {
    final before = _commitState(_github);
    _pendingViewport = view;
    if (_commitState(_github) != before) setState(() {});
    _scheduleViewportSave();
  }

  void _scheduleViewportSave() {
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = Timer(const Duration(milliseconds: 300), _autosaveViewport);
  }

  void _autosaveViewport() {
    if (_flushViewport()) unawaited(_library.autosave());
  }

  bool _flushViewport({bool allowTemporary = false}) {
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = null;
    final view = _pendingViewport;
    if (view == null || (!allowTemporary && !_library.hasDurableLibrary && !_library.isDirty)) return false;
    _pendingViewport = null;
    return _fileId == _library.library.currentId && (_editor?.setViewport(view) ?? false);
  }

  void _replaceEditor() => setState(() {
    _viewportSaveTimer?.cancel();
    _viewportSaveTimer = null;
    _pendingViewport = null;
    final previous = _editor;
    if (_documentListener != null) previous?.documentChanges.removeListener(_documentListener!);
    previous?.endLifetime();
    final fileId = _fileId = _library.library.currentId;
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
    _events.dispose();
    _viewportSaveTimer?.cancel();
    if (_documentListener != null) _editor?.documentChanges.removeListener(_documentListener!);
    _editor?.dispose();
    _github?.dispose();
    _publisher?.dispose();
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
      _flushViewport();
      await _library.flush();
      if (!mounted) return;
      final github = _github;
      final selectedId = await showScaleDialog<String>(
        context: context,
        dimmed: false,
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
      _notifications.showError('Could not open canvas. Your current canvas is still open.');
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
      _notifications.showError('Could not copy canvas link.');
    }
  }

  // ---------- Settings transfers ----------

  void _commitCanvas(BuildContext context) {
    final github = _github!;
    if (!github.commitInProgress) _flushViewport();
    unawaited(github.commit(context));
  }

  Future<bool> _exportCanvas() => _runExport(() => _library.exportCanvas(_fileId!));

  Future<bool> _exportLibrary() => _runExport(_library.exportLibrary);

  Future<bool> _runExport(Future<bool> Function() save) async {
    if (_github?.rejectDuringCommit() == true) return false;
    if (_fileId == null || !_beginTransfer()) return false;
    try {
      _flushViewport(allowTemporary: true);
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
                  'The following canvas paths already exist. Shared attachments may also change in other canvases.',
                ),
                const SizedBox(height: 12),
                for (final path in paths.toList()..sort()) Text(path),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(
                style: filledStyle(BTheme.of(context), danger: true),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Overwrite and import'),
              ),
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
          'Attachments may have changed. Imported canvases were not saved.',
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

  // ---------- Editor connection ----------

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider<NotificationController>.value(value: _notifications),
      Provider<AttachmentStore>.value(value: widget.attachmentStore),
      ChangeNotifierProvider<EditorSession?>.value(value: _editor),
      ChangeNotifierProvider<LibraryController>.value(value: _library),
      ChangeNotifierProvider<GitHubSync?>.value(value: _github),
    ],
    child: Builder(builder: _buildPage),
  );

  // Library and GitHub notifications rebuild the page only when one of these selected values changes.
  Widget _buildPage(BuildContext context) {
    final fileId = _fileId;
    final github = _github;
    // The library notifies after saves and file operations, not after each edit, so these can walk its files.
    final libraryPath = fileId == null
        ? const ['Untitled']
        : context.select<LibraryController, List<String>>(
            (controller) => [
              for (final file in controller.library.path(controller.library.currentId)) file.name,
            ],
          );
    final canvasDirectory = fileId == null
        ? ''
        : context.select<LibraryController, String>(
            (controller) => controller.library.files.any((file) => file.id == fileId)
                ? controller.library.parentDirectory(fileId)
                : '',
          );
    final (:uncommitted, :canCommit) = context.select(_commitState);
    return CanvasPage(
      onViewportChanged: _viewportChanged,
      blocked: _blocked,
      libraryPath: libraryPath,
      onOpenLibrary: _showLibrary,
      onImport: _import,
      onExportCanvas: _exportCanvas,
      onExportLibrary: _exportLibrary,
      canvasDirectory: canvasDirectory,
      onAttachmentInvalidatorChanged: _registerAttachmentInvalidator,
      readClipboard: widget.readClipboard,
      writeClipboardText: widget.writeClipboardText,
      syncSettings: github == null ? _publisher?.settings ?? platform.syncNotice : GitHubSyncSettings(sync: github),
      openSyncOnLaunch: _returnToSync,
      titleIndicator: uncommitted ? '*' : null,
      titleIndicatorLabel: 'Uncommitted changes',
      titleActionLabel: 'Commit',
      showTitleActionWithoutHover: widget.showTitleActionWithoutHover ?? _events.touchOnly,
      onTitleAction: canCommit && _editor != null ? _commitCanvas : null,
    );
  }
}
