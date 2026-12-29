// Provides media import, storage, sizing, rendering, and interaction.
// Used by the canvas media tool and persisted media elements.

import 'dart:async';
import 'dart:math' as math;

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/image_import.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/media/media_link_card.dart';
import 'package:elseplane/canvas/editor/elements/media/media_resources.dart';
import 'package:elseplane/canvas/editor/elements/media/pdf_reader.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/resize_handle.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/icon_drag.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:url_launcher/url_launcher.dart';

const _mediaTypes = XTypeGroup(
  label: 'Media',
  extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'pdf'],
  mimeTypes: ['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'application/pdf'],
  uniformTypeIdentifiers: [
    'public.png',
    'public.jpeg',
    'com.compuserve.gif',
    'org.webmproject.webp',
    'com.adobe.pdf',
  ],
);

// ---------- Creation defaults ----------

const mediaNodeDefaultWidth = 480.0;

// ---------- Media tool ----------

/// Renders a media element or its URL entry panel.
/// Used by the canvas element stack for persisted media models.
class MediaElementView extends StatefulWidget {
  const MediaElementView({
    required this.resources,
    required this.data,
    required this.selected,
    required this.active,
    required this.onMove,
    required this.onResize,
    required this.onActivate,
    required this.onActivateLink,
    required this.onDeactivate,
    this.blurEnabled = true,
    this.onControlPointerDown,
    this.onChangeEnd,
    super.key,
  });

  final MediaResources resources;
  final MediaElementData data;
  final bool selected;
  final bool active;
  final bool blurEnabled;
  final ValueChanged<Offset> onMove;
  final VoidCallback? onChangeEnd;
  final ValueChanged<Offset> onResize;
  final VoidCallback onActivate;
  final void Function(VoidCallback, {required bool fromPointer}) onActivateLink;
  final VoidCallback onDeactivate;
  final PointerDownEventListener? onControlPointerDown;

  static double inlineUrlPanelMaxHeight(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = theme.useMaterial3 ? theme.textTheme.bodyLarge : theme.textTheme.titleMedium;
    final bodyStyle = BTheme.of(context).typo.body;
    final inputStyle = baseStyle?.merge(bodyStyle) ?? bodyStyle;
    final bold = MediaQuery.boldTextOf(context) ? FontWeight.bold : null;
    final style = inputStyle.copyWith(
      fontWeight: bold,
    );
    final lineHeight = MediaQuery.maybeLineHeightScaleFactorOverrideOf(context);
    final text = TextPainter(
      text: TextSpan(style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      textHeightBehavior: DefaultTextHeightBehavior.maybeOf(context),
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true).merge(
        StrutStyle(height: lineHeight),
      ),
    );
    // RenderEditable caps its height at this line height times maxLines.
    final density = theme.inputDecorationTheme.visualDensity ?? theme.visualDensity;
    final editableHeight = text.preferredLineHeight * _MediaUrlPanel.maxLines;
    // The hint wraps independently of maxLines; measure its narrowest layout.
    text
      ..strutStyle = null
      ..text = TextSpan(
        text: _MediaUrlPanel.hint,
        style: inputStyle.merge(theme.inputDecorationTheme.hintStyle).copyWith(fontWeight: bold, height: lineHeight),
      )
      ..layout(maxWidth: 0);
    final height =
        math.max(editableHeight, text.height) + _MediaUrlPanel.padding.vertical + density.baseSizeAdjustment.dy;
    text.dispose();
    return math.max(mediaUrlPanelCanvasHeight, height.ceilToDouble());
  }

  @override
  State<MediaElementView> createState() => _MediaElementViewState();
}

class _MediaElementViewState extends State<MediaElementView> {
  // ---------- State ----------

  final _portalController = OverlayPortalController();
  ClipboardEvents? get _clipboardEvents => ClipboardEvents.instance;

  // ---------- Lifecycle and actions ----------

