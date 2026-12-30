import 'dart:async';
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/attachment_references.dart';
import 'package:elseplane/canvas/editor/canvas_page.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/github/github_public_share_client.dart';
import 'package:elseplane/github/github_share_link.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/transfer/canvas_project_files.dart';
import 'package:elseplane/library/transfer/canvas_transfer.dart';
import 'package:elseplane/library/transfer/canvas_transfer_zip.dart';
import 'package:elseplane/theme/preset_colors.dart';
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
  final _attachments = _TemporaryAttachments();
  final _unresolved = <String>{};
  final _missing = <String>{};
  final _notifications = NotificationController();
  GitHubPublicShareClient? _client;
  late GitHubShareLink _link;
  EditorSession? _editor;
  void Function(Set<String>)? _invalidate;
  String? _documentError;
  String? _imageFailure;
  bool _fetchingImages = false;
  bool _exporting = false;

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
      _unresolved.addAll(
        canvasAttachmentPaths(document.elements)
            .map((reference) => resolveAttachmentPath(link.canvasDirectory, reference)),
      );
      setState(() => _editor = EditorSession(document, initialColor: defaultCanvasColor));
      unawaited(_loadImages());
    } on FormatException {
      if (mounted && identical(_client, client)) {
        setState(() => _documentError = 'Invalid share link or canvas file.');
      }
    } on GitHubShareFailure catch (error) {
      if (mounted && identical(_client, client)) setState(() => _documentError = error.message);
    }
  }

  Future<void> _loadImages({bool retry = false}) async {
    final client = _client;
    if (client == null || _fetchingImages || _unresolved.isEmpty || (!retry && _imageFailure != null)) return;
    _imageFailure = null;
    _fetchingImages = true;
    var loaded = false;
    try {
      await client.loadAttachments(_link, _unresolved.toList(), (path, bytes) {
        if (!mounted || !identical(_client, client)) return;
        _unresolved.remove(path);
        if (bytes == null) {
          _missing.add(path);
        } else if (_attachments.acceptRemote(path, bytes)) {
          _invalidate?.call({path});
        }
      });
      loaded = true;
    } on GitHubShareFailure catch (error) {
      if (mounted && identical(_client, client)) {
        _imageFailure = error.message;
        _offerImageRetry(error.message);
      }
    } finally {
      _fetchingImages = false;
    }
    // An export attempt may have registered more references during this batch.
    if (loaded && mounted && identical(_client, client) && _unresolved.isNotEmpty) {
      unawaited(_loadImages());
    }
  }

  void _offerImageRetry(String message) => _notifications.show(
    message,
    severity: NotificationSeverity.warning,
    action: NotificationAction(label: 'Retry missing images', onPressed: () => unawaited(_loadImages(retry: true))),
  );

  // Keep the same callback across rebuilds so CanvasView retains its registration.
  // ignore: use_setters_to_change_properties
  void _registerInvalidator(void Function(Set<String>)? invalidate) => _invalidate = invalidate;

  Future<void> _showExplorer() async {
    final openLibrary = await showScaleDialog<bool>(
      context: context,
      dimmed: false,
      builder: (context) => SurfaceConfirmationDialog(
        title: const Text('Explorer'),
        content: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: BSpacing.panel),
          selected: true,
          selectedColor: BTheme.of(context).colors.strong,
          selectedTileColor: BTheme.of(context).colors.current,
          title: Text(_link.canvasName),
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

  Future<bool> _exportCanvas() async {
    if (_exporting) return false;
    final link = _link;
    final document = _editor!.document;
    final unknown = [
      for (final reference in canvasAttachmentPaths(document.elements))
        if (resolveAttachmentPath(link.canvasDirectory, reference) case final path
            when !_missing.contains(path) && !_attachments.hasResolved(path))
          path,
    ];
    if (unknown.isNotEmpty) {
      _unresolved.addAll(unknown);
      final failure = _imageFailure;
      if (failure == null) {
        unawaited(_loadImages());
      } else {
        _offerImageRetry(failure);
      }
      throw const FormatException('Referenced share images are not ready.');
    }
    setState(() => _exporting = true);
    try {
      // This snapshot preserves the GitHub-relative export paths, not a saved library.
      final folders = link.canvasDirectory.isEmpty ? const <String>[] : link.canvasDirectory.split('/');
      final snapshot = CanvasLibrary(
        currentId: 'shared',
        files: [
          for (var index = 0; index < folders.length; index++)
            CanvasFile(id: '$index', parentId: index == 0 ? null : '${index - 1}', name: folders[index]),
          CanvasFile(
            id: 'shared',
            name: link.canvasName,
            parentId: folders.isEmpty ? null : '${folders.length - 1}',
            document: document,
          ),
        ],
      );
      final tree = await encodeTransfer(snapshot, _attachments, TransferScope.currentCanvas);
      if (!mounted || _client == null) return false;
      return await widget.projectFiles.save(
        encodeTransferZip(tree),
        suggestedName: 'canvas.elseplane.zip',
        mimeType: 'application/zip',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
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
        Provider<AttachmentStore>.value(value: _attachments),
        ChangeNotifierProvider<EditorSession?>.value(value: editor),
      ],
      child: CanvasPage(
        libraryPath: [link.canvasName],
        canvasDirectory: link.canvasDirectory,
        blocked: _exporting,
        onAttachmentInvalidatorChanged: _registerInvalidator,
        onOpenLibrary: _showExplorer,
        onExportCanvas: _exportCanvas,
      ),
    );
  }
}

class _TemporaryAttachments implements AttachmentStore {
  final _bytes = <String, Uint8List>{};
  final _local = <String>{};

  bool hasResolved(String path) => _bytes.containsKey(path) || _local.contains(path);

  bool acceptRemote(String path, Uint8List bytes) {
    if (_local.contains(path)) return false;
    _bytes[path] = bytes;
    return true;
  }

  @override
  Future<void> write(String path, Uint8List bytes) async {
    validateAttachmentPath(path);
    validateAttachmentSize(bytes.length, 'Attachment exceeds 10 MiB.');
    _local.add(path);
    _bytes[path] = Uint8List.fromList(bytes);
  }

  @override
  Future<void> delete(String path) async {
    validateAttachmentPath(path);
    _local.add(path);
    _bytes.remove(path);
  }

  @override
  Future<Uint8List> read(String path) async =>
      await readIfExists(path) ?? (throw StateError('Attachment does not exist.'));

  @override
  Future<Uint8List?> readIfExists(String path) async {
    validateAttachmentPath(path);
    return _bytes[path];
  }
}
