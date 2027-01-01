import 'dart:async';

import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/canvas_transfer_zip.dart';
import 'package:elseplane/sync/github/github_public_share_client.dart';
import 'package:elseplane/sync/github/github_share_attachments.dart';
import 'package:elseplane/sync/github/github_share_link.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class SharedCanvas extends StatefulWidget {
  const SharedCanvas({
    required this.route,
    required this.projectFiles,
    required this.createHttpClient,
    required this.openLibrary,
    super.key,
  });

  final Uri route;
  final CanvasProjectFiles projectFiles;
  final http.Client Function() createHttpClient;
  final VoidCallback openLibrary;

  @override
  State<SharedCanvas> createState() => _SharedCanvasState();
}

class _SharedCanvasState extends State<SharedCanvas> {
  final _notifications = NotificationController();
  GitHubPublicShareClient? _client;
  late GitHubShareLink _link;
  late GitHubShareAttachments _store;
  late Attachments _attachments;
  EditorSession? _editor;
  String? _documentError;
  VoidCallback? _closeImageWarning;
  Future<bool>? _export;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _documentError = null);
    _client?.dispose();
    _client = null;
    GitHubPublicShareClient? client;
    try {
      final link = _link = GitHubShareLink.parse(widget.route);
      client = _client = GitHubPublicShareClient(widget.createHttpClient());
      final document = await client.loadDocument(link);
      if (!mounted || !identical(_client, client)) return;
      _store = GitHubShareAttachments(client, link, onFailure: _offerImageRetry);
      _attachments = Attachments(_store);
      // Text reads a picture only once it is on screen. Reading all of them now keeps scrolling free of gaps.
      for (final reference in canvasAttachmentPaths(document.elements)) {
        _attachments.read(reference).ignore();
      }
      setState(() => _editor = EditorSession(document));
    } on FormatException {
      if (mounted && identical(_client, client)) {
        setState(() => _documentError = 'Invalid share link or canvas file.');
      }
    } on GitHubShareFailure catch (error) {
      if (mounted && identical(_client, client)) setState(() => _documentError = error.message);
    }
  }

  void _offerImageRetry(String message) {
    if (!mounted || _client == null) return;
    _closeImageWarning?.call();
    _closeImageWarning = _notifications.show(
      message,
      severity: NotificationSeverity.warning,
      action: NotificationAction(label: 'Retry missing images', onPressed: _retryImages),
    );
  }

  void _retryImages() {
    _closeImageWarning?.call();
    _store.retryFailed(_attachments.announce);
  }

  Future<void> _showExplorer() async {
    final openLibrary = await showScaleDialog<bool>(
      context: context,
      dimmed: false,
      builder: (context) => SurfaceConfirmationDialog(
        title: const Text('Explorer'),
        content: TextButton(
          onPressed: () => Navigator.pop(context),
          style: rowStyle(BTheme.of(context), current: true, marker: ControlMarker.bar),
          child: Semantics(selected: true, child: Text(_link.canvasName)),
        ),
        actions: [
          const Text('Temporary edits aren’t saved.'),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Open my library')),
        ],
      ),
    );
    if (mounted && openLibrary == true) _leave();
  }

  void _leave() {
    _client?.dispose();
    _client = null;
    _editor?.endLifetime();
    widget.openLibrary();
  }

  /// Exporting again while an export still waits for its pictures gives the same result.
  Future<bool> _exportCanvas() => _export ??= _saveExport().whenComplete(() => _export = null);

  /// Waits for the pictures it needs, and fails if one of them could not be downloaded.
  Future<bool> _saveExport() async {
    try {
      final tree = await encodeTransfer(singleTransferCanvas(_link.canvasPath, _editor!.document), _attachments);
      if (!mounted || _client == null) return false;
      return await widget.projectFiles.save(
        encodeTransferZip(tree),
        suggestedName: 'canvas.elseplane.zip',
        mimeType: 'application/zip',
      );
    } on GitHubShareFailure catch (failure) {
      if (!mounted || _client == null) return false;
      _offerImageRetry(failure.message);
      rethrow;
    }
  }

  @override
  void dispose() {
    _client?.dispose();
    _editor?.dispose();
    _notifications.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = _editor;
    if (editor == null) {
      final error = _documentError;
      return Scaffold(
        body: Center(
          child: error == null
              ? const CircularProgressIndicator(semanticsLabel: 'Loading shared canvas')
              : SurfaceConfirmationDialog(
                  title: const Text('Could not open shared canvas'),
                  content: Text(error),
                  actions: [
                    TextButton(onPressed: _leave, child: const Text('Open my library')),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
        ),
      );
    }
    final link = _link;
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<NotificationController>.value(value: _notifications),
        Provider<Attachments>.value(value: _attachments),
        ChangeNotifierProvider<EditorSession?>.value(value: editor),
      ],
      child: CanvasPage(
        libraryPath: [link.canvasName],
        onOpenLibrary: _showExplorer,
        onExportCanvas: _exportCanvas,
      ),
    );
  }
}