  @override
  void initState() {
    super.initState();
    _clipboardEvents?.registerPasteEventListener(_onWebPaste);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _portalController.show();
      widget.resources.loadLinkPreview();
    });
  }

  @override
  void didUpdateWidget(covariant MediaElementView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.url != widget.data.url) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.resources.loadLinkPreview();
      });
    }
  }

  @override
  void dispose() {
    _clipboardEvents?.unregisterPasteEventListener(_onWebPaste);
    super.dispose();
  }

  void _onWebPaste(ClipboardReadEvent event) {
    if (!widget.resources.focusNode.hasFocus) return;
    unawaited(_paste(event.getClipboardReader()));
  }

  Future<void> _paste(Future<ClipboardReader> readerFuture) async {
    try {
      await widget.resources.paste(readerFuture);
    } on Object {
      if (!mounted) return;
      context.read<NotificationController>().showError('Could not paste image');
    }
  }

  void _pasteFromClipboard() {
    final clipboard = SystemClipboard.instance;
    if (clipboard != null) unawaited(_paste(clipboard.read()));
  }

  Future<void> _openLink() async {
    final uri = resolveMediaUri(widget.resources.data.url);
    try {
      if (uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // The same feedback covers unavailable and failed platform launchers.
    }
    if (!mounted) return;
    context.read<NotificationController>().showError('Could not open link');
  }

  Future<void> _pickFile() async {
    final model = widget.resources;
    final canvasDirectory = model.canvasDirectory;
    widget.onActivate();
    try {
      final file = await openFile(acceptedTypeGroups: const [_mediaTypes]);
      if (file == null || !model.attached) return;
      final separator = file.name.lastIndexOf('.');
      if (separator < 0) throw const FormatException('Missing file type');
      final length = await file.length();
      if (!model.attached) return;
      validateAttachmentSize(length, 'File exceeds 10 MiB');
      final bytes = await file.readAsBytes();
      if (!model.attached) return;
      final extension = file.name.substring(separator + 1).toLowerCase();
      if (extension == 'pdf') {
        final reference = await importCanvasPdf(
          bytes,
          model.attachmentStore,
          canvasDirectory: canvasDirectory,
          isLive: () => model.attached,
        );
        if (reference != null && model.attached) {
          model.session.setMediaUrl(model.data.id, reference, pdf: newPdfView(file.name));
          model.session.finishOperation();
        }
        return;
      }
      await model.setDeviceImage(
        bytes,
        extension,
        canvasDirectory: canvasDirectory,
      );
    } on FormatException catch (error) {
      if (!mounted || !model.attached) return;
      final message = switch (error.message) {
        'File exceeds 10 MiB' ||
        'PDF exceeds 10 MiB' ||
        'Image exceeds 10 MiB' ||
        'Invalid or encrypted PDF' => error.message,
        _ => 'Could not open media',
      };
      context.read<NotificationController>().showError(message);
    } on Object {
      if (!mounted || !model.attached) return;
      context.read<NotificationController>().showError('Could not open media');
    }
  }

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.resources,
      builder: (context, _) {
        final model = widget.resources;
        final showUrlPanel = model.hasImage || model.isLink;
        return Semantics(
          container: true,
          explicitChildNodes: model.isLink,
          image: model.hasImage,
          selected: widget.selected,
          label: model.isLink
              ? 'Link card'
              : model.hasImage
              ? 'Image media'
              : model.data.pdf != null
              ? 'PDF'
              : 'Media',
          child: OverlayPortal.overlayChildLayoutBuilder(
            controller: _portalController,
            overlayChildBuilder: (context, layout) {
              final panelWidth = model.urlPanelWidth;
              return Positioned(
                left: 0,
                top: 0,
                child: Transform(
                  transform: layout.childPaintTransform,
                  alignment: Alignment.topLeft,
                  child: Transform.translate(
                    offset: Offset(
                      (layout.childSize.width - panelWidth) / 2,
                      layout.childSize.height + 8,
                    ),
                    child: SizedBox(
                      width: panelWidth,
                      child: IgnorePointer(
                        ignoring: !widget.active || !showUrlPanel,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          reverseDuration: const Duration(milliseconds: 180),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeOutCubic,
                          transitionBuilder: _mediaScaleTransition,
                          child: widget.active && showUrlPanel
                              ? TapRegion(
                                  groupId: model,
                                  child: Listener(
                                    onPointerDown: widget.onControlPointerDown,
                                    child: _MediaUrlPanel(
                                      resources: model,
                                      selected: widget.selected,
                                      active: widget.active,
                                      onActivate: widget.onActivate,
                                      onOpenLink: _openLink,
                                      onPickFile: _pickFile,
                                      onPaste: _pasteFromClipboard,
                                    ),
                                  ),
                                )
                              : const SizedBox(
                                  key: ValueKey('media-url-panel-hidden'),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
            child: showUrlPanel || model.data.pdf != null
                ? TapRegion(
                    groupId: model,
                    onTapOutside: (_) => widget.onDeactivate(),
                    child: _MediaBody(
                      resources: model,
                      selected: widget.selected,
                      active: widget.active,
                      blurEnabled: widget.blurEnabled,
                      onActivate: widget.onActivate,
                      onActivateLink: widget.onActivateLink,
                      onOpenLink: _openLink,
                      onMove: widget.onMove,
                      onChangeEnd: widget.onChangeEnd,
                      onResize: widget.onResize,
                      onControlPointerDown: widget.onControlPointerDown,
                    ),
                  )
                : _MediaUrlPanel(
                    resources: model,
                    selected: widget.selected,
                    active: widget.active,
                    blurEnabled: widget.blurEnabled,
                    onActivate: widget.onActivate,
                    onOpenLink: _openLink,
                    onMove: widget.onMove,
                    onChangeEnd: widget.onChangeEnd,
                    onPickFile: _pickFile,
                    onPaste: _pasteFromClipboard,
                    onControlPointerDown: widget.onControlPointerDown,
                  ),
          ),
        );
      },
    );
  }
}

class _MediaBody extends StatefulWidget {
  const _MediaBody({
    required this.resources,
    required this.selected,
    required this.active,
    required this.blurEnabled,
    required this.onActivate,
    required this.onActivateLink,
    required this.onOpenLink,
    required this.onMove,
    required this.onResize,
    this.onChangeEnd,
    this.onControlPointerDown,
  });

  final MediaResources resources;
  final bool selected;
  final bool active;
  final bool blurEnabled;
  final VoidCallback onActivate;
  final void Function(VoidCallback, {required bool fromPointer}) onActivateLink;
  final VoidCallback onOpenLink;
  final ValueChanged<Offset> onMove;
  final VoidCallback? onChangeEnd;
  final PointerDownEventListener? onControlPointerDown;
  final ValueChanged<Offset> onResize;

  @override
  State<_MediaBody> createState() => _MediaBodyState();
}

class _MediaBodyState extends State<_MediaBody> {
  Offset? _dragPosition;
  String? _tapSource;

  void _activateBody() {
    final model = widget.resources;
    if (!model.isLink) {
      widget.onActivate();
      return;
    }
    final source = _tapSource;
    _tapSource = null;
    if (source != model.data.url) return;
    _activateLink(fromPointer: true);
  }

  void _activateLink({bool fromPointer = false}) {
    final wasActive = widget.resources.active;
    widget.onActivateLink(() {
      if (wasActive) widget.onOpenLink();
    }, fromPointer: fromPointer);
  }

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    final model = widget.resources;
    final pdf = model.data.pdf;
    final content = pdf != null
        ? ClipRRect(
            borderRadius: theme.geo.radiusMedium,
            child: PdfReader(
              key: ObjectKey(model.pdfDocument),
              resources: model,
              active: widget.active,
              onControlPointerDown: widget.onControlPointerDown,
            ),
          )
        : model.hasImage
        ? Positioned.fill(
            child: ClipRRect(
              borderRadius: theme.geo.radiusSmall,
              clipBehavior: Clip.antiAliasWithSaveLayer,
              child: Image(
                key: const ValueKey('media-image'),
                image: model.image!,
                fit: BoxFit.cover,
              ),
            ),
          )
        : MouseRegion(
            key: const ValueKey('media-link-body-cursor'),
            cursor: model.active ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: MediaLinkCard(
              url: model.data.url,
              width: model.data.width,
              target: model.linkTarget,
              metadata: model.linkMetadata,
              thumbnail: model.thumbnailImage,
              thumbnailFailed: model.thumbnailFailed,
              selected: widget.selected,
              blurEnabled: widget.blurEnabled,
            ),
          );
    Widget gestures(Widget child, {VoidCallback? onTap}) => Listener(
      onPointerDown: (_) => _tapSource = model.isLink ? model.data.url : null,
      child: CanvasBodyGesture(
        excludeSemanticTap: model.isLink,
        onTap: onTap ?? _activateBody,
        onTapCancel: () => _tapSource = null,
        onPanStart: (details) => _dragPosition = details.globalPosition,
        onPanUpdate: (details) {
          final position = details.globalPosition;
          widget.onMove(position - _dragPosition!);
          _dragPosition = position;
        },
        onPanEnd: (_) {
          _dragPosition = null;
          widget.onChangeEnd?.call();
        },
        onPanCancel: () => _dragPosition = null,
        child: child,
      ),
    );
    Widget body = SizedBox.fromSize(
      size: model.canvasSize,
      child: gestures(
        Stack(
          fit: StackFit.expand,
          children: [
            content,
            if (pdf != null || (model.hasImage && widget.selected))
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: pdf != null ? theme.geo.radiusMedium : theme.geo.radiusSmall,
                      border: Border.all(
                        color: widget.selected ? colors.accent : colors.borderSubtle,
                        width: widget.selected ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !widget.active || widget.resources.locked,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  reverseDuration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: _mediaScaleTransition(child, animation, Alignment.bottomRight),
                  ),
                  child: widget.active && !widget.resources.locked
                      ? ResizeHandle(
                          key: const ValueKey('media-resize-handle'),
                          semanticLabel: 'Resize media',
                          onPointerDown: widget.onControlPointerDown,
                          showCornerSurface: true,
                          gestures: canvasDragGestures(
                            context,
                            (_) => CallbackDrag(widget.onResize, onEnd: widget.onChangeEnd),
                          ),
                        )
                      : const SizedBox(key: ValueKey('media-resize-handle-hidden')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (model.isLink) {
      final title = model.linkMetadata?.title ?? resolveMediaUri(model.data.url)?.host ?? 'Link card';
      body = Focus(
        key: const ValueKey('media-link-card-focus'),
        focusNode: model.cardFocusNode,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.space)) {
            _activateLink();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          button: true,
          selected: widget.selected,
          label: 'Link card: $title',
          onTap: _activateLink,
          child: body,
        ),
      );
    }
    if (pdf != null) {
      final editing = widget.active && !model.locked;
      final title = BlockTitleTab(
        kind: 'pdf',
        controller: model.titleController,
        focusNode: model.titleFocusNode,
        size: model.canvasSize,
        glass: theme.surfaceStyle == SurfaceStyle.glass,
        color: widget.selected ? colors.accentSoft : colors.surface,
        border: widget.selected ? BorderSide(color: colors.accent, width: 2) : BorderSide(color: colors.borderSubtle),
        selected: widget.selected,
        editing: editing,
        onChanged: (text) => model.session.setPdfTitle(model.data.id, text),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: elementTitleHeight,
            child: BlockTitleBlur(
              enabled: widget.blurEnabled,
              child: editing
                  ? CanvasFieldRegion(field: EditorField.title, child: title)
                  : pdf.title.trim().isEmpty
                  ? const SizedBox.shrink()
                  : gestures(
                      title,
                      onTap: () {
                        widget.onActivate();
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && model.active && !model.locked) model.titleFocusNode.requestFocus();
                        });
                      },
                    ),
            ),
          ),
          body,
        ],
      );
    }
    return body;
  }
}

// Renders media URL entry, file selection, and panel dragging.
// Used internally by the media tool before and after image loading.

// ---------- URL panel ----------

class _MediaUrlPanel extends StatefulWidget {
  const _MediaUrlPanel({
    required this.resources,
    required this.selected,
    required this.active,
    required this.onActivate,
    required this.onOpenLink,
    required this.onPickFile,
    required this.onPaste,
    this.blurEnabled = true,
    this.onMove,
    this.onChangeEnd,
    this.onControlPointerDown,
  });

  static const maxLines = 3;
  static const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
  static const hint = 'Paste link';

  final MediaResources resources;
  final bool selected;
  final bool active;
  final bool blurEnabled;
  final VoidCallback onActivate;
  final VoidCallback onOpenLink;
  final VoidCallback onPickFile;
  final VoidCallback onPaste;
  final ValueChanged<Offset>? onMove;
  final VoidCallback? onChangeEnd;
  final PointerDownEventListener? onControlPointerDown;

  @override
  State<_MediaUrlPanel> createState() => _MediaUrlPanelState();
}

class _MediaUrlPanelState extends State<_MediaUrlPanel> {
  Offset? _dragPosition;

  void _edit() {
    widget.onActivate();
    // The inactive field must rebuild before it can accept focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.resources.active) widget.resources.focusNode.requestFocus();
    });
  }

  void _finishDrag() {
    if (_dragPosition == null) return;
    _dragPosition = null;
    widget.onChangeEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    final compact = widget.onMove == null || MediaQuery.textScalerOf(context).scale(theme.typo.body.fontSize!) > 24;
    final panel = SizedBox(
      key: const ValueKey('media-url-panel'),
      width: widget.resources.urlPanelWidth,
      child: Surface(
        selected: widget.selected,
        blurEnabled: widget.blurEnabled,
        raised: false,
        child: Stack(
          children: [
            Row(
              children: [
                if (!compact)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text('Media', style: theme.typo.body.copyWith(color: colors.textHeading)),
                  ),
                // The buttons keep the draft too, so a press on one does not apply it and swap the panel away.
                Expanded(
                  child: CanvasFieldRegion(
                    field: EditorField.mediaUrl,
                    control: widget.onMove == null,
                    child: Row(
                      children: [
                        Expanded(
                          child: IgnorePointer(
                            ignoring: !widget.active,
                            child: Actions(
                              actions: {
                                PasteTextIntent: CallbackAction<PasteTextIntent>(
                                  onInvoke: (_) {
                                    widget.onPaste();
                                    return null;
                                  },
                                ),
                              },
                              child: TextField(
                                key: const ValueKey('media-url-field'),
                                groupId: widget.resources,
                                contextMenuBuilder: null,
                                controller: widget.resources.controller,
                                focusNode: widget.resources.focusNode,
                                readOnly: !widget.active,
                                canRequestFocus: widget.active,
                                onTap: widget.onActivate,
                                onTapOutside: (_) {
                                  widget.resources.commitUrl();
                                  widget.resources.focusNode.unfocus();
                                },
                                onSubmitted: (_) {
                                  widget.resources.commitUrl();
                                },
                                minLines: 1,
                                maxLines: _MediaUrlPanel.maxLines,
                                keyboardType: TextInputType.url,
                                textInputAction: TextInputAction.done,
                                cursorColor: colors.accent,
                                style: theme.typo.body.copyWith(color: colors.textPrimary),
                                decoration: const InputDecoration(
                                  hintText: _MediaUrlPanel.hint,
                                  border: InputBorder.none,
                                  contentPadding: _MediaUrlPanel.padding,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.active && widget.resources.isLink)
                          TextFieldTapRegion(
                            groupId: widget.resources,
                            child: IconButton(
                              key: const ValueKey('media-open-link'),
                              tooltip: 'Open link',
                              onPressed: widget.onOpenLink,
                              icon: const Icon(Icons.open_in_new, size: 20),
                            ),
                          ),
                        TextFieldTapRegion(
                          groupId: widget.resources,
                          child: Tooltip(
                            message: 'Choose file or drop here',
                            child: compact
                                ? IconButton(
                                    key: const ValueKey('media-device-picker'),
                                    onPressed: widget.onPickFile,
                                    icon: const Icon(LucideIcons.upload, size: 18),
                                  )
                                : TextButton.icon(
                                    key: const ValueKey('media-device-picker'),
                                    onPressed: widget.onPickFile,
                                    icon: const Icon(LucideIcons.upload, size: 18),
                                    label: const Text('Choose file'),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (widget.active && !widget.resources.locked && widget.onMove != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 8,
                child: Listener(
                  onPointerDown: widget.onControlPointerDown,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: RawGestureDetector(
                      key: const ValueKey('media-panel-drag-strip'),
                      behavior: HitTestBehavior.opaque,
                      gestures: canvasDragGestures(
                        context,
                        (_) => CallbackDrag(widget.onMove!, onEnd: widget.onChangeEnd),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (widget.active || widget.onMove == null) return panel;
    return CanvasBodyGesture(
      onTap: _edit,
      onPanStart: (details) => _dragPosition = details.globalPosition,
      onPanUpdate: (details) {
        final position = details.globalPosition;
        widget.onMove!(position - _dragPosition!);
        _dragPosition = position;
      },
      onPanEnd: (_) => _finishDrag(),
      onPanCancel: () => _dragPosition = null,
      child: panel,
    );
  }
}

// Provides shared media transitions, drag handling, and image decoding.
// Used by the media tool, image surface, URL panel, and media resources.

// ---------- Transitions ----------

Widget _mediaScaleTransition(
  Widget child,
  Animation<double> animation, [
  Alignment alignment = Alignment.topCenter,
]) => ScaleTransition(
  scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
  alignment: alignment,
  child: child,
);

// ---------- Clipboard and device edits ----------

extension MediaClipboardEdits on MediaResources {
  Future<void> paste(Future<ClipboardReader> readerFuture) async {
    final canvasDirectory = this.canvasDirectory;
    try {
      final reader = await readerFuture;
      if (!attached) return;
      final clipboard = await readCanvasClipboard(reader);
      if (!attached) return;
      if (clipboard.image case final image?) {
        await setDeviceImage(image.bytes, image.extension, canvasDirectory: canvasDirectory);
      } else if (clipboard.text case final text?) {
        insertPastedText(text);
        if (!focusNode.hasFocus) commitUrl();
      }
    } on Object {
      if (!attached) return;
      rethrow;
    }
  }

  Future<void> setDeviceImage(
    Uint8List bytes,
    String extension, {
    required String canvasDirectory,
  }) async {
    try {
      final image = await importCanvasImage(
        bytes,
        extension,
        attachmentStore,
        canvasDirectory: canvasDirectory,
        isLive: () => attached,
      );
      if (image == null || !attached) return;
      final reference = image.reference;
      if (canvasDirectory == this.canvasDirectory) {
        applyDeviceImage(bytes, image.size.aspectRatio, reference);
      } else {
        session.setMediaUrl(data.id, reference);
      }
    } on Object {
      if (!attached) return;
      rethrow;
    }
  }
}
