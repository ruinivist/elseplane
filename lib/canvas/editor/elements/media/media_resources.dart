// Retains media drafts, image resources, and import work.
// Used by media views while the session owns saved source and geometry.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/editor/elements/media/media_link_preview.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:pdfrx/pdfrx.dart';

// ---------- Resources ----------

/// Block size from saved data alone. Unmeasured images use a 4:3 box.
Size mediaBlockSize(MediaElementData data) => data.pdf != null
    ? Size(data.width, data.pdf!.height)
    : isLinkMediaSource(data.url)
    ? mediaLinkCardSize(data.url, data.width)
    : isImageMediaSource(data.url)
    ? Size(data.width, data.width / (data.aspectRatio ?? 4 / 3))
    : _urlPanelSize;

const _urlPanelSize = Size(mediaUrlPanelMinimumWidth, mediaUrlPanelCanvasHeight);

/// Owns media loading state and synchronizes it with persisted element data.
/// Used by media rendering, editing, resizing, and attachment storage.
class MediaResources extends ElementResources<MediaElementData> {
  // ---------- Construction ----------

  MediaResources(
    EditorSession session,
    MediaElementData data,
    this.attachmentStore, {
    String canvasDirectory = '',
    http.Client? previewClient,
  }) : canvasDirectory = canvasDirectory,
       _injectedPreviewClient = previewClient,
       super(session, data) {
    validateAttachmentDirectory(canvasDirectory);
    controller = TextEditingController(text: data.url);
    focusNode.addListener(_commitOnFocusLost);
    _loadMedia();
  }

  final AttachmentStore attachmentStore;
  String canvasDirectory;
  final http.Client? _injectedPreviewClient;
  http.Client? _ownedPreviewClient;
  late final TextEditingController controller;
  final focusNode = FocusNode();
  final cardFocusNode = FocusNode(debugLabel: 'Media link card');
  ImageProvider<Object>? _image;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  bool _imageFailed = false;
  bool _applyingDeviceImage = false;
  Object? _imageIdentity;
  String? _attachmentKey;
  Object _previewIdentity = Object();
  bool _previewStarted = false;
  bool _previewFailed = false;
  MediaLinkMetadata? _linkMetadata;
  ImageProvider<Object>? _thumbnailImage;
  ImageStream? _thumbnailStream;
  ImageStreamListener? _thumbnailListener;
  bool _thumbnailFailed = false;

  // ---------- State and geometry ----------

  ImageProvider<Object>? get image => _image;

  /// Whether the block occupies an image box, including while its bytes load.
  bool get hasImage => isImageMediaSource(data.url) && !_imageFailed;

  bool get isLink => isLinkMediaSource(data.url);

  bool get canRotate => data.pdf != null || isLink || hasImage;

  PdfDocumentRef? pdfDocument;
  final titleController = TextEditingController();
  final titleFocusNode = FocusNode();

  @override
  late final fields = {EditorField.mediaUrl: focusNode, EditorField.title: titleFocusNode};

  MediaLinkTarget? get linkTarget => isLink ? recognizeMediaLink(data.url) : null;

  MediaLinkMetadata? get linkMetadata => _linkMetadata;

  ImageProvider<Object>? get thumbnailImage => _thumbnailImage;

  bool get thumbnailFailed => _thumbnailFailed;

  bool get linkPreviewFailed => _previewFailed;

  http.Client get _previewClient => _injectedPreviewClient ?? (_ownedPreviewClient ??= http.Client());

  double get rotation => data.rotation;

  double get urlPanelWidth =>
      hasImage || isLink ? math.max(mediaUrlPanelMinimumWidth, data.width) : mediaUrlPanelMinimumWidth;

  @override
  Offset get canvasPosition => data.position;

  @override
  Size get canvasSize => _imageFailed ? _urlPanelSize : mediaBlockSize(data);

  double? get aspectRatio => data.pdf != null || isLink || hasImage ? canvasSize.width / canvasSize.height : null;

  // ---------- Image updates ----------

  /// Applies the typed link as its own undo step.
  void commitUrl() {
    if (!attached || data.url == controller.text) return;
    session.setMediaUrl(data.id, controller.text);
    // Without an open field this is a late paste, which must not end a drag that started meanwhile.
    if (editing) session.finishOperation();
  }

