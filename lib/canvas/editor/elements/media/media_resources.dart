// Retains media drafts, image resources, and import work.
// Used by media views while the session owns saved source and geometry.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/editor/elements/media/media_link_preview.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:pdfrx/pdfrx.dart';

// ---------- Resources ----------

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
  ImageProvider<Object>? _imageProvider;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  double? _aspectRatio;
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

  bool get hasImage => _image != null && _aspectRatio != null;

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
  Size get canvasSize => data.pdf != null
      ? Size(data.width, data.pdf!.height)
      : isLink
      ? mediaLinkCardSize(data.url, data.width)
      : hasImage
      ? Size(data.width, data.width / _aspectRatio!)
      : Size(urlPanelWidth, mediaUrlPanelCanvasHeight);

  double? get aspectRatio => data.pdf != null || isLink ? canvasSize.width / canvasSize.height : _aspectRatio;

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
    _imageProvider = _image;
    _attachmentKey = resolveAttachmentPath(canvasDirectory, path);
    _aspectRatio = ratio;
    _applyingDeviceImage = true;
    try {
      session.setMediaUrl(data.id, path);
    } finally {
      _applyingDeviceImage = false;
    }
  }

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
      notifyListeners();
    }
  }

  void _attachImage(ImageProvider<Object> image, Object identity) {
    final stream = image.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        if (!identical(_imageIdentity, identity) || !attached) return;
        final ratio = info.image.width / info.image.height;
        if (_aspectRatio == ratio && _image == image) return;
        _image = image;
        _aspectRatio = ratio;
        notifyListeners();
      },
      onError: (_, _) {
        if (!identical(_imageIdentity, identity) || !attached) return;
        _image = null;
        _aspectRatio = null;
        notifyListeners();
      },
    );
    _image = image;
    _imageProvider = image;
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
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
    final provider = _imageProvider;
    final stream = _imageStream;
    final listener = _imageListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _imageStream = null;
    _imageListener = null;
    _imageIdentity = null;
    _attachmentKey = null;
    _image = null;
    _imageProvider = null;
    _aspectRatio = null;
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