  /// Starts one metadata request for a mounted card and retains its result across culling.
  void loadLinkPreview() {
    final target = linkTarget;
    if (target == null || !attached || _previewStarted) return;
    _previewStarted = true;
    final identity = _previewIdentity;
    unawaited(_fetchLinkPreview(target, identity));
  }

  void applyDeviceImage(Uint8List bytes, double ratio, String path) {
    _detachImage();
    _image = MemoryImage(bytes);
    _attachmentKey = resolveAttachmentPath(canvasDirectory, path);
    _applyingDeviceImage = true;
    try {
      importSource(path, aspectRatio: ratio);
    } finally {
      _applyingDeviceImage = false;
    }
  }

  /// Imports a picked or pasted image or PDF as its own undo step and closes the open field of this block.
  Future<void> importFile(MediaFile file, {required String canvasDirectory}) async {
    try {
      if (file.extension == 'pdf') {
        final reference = await importCanvasPdf(
          file.bytes,
          attachmentStore,
          canvasDirectory: canvasDirectory,
          isLive: () => attached,
        );
        if (reference == null || !attached) return;
        importSource(reference, pdf: newPdfView(file.name ?? ''));
        return finishEditing();
      }
      final image = await importCanvasImage(
        file.bytes,
        file.extension,
        attachmentStore,
        canvasDirectory: canvasDirectory,
        isLive: () => attached,
      );
      if (image == null || !attached) return;
      if (canvasDirectory == this.canvasDirectory) {
        applyDeviceImage(file.bytes, image.size.aspectRatio, image.reference);
      } else {
        importSource(image.reference, aspectRatio: image.size.aspectRatio);
      }
      finishEditing();
    } on Object {
      if (!attached) return;
      rethrow;
    }
  }

  /// Shows an imported file as its own undo step.
  void importSource(String path, {PdfView? pdf, double? aspectRatio}) => session.applyLoaded<MediaElementData>(
    data.id,
    (media) => media.copyWith(url: path, pdf: pdf, aspectRatio: aspectRatio),
    promote: true,
  );

  void setCanvasDirectory(String directory) {
    validateAttachmentDirectory(directory);
    if (canvasDirectory == directory) return;
    canvasDirectory = directory;
    if (isCanvasAttachmentReference(data.url)) _loadMedia(evictCurrent: true);
  }

  void invalidateAttachmentPaths(Set<String> paths) {
    final key = _attachmentKey;
    if (key != null && paths.contains(key)) _loadMedia(evictCurrent: true);
  }

  // ---------- Private helpers ----------

  void insertPastedText(String text) {
    final selection = controller.selection;
    controller.value = controller.value
        .replaced(selection, text)
        .copyWith(
          selection: TextSelection.collapsed(offset: selection.start + text.length),
          composing: TextRange.empty,
        );
  }

  @override
  void synchronizeData(MediaElementData previous, {required bool restored}) {
    if ((restored || previous.url != data.url) && controller.text != data.url) controller.text = data.url;
    if (data.pdf case final pdf?) {
      if (titleController.text != pdf.title) titleController.text = pdf.title;
    }
    if (previous.url != data.url) {
      _resetLinkPreview();
      if (!_applyingDeviceImage) _loadMedia();
    }
  }

  @override
  void fieldClosed() {
    commitUrl();
    session.finishOperation();
  }

  void _commitOnFocusLost() {
    if (!focusNode.hasFocus) commitUrl();
  }

  void _loadMedia({bool evictCurrent = false}) {
    _detachImage(evict: evictCurrent);
    final source = data.url;
    pdfDocument = null;
    if (data.pdf case final pdf?) {
      titleController.text = pdf.title;
      final path = resolveAttachmentPath(canvasDirectory, source);
      _attachmentKey = path;
      pdfDocument = PdfDocumentRefByLoader(
        (_) async => await openCanvasPdf(await attachmentStore.read(path)),
        key: PdfDocumentRefKey(path, [Object()]),
      );
      if (evictCurrent) notifyListeners();
      return;
    }
    if (!isImageMediaSource(source)) return;
    final identity = Object();
    _imageIdentity = identity;
    if (isCanvasAttachmentReference(source)) {
      final fullPath = resolveAttachmentPath(canvasDirectory, source);
      _attachmentKey = fullPath;
      unawaited(_loadAttachment(fullPath, identity));
      return;
    }
    final uri = resolveMediaUri(source);
    if (uri != null) _attachImage(NetworkImage(uri.toString()), identity);
  }

  Future<void> _loadAttachment(String path, Object load) async {
    try {
      final bytes = await attachmentStore.read(path);
      if (!identical(_imageIdentity, load) || !attached) return;
      _attachImage(MemoryImage(bytes), load);
    } on Object {
      if (!identical(_imageIdentity, load) || !attached) return;
      _imageFailed = true;
      notifyListeners();
    }
  }

  /// Shows the image and listens only until its first frame is measured.
  /// Mounted widgets drive later frames, so animations stop while culled.
  void _attachImage(ImageProvider<Object> image, Object identity) {
    final stream = image.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        final ratio = info.image.width / info.image.height;
        info.dispose();
        _stopMeasuring();
        if (!identical(_imageIdentity, identity) || !attached) return;
        // Cached frames arrive during builds and session notifications.
        scheduleMicrotask(() {
          if (identical(_imageIdentity, identity) && attached) session.setMediaAspectRatio(data.id, ratio);
        });
      },
      onError: (_, _) => failImage(image),
    );
    _image = image;
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
    notifyListeners();
  }

  /// Falls back to the URL panel, including when an evicted image cannot reload.
  void failImage(ImageProvider<Object> image) {
    if (!identical(_image, image) || !attached) return;
    _stopMeasuring();
    _image = null;
    _imageFailed = true;
    notifyListeners();
  }

  void _stopMeasuring() {
    final stream = _imageStream;
    final listener = _imageListener;
    _imageStream = null;
    _imageListener = null;
    if (stream != null && listener != null) stream.removeListener(listener);
  }

  Future<void> _fetchLinkPreview(MediaLinkTarget target, Object identity) async {
    MediaLinkMetadata? metadata;
    try {
      metadata = await MediaLinkPreviewLoader(_previewClient).load(target);
    } on Object {
      metadata = null;
    }
    if (!_isCurrentPreview(identity)) return;
    _linkMetadata = metadata;
    _previewFailed = metadata == null;
    if (metadata?.thumbnailUri case final uri?) _attachThumbnail(uri, identity);
    notifyListeners();
  }

  bool _isCurrentPreview(Object identity) => attached && identical(_previewIdentity, identity) && isLink;

  void _attachThumbnail(Uri uri, Object identity) {
    final image = NetworkImage(uri.toString());
    final stream = image.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        info.dispose();
      },
      onError: (_, _) {
        if (!_isCurrentPreview(identity)) return;
        _thumbnailFailed = true;
        notifyListeners();
      },
    );
    _thumbnailImage = image;
    _thumbnailStream = stream;
    _thumbnailListener = listener;
    stream.addListener(listener);
  }

  void _resetLinkPreview() {
    _previewIdentity = Object();
    _previewStarted = false;
    _previewFailed = false;
    _linkMetadata = null;
    _thumbnailFailed = false;
    final stream = _thumbnailStream;
    final listener = _thumbnailListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _thumbnailStream = null;
    _thumbnailListener = null;
    _thumbnailImage = null;
  }

  void _detachImage({bool evict = false}) {
    final provider = _image;
    _stopMeasuring();
    _imageIdentity = null;
    _attachmentKey = null;
    _image = null;
    _imageFailed = false;
    if (evict && provider != null) unawaited(provider.evict().then<void>((_) {}));
  }

  // ---------- Lifecycle ----------

  @override
  void detach() {
    _detachImage();
    _resetLinkPreview();
    super.detach();
  }

  @override
  void dispose() {
    _detachImage();
    _resetLinkPreview();
    controller.dispose();
    focusNode
      ..removeListener(_commitOnFocusLost)
      ..dispose();
    cardFocusNode.dispose();
    titleController.dispose();
    titleFocusNode.dispose();

    _ownedPreviewClient?.close();
    super.dispose();
  }
}
