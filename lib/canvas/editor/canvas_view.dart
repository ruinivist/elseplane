// Projects editor snapshots into the grid and retains element rendering resources.
// Used by CanvasPage beneath page chrome and application dialogs.

import 'dart:async';
import 'dart:math' as math;

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_actions.dart';
import 'package:elseplane/canvas/editor/canvas_background.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/canvas_draft_layers.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/canvas_input_viewport.dart';
import 'package:elseplane/canvas/editor/canvas_search_client.dart';
import 'package:elseplane/canvas/editor/canvas_shortcuts.dart';
import 'package:elseplane/canvas/editor/code_fence.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/editor/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/editor/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/frame/frame_element_view.dart';
import 'package:elseplane/canvas/editor/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/editor/elements/media/media_link_preview.dart';
import 'package:elseplane/canvas/editor/elements/media/media_resources.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_element_view.dart';
import 'package:elseplane/canvas/editor/elements/pen/pen_resources.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_element_view.dart';
import 'package:elseplane/canvas/editor/elements/shape/shape_tool_settings.dart';
import 'package:elseplane/canvas/editor/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/editor/glass_backdrop_bounds.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_find_dialog.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_outline_panel.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/element_transform_controls.dart';
import 'package:elseplane/canvas/editor/widgets/zoom_control.dart';
import 'package:elseplane/canvas/geometry/arrow_anchor_geometry.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:elseplane/canvas/geometry/pen_geometry.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/canvas/geometry/transforms.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/preset_colors.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/context_menu.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart' show DropOperation, DropRegion, PerformDropEvent;
import 'package:uuid/uuid.dart';

typedef _ElementRenderState = ({
  CanvasElementData data,
  bool selected,
  bool locked,
  bool candidate,
  bool active,
  EditorField? editing,
  ArrowGeometry? arrowGeometry,
  bool blurEnabled,
});

/// The open context menu's targets and where it was opened.
@immutable
class _ObjectMenu {
  const _ObjectMenu({
    required this.targetIds,
    required this.position,
    required this.viewport,
    required this.arrangeOnly,
  });

  final List<String> targetIds;
  final Offset position;
  final CanvasViewport viewport;
  final bool arrangeOnly;
}

/// The active element painted above the others. Frames stay below their members.
String? _foregroundIdOf(EditorSession session) => switch (session.activeId) {
  final id? when session.element(id) is! FrameElementData => id,
  _ => null,
};

// ---------- Canvas workspace ----------

/// Projects the editor session into the canvas, tools, and workspace controls.
/// Used as the application's primary interactive workspace.
class CanvasView extends StatefulWidget {
  // ---------- Construction ----------

  const CanvasView({
    required this.session,
    required this.chrome,
    required this.onOpenLibrary,
    this.onViewportChanged,
    this.onOpenFind,
    this.canvasDirectory = '',
    this.onAttachmentInvalidatorChanged,
    this.blocked = false,
    this.libraryOpen = false,
    this.readClipboard,
    this.writeClipboardText,
    super.key,
  });
  final EditorSession session;
  final ValueChanged<CanvasViewport>? onViewportChanged;

  /// Floating controls, placed below the provided [CanvasInput] and [CanvasActions].
  final Widget chrome;
  final Future<void> Function(CanvasInput) onOpenLibrary;
  final Future<CanvasFindChoice?> Function(CanvasSearchClient, List<CanvasFindRow> Function(CanvasSearchResults))?
  onOpenFind;
  final String canvasDirectory;
  final void Function(void Function(Set<String>)?)? onAttachmentInvalidatorChanged;
  final bool blocked;
  final bool libraryOpen;
  final Future<CanvasClipboardSnapshot> Function()? readClipboard;
  final Future<void> Function(String)? writeClipboardText;

  @override
  State<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends State<CanvasView> implements CanvasInputViewport, CanvasActions {
  // ---------- Constants ----------

  final _canvasController = LazyCanvasController(
    minScale: canvasMinScale,
    maxScale: canvasMaxScale,
    buildExtentMultiplier: 3.4,
    useIdsFromArgs: true,
  );
  EditorSession get _session => widget.session;
  CanvasBackgroundKind get _canvasBackgroundKind => _session.document.background;
  AttachmentStore get _attachmentStore => context.read<AttachmentStore>();
  final _elements = <CanvasElementData>[];
  CanvasDocument? _projectedDocument;
  late CanvasSearchClient _search;
  bool _findOpen = false;
  final _dropHovering = ValueNotifier<bool>(false);
  int _jumpGeneration = 0;
  ({String id, int generation})? _activeJump;
  final MenuController _contextMenuController = MenuController();
  final GlobalKey _contextMenuKey = GlobalKey();
  final Object _contextMenuTapRegionGroup = Object();
  final _contextMenuFocusNode = FocusNode(debugLabel: 'Canvas context menu');
  final _canvasFocus = FocusNode(debugLabel: 'Canvas', skipTraversal: true);
  final _objectMenu = ValueNotifier<_ObjectMenu?>(null);
  List<CanvasElementData> get _contextMenuTargets => [
    for (final id in _objectMenu.value?.targetIds ?? const <String>[]) ?_session.element(id),
  ];
  late CanvasViewport _inputViewport;
  final _geometryListeners = <String, VoidCallback>{};
  final _resources = <String, ElementResources>{};
  final ValueNotifier<double> _frameScale = ValueNotifier(1);
  final _renderStates = <String, ValueNotifier<_ElementRenderState?>>{};
  late final void Function(Set<String>) _attachmentInvalidator = _invalidateAttachments;
  void Function(void Function(Set<String>)?)? _registeredInvalidatorCallback;
  final _declaredSizes = <String, Size>{};
  final _laidOutTextIds = <String>{};
  final _arrowGeometries = <String, ArrowGeometry>{};
  final ValueNotifier<int> _arrowLayout = ValueNotifier(0);
  bool _arrowLayoutSyncPending = false;
  bool _backdropSyncPending = false;
  ({String id, Object press, bool start, Offset screenPointer, Offset grabOffset})? _arrowEndpointDraft;
  ArrowSnap? _arrowEndpointSnap;
  final _backdropFootprints = <String, GlassBackdropFootprint>{};
  Set<String> _clearGlassBackdrops = const {};
  late double _glassHaloOutset;
  late bool _mediaUsesGlass;
  late double _inlineUrlPanelMaxHeight;
  String? _backdropActiveId;
  CanvasElementData? get _activeElement => _elements.where((a) => a.id == _session.activeId).firstOrNull;
  final ValueNotifier<String?> _controlsAnchorId = ValueNotifier(null);
  final _selectionKeys = <Object, GlobalKey>{};
  final GlobalKey _controlsPortalKey = GlobalKey();
  late CanvasInput _input;
  final _targets = <String, CanvasInputTarget>{};
  CanvasInputTarget _target(CanvasElementData value) {
    final target = _targets[value.id];
    if (target != null && target.attached) return target;
    return _targets[value.id] = _input.elementEntry(value.id);
  }

  ValueNotifier<bool> get _selectionModifierPressed => _input.modifierPressed;
  ValueNotifier<Offset?> get _canvasPointerPosition => _input.pointerPosition;
  bool get _canvasInputBlocked => _input.blocked;
  @override
  bool get outlineBlocked =>
      !mounted || _canvasInputBlocked || _filePickerOpen || _findOpen || ModalRoute.of(context)?.isCurrent == false;
  bool get _documentLoaded => _session.isLive && !widget.blocked;
  bool get _filePickerOpen => widget.libraryOpen;

  ClipboardEvents? _clipboardEvents;
  late CanvasClipboard _clipboard;
  late CanvasShortcuts _shortcuts;

  // ---------- Lifecycle ----------

  @override
  void initState() {
    super.initState();
    _restoreViewport();
    _canvasController.addListener(_scheduleArrowLayoutSync);
    _attachSession();
  }

  CanvasViewport get _viewport => (offset: _canvasController.offset, scale: _canvasController.scale);

  void _restoreViewport() {
    final target = _session.document.viewport;
    final controller = _canvasController..stopAnimation();
    if (target.offset != controller.offset) {
      // Move through the origin at 1x so a distant old offset cannot round off the new one.
      if (controller.scale != 1) controller.updateScalebyDelta(1 - controller.scale, focalPoint: Offset.zero);
      if (controller.offset != Offset.zero) controller.scrollBy(-controller.offset);
      if (target.offset != Offset.zero) controller.scrollBy(target.offset);
    }
    if (target.scale != controller.scale) {
      controller.updateScalebyDelta(target.scale - controller.scale, focalPoint: Offset.zero);
    }
    _inputViewport = _viewport;
    _frameScale.value = scale;
    controller.addListener(_viewportChanged);
  }

  void _attachSession() {
    final search = _search = CanvasSearchClient(_session);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(search, _search)) search.start();
    });
    _input = CanvasInput(
      session: _session,
      viewport: this,
      enabled: () => _documentLoaded,
      panSlop: (kind) => computePanSlop(kind, MediaQuery.maybeGestureSettingsOf(context)),
      onCloseMenu: _closeContextMenu,
      onOpenMenu: (id, position) => _openCanvasContextMenu(_element(id), position),
      onEndEditing: _clearElementEditing,
      onEndShapeEditing: _clearShapeTextEditing,
      onFocusElement: _focusElement,
      onPlace: (position) => switch (_session.tool) {
        CanvasTool.text => _addTextBlock(position),
        CanvasTool.code => _addCodeBlock(position),
        CanvasTool.media => _addMedia(position),
        _ => null,
      },
      onAddText: (position) => _addTextBlock(position, background: BlockBackgroundKind.transparent),
      isFocusedEditorAt: _isFocusedEditorAt,
      onStroke: _addStroke,
      onArrow: _addArrow,
      onShape: _addShape,
      onFrame: _createFrame,
      headerHit: (id, global) {
        final f = _session.element(id);
        return f is FrameElementData &&
            frameLayout(
              context,
              f,
              _resources[id]! as FrameEditorResources,
              scale,
            ).tab.contains(screenToCanvas(globalToScreen(global)));
      },
      onDrop: (ids) => _session.applyDrop(_drops(ids)),
      snapArrow: _snapArrow,
      resolveArrowAnchor: _resolveArrowAnchor,
      resolveArrow: _resolveArrow,
      removeElements: _removeIds,
    )..addListener(_inputChanged);
    _session.addListener(_sessionChanged);
    _canvasController
      ..rawPointerDownListener = _input.pointerDown
      ..rawPointerMoveListener = _input.pointerMove
      ..rawPointerUpListener = _input.pointerUp
      ..rawPointerCancelListener = _input.pointerCancel;
    _clipboard = CanvasClipboard(
      session: _session,
      attachments: _attachmentStore,
      enabled: () => mounted && _documentLoaded && ModalRoute.of(context)?.isCurrent != false,
      menuOpen: () => _contextMenuController.isOpen,
      editing: () => _editingElement,
      pointerPosition: () => _canvasPointerPosition.value,
      scale: () => _canvasController.scale,
      screenToCanvas: _screenToCanvas,
      viewportSize: () => _canvasController.canvasSize,
      boundsOf: (value) => elementBounds(
        value,
        codeTitleHeight: elementTitleHeight,
        mediaSize: value is MediaElementData && isLinkMediaSource(value.url)
            ? mediaLinkCardSize(value.url, value.width)
            : const Size(mediaUrlPanelMinimumWidth, mediaUrlPanelCanvasHeight),
      ),
      resolveArrow: _resolveArrow,
      removeElements: _removeIds,
      mediaWidth: mediaNodeDefaultWidth,
      clearEditing: () {
        _clearTextEditing();
        _setActiveElement(null);
      },
      onError: _showCanvasError,
      canvasDirectory: widget.canvasDirectory,
      invalidateAttachments: _invalidateAttachments,
      readClipboard: widget.readClipboard,
      writeClipboardText: widget.writeClipboardText,
    );
    _shortcuts = CanvasShortcuts(
      input: _input,
      fieldForFocus: _fieldForFocus,
      keepsEditorOpen: (context) {
        final options = context.findAncestorWidgetOfExactType<ShapeLabelSettings>();
        return switch (_session.editing) {
          (:final id, field: EditorField.shapeText) when options != null => identical(
            _session.elementLifetime(id),
            options.lifetime,
          ),
          _ => false,
        };
      },
      macOS: () => Theme.of(context).platform == TargetPlatform.macOS,
      enabled: () => _documentLoaded,
      blocked: () => widget.libraryOpen,
      currentRoute: () => ModalRoute.of(context)?.isCurrent != false,
      editing: () => _editingElement,
      menuOpen: () => _contextMenuController.isOpen,
      foreignMenuOpen: () {
        final focus = FocusManager.instance.primaryFocus?.context;
        return focus != null && MenuController.maybeOf(focus)?.isOpen == true;
      },
      nativeClipboard: () => _clipboardEvents != null,
      openLibrary: () => widget.onOpenLibrary(_input),
      openFind: _openFind,
      arrange: ({required forward, required toEnd}) {
        final targets = _arrangeTargets;
        if (!_contextMenuController.isOpen) {
          if (_selectedInStackingOrder.isEmpty) _setSelection(targets.toSet());
          _clearElementEditing();
        }
        _arrange(
          forward
              ? (toEnd ? CanvasArrange.front : CanvasArrange.forward)
              : (toEnd ? CanvasArrange.back : CanvasArrange.backward),
          targets,
        );
      },
      copy: ({required cut}) {
        final targets = _contextMenuController.isOpen ? _contextMenuTargets : null;
        if (targets != null) _closeContextMenu();
        if (_canCopyDirectly) unawaited(_copySelection(null, cut: cut, targets: targets));
      },
      paste: () {
        final position = _objectMenu.value?.position;
        _closeContextMenu();
        if (_canPasteDirectly) unawaited(_pasteSelection(null, position: position));
      },
      delete: () {
        final selected = _selectedInStackingOrder;
        final targets = _contextMenuController.isOpen
            ? _contextMenuTargets
            : selected.isNotEmpty
            ? selected
            : [?_activeElement];
        _closeContextMenu();
        _removeElements(targets);
      },
      closeMenu: _closeContextMenu,
      escape: () {
        if (_session.editing?.field == EditorField.frameName) {
          _session.editField(null);
          _canvasFocus.requestFocus();
          return;
        }
        if (CanvasOutlinePanel.hasPanelFocus) return;
        if (_editingElement || _activeElement != null) {
          _clearElementEditing();
        } else {
          _input.toggleTool(_session.tool);
        }
        _clearSelection();
      },
      selectAll: _selectAll,
      wrap: () => _command(_wrap),
      ungroup: () => _command(_session.ungroup),
      toggleLock: () => _command(_session.toggleLock),
    );
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    FocusManager.instance.addEarlyKeyEventHandler(_handleFindKey);
    FocusManager.instance.addListener(_shortcuts.focusChanged);
    _clipboardEvents = widget.readClipboard == null && widget.writeClipboardText == null
        ? ClipboardEvents.instance
        : null;
    _clipboardEvents
      ?..registerCopyEventListener(_handleWebCopy)
      ..registerCutEventListener(_handleWebCut)
      ..registerPasteEventListener(_handleWebPaste);
    _updateInvalidatorRegistration();
  }

  CanvasElementData? _element(String? id) => _elements.where((a) => a.id == id).firstOrNull;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent == false) _dropHovering.value = false;
    final theme = BTheme.of(context);
    final shadow = theme.geo.glassShadow;
    _glassHaloOutset = shadow.offset.distance + shadow.spreadRadius.abs() + 3 * shadow.blurSigma;
    _mediaUsesGlass = theme.surfaceStyle == SurfaceStyle.glass;
    _inlineUrlPanelMaxHeight = MediaElementView.inlineUrlPanelMaxHeight(context);
    if (_projectedDocument == null) {
      _sessionChanged();
    } else {
      _updateBackdropFootprints();
      _publishElementRenderStates();
    }
    _canvasController.background = _canvasBackgroundKind.build(theme.colors);
  }

  @override
  void didUpdateWidget(CanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_documentLoaded || _filePickerOpen) _dropHovering.value = false;
    final sessionChanged = !identical(oldWidget.session, widget.session);
    if (sessionChanged) {
      _canvasController.removeListener(_viewportChanged);
      _detachSession(oldWidget.session);
      _restoreViewport();
      _attachSession();
      _sessionChanged();
    } else if (!oldWidget.blocked && widget.blocked) {
      _canvasController.stopAnimation();
      _interruptAfterFrame();
    }
    if (identical(oldWidget.session, widget.session) && oldWidget.canvasDirectory != widget.canvasDirectory) {
      _updateCanvasDirectory(widget.canvasDirectory);
    }
    if (identical(oldWidget.session, widget.session) &&
        oldWidget.onAttachmentInvalidatorChanged != widget.onAttachmentInvalidatorChanged) {
      _updateInvalidatorRegistration();
    }
  }

  /// Ends the current gesture once the page is blocked, even if it is unblocked within the same frame.
  /// Ending it changes the session, which must not notify the widgets above during their build.
  void _interruptAfterFrame() {
    final input = _input;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(input, _input)) input.interrupt();
    });
  }

  void _updateCanvasDirectory(String directory) {
    validateAttachmentDirectory(directory);
    _clipboard.canvasDirectory = directory;
    for (final resource in _resources.values) {
      switch (resource) {
        case final TextEditorResources text:
          text.setCanvasDirectory(directory);
        case final MediaResources media:
          media.setCanvasDirectory(directory);
        default:
          break;
      }
    }
    _updateArrowPresentation(refreshBackdrops: true);
  }

  void _updateInvalidatorRegistration() {
    final callback = widget.onAttachmentInvalidatorChanged;
    if (identical(callback, _registeredInvalidatorCallback)) return;
    _registeredInvalidatorCallback?.call(null);
    _registeredInvalidatorCallback = callback;
    callback?.call(_attachmentInvalidator);
  }

  void _invalidateAttachments(Set<String> paths) {
    if (!mounted || paths.isEmpty) return;
    for (final resource in _resources.values) {
      switch (resource) {
        case final TextEditorResources text:
          text.images.invalidateAttachmentPaths(paths);
        case final MediaResources media:
          media.invalidateAttachmentPaths(paths);
        default:
          break;
      }
    }
    _updateArrowPresentation(refreshBackdrops: true);
  }

  void _detachSession(EditorSession session) {
    _dropHovering.value = false;
    _interruptJump();
    _search.dispose();
    _registeredInvalidatorCallback?.call(null);
    _registeredInvalidatorCallback = null;
    session.removeListener(_sessionChanged);
    FocusManager.instance.removeListener(_shortcuts.focusChanged);
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    FocusManager.instance.removeEarlyKeyEventHandler(_handleFindKey);
    _closeContextMenu();
    _clipboardEvents
      ?..unregisterCopyEventListener(_handleWebCopy)
      ..unregisterCutEventListener(_handleWebCut)
      ..unregisterPasteEventListener(_handleWebPaste);
    _input.removeListener(_inputChanged);
    _input.dispose();
    _detachModels(List.of(_elements));
    _targets.clear();
    _arrowEndpointDraft = null;
    _arrowEndpointSnap = null;
    _backdropFootprints.clear();
    _clearGlassBackdrops = const {};
    _projectedDocument = null;
  }

  FocusNode? _editorFocusNode(CanvasElementData value) => switch (_resources[value.id]) {
    final TextEditorResources resource => resource.focusNode,
    final CodeEditorResources resource => resource.focusNode,
    final MediaResources resource => resource.focusNode,
    final FrameEditorResources resource => resource.focusNode,
    final ShapeEditorResources resource => resource.focusNode,
    _ => null,
  };

  EditorContext? _fieldForFocus(FocusNode node) {
    for (final value in _elements) {
      final resource = _resources[value.id];
      final field = switch (resource) {
        final TextEditorResources text when identical(node, text.focusNode) => EditorField.markdown,
        final CodeEditorResources code when identical(node, code.focusNode) => EditorField.source,
        final CodeEditorResources code when identical(node, code.titleFocusNode) => EditorField.title,
        final MediaResources media when identical(node, media.focusNode) => EditorField.mediaUrl,
        final MediaResources media when identical(node, media.titleFocusNode) => EditorField.title,
        final FrameEditorResources frame when identical(node, frame.focusNode) => EditorField.frameName,
        final ShapeEditorResources shape when identical(node, shape.focusNode) => EditorField.shapeText,
        _ => null,
      };
      if (field != null) return (id: value.id, field: field);
    }
    return null;
  }

  @override
  void dispose() {
    _detachSession(_session);
    _contextMenuFocusNode.dispose();
    _canvasFocus.dispose();
    _controlsAnchorId.dispose();
    _objectMenu.dispose();
    _dropHovering.dispose();
    _arrowLayout.dispose();
    _frameScale.dispose();
    _canvasController.removeListener(_viewportChanged);
    _canvasController.removeListener(_scheduleArrowLayoutSync);
    _canvasController.dispose();
    super.dispose();
  }

  void _sessionChanged() {
    final document = _session.document;
    final previous = _projectedDocument;
    _projectedDocument = document;
    final elementsChanged = !identical(previous?.elements, document.elements);
    if (elementsChanged) {
      final values = {for (final value in document.elements) value.id: value};
      _detachModels(_elements.where((value) => values[value.id]?.runtimeType != value.runtimeType).toList());
      final oldIds = _elements.map((a) => a.id).toSet();
      _elements
        ..clear()
        ..addAll(document.elements);
      for (final value in _elements) {
        if (!oldIds.contains(value.id)) {
          _mountElement(value);
        } else if (value is! ArrowElementData) {
          _syncGeometry(value);
        }
      }
      _canvasController.setChildOrder(document.elements.map((a) => a.id).toList());
    }
    if (previous?.background != document.background) {
      _canvasController.background = document.background.build(BTheme.of(context).colors);
    }
    final discardDraft =
        _arrowEndpointDraft != null &&
        (_arrowEndpointDraft!.id != _session.activeId || _session.isLocked(_arrowEndpointDraft!.id));
    if (discardDraft) {
      _arrowEndpointDraft = null;
    }
    final arrowsChanged = (elementsChanged || discardDraft) && _syncArrowGeometries();
    if (elementsChanged || arrowsChanged) {
      _updateBackdropFootprints();
    } else if (_backdropActiveId != _foregroundIdOf(_session)) {
      _refreshGlassBackdrops();
    }
    if (_session.activeId case final active?) _controlsAnchorId.value = active;
    _publishElementRenderStates();
  }

  // ---------- Input presentation effects ----------

  bool get _hasCandidateFrames =>
      _elements.whereType<FrameElementData>().any((f) => _renderStates[f.id]?.value?.candidate == true);

  void _inputChanged() {
    if (_arrowEndpointDraft case final draft? when _targets[draft.id]?.pressIdentity != draft.press) {
      _arrowEndpointDraft = null;
      _updateArrowPresentation();
    }
    if (mounted && _hasCandidateFrames) _publishElementRenderStates();
  }

  bool _canHandleCanvasPointer(PointerEvent event) => _input.canHandle(event);
  void _handleObjectControlPointerDown(PointerDownEvent event) {
    final active = _activeElement;
    if (active != null) _target(active).pointerDown(event, control: true);
  }

  bool _isFocusedEditorAt(Offset globalPosition) {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || _fieldForFocus(focus) == null) return false;
    final box = focus.context?.findRenderObject();
    return box is RenderBox && box.hitTest(BoxHitTestResult(), position: box.globalToLocal(globalPosition));
  }

  void _focusElement(String id, {bool edit = false}) {
    final value = _element(id);
    if (value == null) return;
    if (value is FrameElementData && edit) {
      (_resources[id]! as FrameEditorResources).enterEditing();
      resumeEditorFocus((id: id, field: EditorField.frameName));
    }
    if (value is TextElementData && edit) {
      _session.editField((id: id, field: EditorField.markdown));
      _editorFocusNode(value)?.requestFocus();
    }
    if (value is ShapeElementData) {
      final resource = _resources[id] as ShapeEditorResources?;
      if (resource == null) return;
      if (edit) {
        resource.enterEditing();
        final lifetime = _session.elementLifetime(id);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _session.activeId == id &&
              _session.editing == (id: id, field: EditorField.shapeText) &&
              identical(_session.elementLifetime(id), lifetime) &&
              identical(_resources[id], resource) &&
              resource.attached) {
            resource.focusNode.requestFocus();
          }
        });
      } else if (_session.editing == (id: id, field: EditorField.shapeText)) {
        resource.focusNode.requestFocus();
      }
    }
    if (value is CodeElementData) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _session.activeId == id && _session.element(id) is CodeElementData) {
          final focus = _editorFocusNode(value)!..unfocus();
          FocusManager.instance.applyFocusChangesIfNeeded();
          focus.requestFocus();
        }
      });
    }
  }

  void _startTextEditing(TextElementData model) {
    _setActiveElement(model);
    _focusElement(model.id, edit: true);
  }

  @override
  void resumeEditorFocus(EditorContext editing) {
    if (_session.editing != editing) return;
    final session = _session;
    final lifetime = session.elementLifetime(editing.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _canvasInputBlocked ||
          !identical(session, _session) ||
          session.editing != editing ||
          !identical(session.elementLifetime(editing.id), lifetime)) {
        return;
      }
      final value = session.element(editing.id);
      if (value != null) _editorFocusNode(value)?.requestFocus();
    });
  }

  void _clearTextEditing() {
    if (_session.editing?.field == EditorField.markdown) _session.editField(null);
  }

  void _clearShapeTextEditing() {
    if (_session.editing?.field == EditorField.shapeText) _session.editField(null);
    for (final resource in _resources.values.whereType<ShapeEditorResources>()) {
      if (resource.focusNode.hasFocus) resource.focusNode.unfocus();
    }
  }

  void _clearElementEditing({bool commitMediaDraft = true, bool keepActive = false}) {
    if (commitMediaDraft) {
      for (final resource in _resources.values.whereType<MediaResources>()) {
        if (resource.focusNode.hasFocus) resource.commitUrl();
      }
    }
    _session.editField(null);
    FocusManager.instance.primaryFocus?.unfocus();
    if (!keepActive) _session.setActive(null);
  }

  void _setActiveElement(CanvasElementData? model) {
    if (model != null) _session.promoteAuto([model.id]);
    _session.setActive(model?.id);
  }

  void _clearSelection() => _session.setSelection(const []);
  void _setSelection(Set<Object> values) => _session.setSelection(values.cast<CanvasElementData>().map((a) => a.id));

  Offset _screenToCanvas(Offset position) => screenToCanvas(position);

  // ---------- Object context menu and ordering ----------

  List<CanvasElementData> get _arrangeTargets {
    if (_contextMenuController.isOpen) return _contextMenuTargets;
    final selected = _selectedInStackingOrder;
    return selected.isNotEmpty ? selected : [?_activeElement];
  }

  void _openArrangeMenu(CanvasElementData value, Rect buttonBounds) {
    if (_canvasInputBlocked || _session.element(value.id) == null || _session.tool != CanvasTool.select) return;
    final selection = _input.selectionBeforePointer;
    _session.setSelection(selection.contains(value.id) ? selection : [value.id]);
    final left = buttonBounds.left - ContextMenu.width - 4;
    final position = Offset(
      left >= MediaQuery.paddingOf(context).left ? left : buttonBounds.right + 4,
      buttonBounds.top,
    );
    _openCanvasContextMenu(value, position, arrangeOnly: true);
  }

  void _openCanvasContextMenu(CanvasElementData? model, Offset position, {bool arrangeOnly = false}) {
    if ((model != null && _session.element(model.id) == null) || _session.tool != CanvasTool.select) return;
    _clearElementEditing();
    if (model != null) _promoteAuto([model]);
    _finishHistoryOperation();
    if (model != null && !_session.isSelected(model.id)) _setSelection({model});
    _dropHovering.value = false;
    // Reopening would otherwise close the old menu after the new targets are captured.
    if (_contextMenuController.isOpen) _closeContextMenu();
    final box = _contextMenuKey.currentContext!.findRenderObject()! as RenderBox;
    final menu = _objectMenu.value = _ObjectMenu(
      targetIds: model == null ? const [] : _selectedInStackingOrder.map((model) => model.id).toList(),
      position: _screenToCanvas(box.globalToLocal(position)),
      viewport: _viewport,
      arrangeOnly: arrangeOnly,
    );
    // Build the captured targets before opening; editor release callbacks finish first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(menu, _objectMenu.value)) return;
      final box = _contextMenuKey.currentContext!.findRenderObject()! as RenderBox;
      _contextMenuController.open(position: box.globalToLocal(position));
      _contextMenuFocusNode.requestFocus();
    });
  }

  void _handleContextMenuOutsideTap(PointerDownEvent event) {
    _contextMenuController.close();
    // Canvas presses already capture selection for group dragging before clearing it.
    if (event.kind != PointerDeviceKind.touch &&
        !_input.hasPointer(event.pointer) &&
        event.buttons == kPrimaryButton &&
        !_selectionModifierPressed.value) {
      _clearSelection();
    }
  }

  void _contextMenuClosed() {
    _objectMenu.value = null;
    _contextMenuFocusNode.unfocus();
  }

  void _closeContextMenu() {
    _contextMenuController.close();
    _contextMenuClosed();
  }

  void _viewportChanged() {
    final viewport = _viewport;
    if (_inputViewport == viewport) return;
    final zoomed = _inputViewport.scale != viewport.scale;
    _inputViewport = viewport;
    if (zoomed) {
      _elements.whereType<FrameElementData>().forEach(_syncGeometry);
      _frameScale.value = scale;
    }
    _input.cancelDoubleClick();
    if (_objectMenu.value case final menu? when menu.viewport != viewport) _closeContextMenu();
    (widget.onViewportChanged ?? _session.setViewport)(viewport);
  }

  bool _canArrange(CanvasArrange action, List<CanvasElementData> targets) {
    if (targets.isEmpty || targets.any((model) => _session.element(model.id) == null)) return false;
    try {
      return _canvasController.canArrange(targets.map((model) => model.id), action);
      // The ordering API documents unknown layout sizes as a StateError.
      // ignore: avoid_catching_errors
    } on StateError {
      if (action == CanvasArrange.forward || action == CanvasArrange.backward) {
        return false;
      }
      rethrow;
    }
  }

  void _arrange(CanvasArrange action, List<CanvasElementData> targets) {
    if (!_canArrange(action, targets)) return;
    _finishHistoryOperation();
    final ids = targets.map((model) => model.id).toList();
    _session.arrange(ids, _canvasController.arrangedOrder(ids, action));
    _finishHistoryOperation();
  }

  void _setAutoArrange(List<CanvasElementData> targets, bool value) {
    if (targets.isEmpty || targets.any((model) => _session.element(model.id) == null)) return;
    _finishHistoryOperation();
    _session.setAutoArrange(targets.map((model) => model.id), value: value);
    _finishHistoryOperation();
  }

  void _promoteAuto(Iterable<CanvasElementData> targets, {bool contentChanged = false}) {
    if (!_documentLoaded || (!contentChanged && _canvasInputBlocked)) return;
    _session.promoteAuto(targets.where((a) => _session.element(a.id) != null).map((model) => model.id));
  }

  bool get _canCopyDirectly => widget.writeClipboardText != null || SystemClipboard.instance != null;

  bool get _canPasteDirectly => widget.readClipboard != null || SystemClipboard.instance != null;

  void _dispatchContextMenuAction(VoidCallback action) {
    _closeContextMenu();
    action();
  }

  List<List<ContextMenuAction>> _arrangeContextMenuActions({bool standalone = false}) {
    final targets = _contextMenuTargets;
    final macOS = Theme.of(context).platform == TargetPlatform.macOS;
    final members = targets.where((value) => value is! FrameElementData);
    final auto = members.isNotEmpty && members.every((model) => model.autoArrange);
    var needsFocus = standalone && members.isEmpty;
    ContextMenuAction arrange(CanvasArrange action, String label, IconData icon) {
      final enabled = _canArrange(action, targets);
      final focus = needsFocus && enabled;
      if (focus) needsFocus = false;
      return ContextMenuAction(
        label: label,
        focusNode: focus ? _contextMenuFocusNode : null,
        icon: icon,
        onPressed: enabled ? () => _arrange(action, _contextMenuTargets) : null,
        closeOnActivate: false,
        shortcut: SingleActivator(
          action == CanvasArrange.forward || action == CanvasArrange.front
              ? LogicalKeyboardKey.bracketRight
              : LogicalKeyboardKey.bracketLeft,
          meta: macOS,
          control: !macOS,
          shift: action == CanvasArrange.front || action == CanvasArrange.back,
        ),
      );
    }

    return [
      if (members.isNotEmpty)
        [
          ContextMenuAction.toggle(
            label: 'Auto',
            value: auto,
            focusNode: standalone ? _contextMenuFocusNode : null,
            onPressed: () {
              final targets = _contextMenuTargets;
              final liveMembers = targets.where((value) => value is! FrameElementData);
              if (liveMembers.isEmpty) return;
              _setAutoArrange(targets, !liveMembers.every((model) => model.autoArrange));
            },
            closeOnActivate: false,
          ),
        ],
      [
        arrange(CanvasArrange.forward, 'Bring Forward', LucideIcons.arrowUp),
        arrange(CanvasArrange.backward, 'Send Backward', LucideIcons.arrowDown),
      ],
      [
        arrange(CanvasArrange.front, 'Bring to Front', LucideIcons.bringToFront),
        arrange(CanvasArrange.back, 'Send to Back', LucideIcons.sendToBack),
      ],
    ];
  }

  List<List<ContextMenuAction>> _objectContextMenuActions() {
    final targets = _contextMenuTargets;
    final position = _objectMenu.value?.position;
    final macOS = Theme.of(context).platform == TargetPlatform.macOS;
    SingleActivator shortcut(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, meta: macOS, control: !macOS, shift: shift);
    final ids = targets.map((v) => v.id).toSet();
    final frame = targets.length == 1 && targets.first is FrameElementData ? targets.first as FrameElementData : null;
    final members = targets.whereType<FrameMemberData>().toList();
    final frames = _elements.whereType<FrameElementData>();
    final transfer = _session.canTransfer(ids);
    final names = <String, int>{};
    if (members.isNotEmpty) {
      for (final f in frames) {
        names.update(f.displayName, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final auto = members.every((v) => v.autoFrame);
    final unlock = targets.every((v) => v.locked);
    VoidCallback run(VoidCallback action) =>
        () => _dispatchContextMenuAction(action);
    return [
      [
        if (targets.isNotEmpty) ...[
          if (frame != null)
            ContextMenuAction(
              label: 'Rename',
              icon: Icons.edit,
              focusNode: _contextMenuFocusNode,
              onPressed: run(() => _target(frame).activateWithoutPress(edit: true)),
            )
          else
            ContextMenuAction(
              label: 'Cut',
              icon: LucideIcons.scissors,
              shortcut: shortcut(LogicalKeyboardKey.keyX),
              focusNode: _canCopyDirectly ? _contextMenuFocusNode : null,
              onPressed: _canCopyDirectly
                  ? () => _dispatchContextMenuAction(() => unawaited(_copySelection(null, cut: true, targets: targets)))
                  : null,
            ),
          ContextMenuAction(
            label: 'Copy',
            icon: LucideIcons.copy,
            shortcut: shortcut(LogicalKeyboardKey.keyC),
            onPressed: _canCopyDirectly
                ? () => _dispatchContextMenuAction(() => unawaited(_copySelection(null, targets: targets)))
                : null,
          ),
        ],
        ContextMenuAction(
          label: 'Paste',
          icon: LucideIcons.clipboardPaste,
          shortcut: shortcut(LogicalKeyboardKey.keyV),
          focusNode: frame == null && (targets.isEmpty || !_canCopyDirectly) && _canPasteDirectly
              ? _contextMenuFocusNode
              : null,
          onPressed: _canPasteDirectly
              ? () => _dispatchContextMenuAction(() => unawaited(_pasteSelection(null, position: position)))
              : null,
        ),
      ],
      if (targets.isNotEmpty) ...[
        [
          ContextMenuAction(
            label: 'Arrange',
            icon: LucideIcons.layers,
            focusNode: frame == null && !_canCopyDirectly && !_canPasteDirectly ? _contextMenuFocusNode : null,
            groups: _arrangeContextMenuActions(),
          ),
          if (frame != null)
            ContextMenuAction(
              label: 'Fit to contents',
              icon: Icons.fit_screen,
              onPressed: frame.locked || !_session.hasMembers(frame.id) ? null : run(() => fitFrame(frame.id)),
            ),
          if (members.length == targets.length) ...[
            ContextMenuAction(
              label: 'Frame selection',
              icon: LucideIcons.frame,
              shortcut: shortcut(LogicalKeyboardKey.keyG),
              onPressed: transfer ? run(() => _wrap(ids)) : null,
            ),
            ContextMenuAction(
              label: 'Frame',
              icon: LucideIcons.frame,
              groups: [
                [
                  ContextMenuAction.toggle(
                    label: 'Auto',
                    value: auto,
                    onPressed: transfer ? run(() => _session.setAutoFrame(ids, !auto, _center, _resolveArrow)) : null,
                  ),
                  if (members.any((m) => m.frameId != null))
                    ContextMenuAction(
                      label: 'Remove from frame',
                      icon: Icons.remove_circle_outline,
                      onPressed: transfer ? run(() => _session.transfer(ids, null)) : null,
                    ),
                  ContextMenuAction(
                    label: 'Move to',
                    icon: Icons.drive_file_move_outline,
                    groups: frames.isEmpty
                        ? const []
                        : [
                            [
                              for (final (index, f) in frames.indexed)
                                ContextMenuAction(
                                  label: names[f.displayName] == 1 ? f.displayName : '${f.displayName} (${index + 1})',
                                  icon: LucideIcons.frame,
                                  onPressed: !transfer || f.locked ? null : run(() => _session.transfer(ids, f.id)),
                                ),
                            ],
                          ],
                  ),
                ],
              ],
            ),
          ],
          ContextMenuAction(
            label: unlock ? 'Unlock' : 'Lock',
            icon: unlock ? Icons.lock_open : Icons.lock_outline,
            shortcut: shortcut(LogicalKeyboardKey.keyL, shift: true),
            onPressed: run(() => _session.toggleLock(ids)),
          ),
          if (targets.every((value) => value is TextElementData))
            ContextMenuAction(
              label: 'Convert to code',
              icon: LucideIcons.codeXml,
              onPressed: () => _dispatchContextMenuAction(
                () => _session.convertElements(targets.cast<TextElementData>().map(_toCode)),
              ),
            ),
          if (targets.every((value) => value is CodeElementData))
            ContextMenuAction(
              label: 'Convert to text',
              icon: LucideIcons.type,
              onPressed: () => _dispatchContextMenuAction(
                () => _session.convertElements(targets.cast<CodeElementData>().map(_toText)),
              ),
            ),
        ],
        [
          if (targets.any((v) => v is FrameElementData))
            ContextMenuAction(
              label: 'Ungroup',
              icon: Icons.tab_unselected,
              shortcut: shortcut(LogicalKeyboardKey.keyG, shift: true),
              onPressed: run(() => _session.ungroup(ids)),
            ),
          ContextMenuAction(
            label: 'Delete',
            icon: LucideIcons.trash2,
            destructive: true,
            shortcut: SingleActivator(macOS ? LogicalKeyboardKey.backspace : LogicalKeyboardKey.delete),
            onPressed: () => _dispatchContextMenuAction(() => _removeElements(targets)),
          ),
        ],
      ],
    ];
  }

  // ---------- Element transforms ----------

  GlobalKey _selectionKey(CanvasElementData model) => _selectionKeys.putIfAbsent(model.id, GlobalKey.new);

  void _moveSelectedChildren(CanvasElementData model, Offset delta) => _target(model).move(delta);

  void _resizeTextBlock(TextElementData model, Size renderedSize, Offset screenDelta) {
    if (_canvasInputBlocked || !_documentLoaded || _session.element(model.id) == null) return;
    _target(
      model,
    ).transform(() => _session.resizeText(model.id, renderedSize, _localTransformDelta(_rotation(model), screenDelta)));
  }

  void _resizeCodeBlock(CodeElementData model, Offset localDelta) {
    if (_canvasInputBlocked || !_documentLoaded || _session.element(model.id) == null) return;
    _target(model).transform(
      () => _session.resizeCode(
        model.id,
        Size(
          (_session.element(model.id)! as CodeElementData).size.width + localDelta.dx,
          (_session.element(model.id)! as CodeElementData).size.height + localDelta.dy,
        ),
      ),
    );
  }

  void _resizeMedia(MediaElementData model, Offset screenDelta) {
    if (_canvasInputBlocked ||
        !_documentLoaded ||
        _session.element(model.id) == null ||
        (_resources[model.id]! as MediaResources).aspectRatio == null) {
      return;
    }
    _target(model).transform(
      () => _session.resizeMedia(
        model.id,
        _localTransformDelta(_rotation(model), screenDelta),
        (_resources[model.id]! as MediaResources).aspectRatio!,
      ),
    );
  }

  void _resizeShape(ShapeElementData model, Offset screenDelta) {
    if (_canvasInputBlocked || !_documentLoaded || _session.element(model.id) == null) return;
    _target(model).transform(() => _session.resizeShape(model.id, screenDelta / _canvasController.scale));
  }

  Offset _localTransformDelta(double rotation, Offset screenDelta) =>
      screenDeltaToLocal(screenDelta, scale: _canvasController.scale, rotation: rotation);

  void _rotateElement(CanvasElementData model, double angle) {
    if (_canvasInputBlocked || !_documentLoaded || _session.element(model.id) == null) return;
    _target(model).transform(() => _session.rotate(model.id, angle));
  }

  Offset _elementCenter(CanvasElementData model) {
    final renderObject = _selectionKey(
      model,
    ).currentContext?.findRenderObject();
    if (renderObject is! RenderBox) return Offset.zero;
    final center =
        renderObject.size.center(Offset.zero) +
        (model is CodeElementData || model is MediaElementData && model.pdf != null
            ? const Offset(0, elementTitleHeight / 2)
            : Offset.zero);
    return renderObject.localToGlobal(center);
  }

  // ---------- Element creation ----------

  BlockBackgroundKind get _newBlockBackground =>
      BTheme.of(context).surfaceStyle == SurfaceStyle.glass ? BlockBackgroundKind.glass : BlockBackgroundKind.card;

  TextElementData _newTextBlock(Offset position, BlockBackgroundKind background, String markdown) => TextElementData(
    id: const Uuid().v4(),
    position: position,
    width: textNodeDefaultWidth,
    height: textNodeDefaultHeight,
    markdown: markdown,
    style: TextNodeStyle(
      fontFamily: defaultFontFamily,
      color: defaultCanvasColor,
      background: background,
    ),
  );

  void _addTextBlock(Offset position, {BlockBackgroundKind? background}) {
    if (!_documentLoaded) return;
    final node = _newTextBlock(position, background ?? _newBlockBackground, '');
    _session.insert([
      node.copyWith(frameId: _session.frameAt(position)),
    ], returnToSelect: _session.tool != CanvasTool.select);
    final model = _elements.whereType<TextElementData>().firstWhere((model) => model.id == node.id);
    _editorFocusNode(model)?.requestFocus();
    _startTextEditing(model);
  }

  void _addMedia(Offset position) {
    if (!_documentLoaded) return;
    final value = _newMediaData('').copyWith(position: position);
    _session.insert([value.copyWith(frameId: _session.frameAt(position))], returnToSelect: true);
    final model = _elements.firstWhere((model) => model.id == value.id);
    _setActiveElement(model);
    _editorFocusNode(model)?.requestFocus();
  }

  ElementResources? _createResources(CanvasElementData value) => switch (value) {
    final FrameElementData a => FrameEditorResources(_session, a),
    final TextElementData a => TextEditorResources(
      _session,
      a,
      _attachmentStore,
      canvasDirectory: widget.canvasDirectory,
    ),
    final CodeElementData a => CodeEditorResources(_session, a),
    final MediaElementData a => MediaResources(
      _session,
      a,
      _attachmentStore,
      canvasDirectory: widget.canvasDirectory,
    ),
    final PenElementData a => PenResources(_session, a),
    final ShapeElementData a => ShapeEditorResources(_session, a),
    _ => null,
  };

  void _mountElement(CanvasElementData value) {
    final resource = _createResources(value);
    if (resource != null) _resources[value.id] = resource;
    final renderState = _renderStates[value.id] = ValueNotifier(null);
    final bounds = _bounds(value);
    final lifetime = _session.elementLifetime(value.id);
    _declaredSizes[value.id] = bounds.size;
    _canvasController.addChild(
      bounds.topLeft,
      Stack(
        key: ObjectKey(lifetime),
        clipBehavior: Clip.none,
        children: [
          ValueListenableBuilder(
            valueListenable: renderState,
            builder: (context, state, _) {
              if (state == null) return const SizedBox.shrink();
              final content = _buildElement(state);
              if (state.data is! TextElementData) return content;
              return LayoutBuilder(
                builder: (context, _) {
                  if (identical(_session.elementLifetime(value.id), lifetime)) _laidOutTextIds.add(value.id);
                  return content;
                },
              );
            },
          ),
          Positioned.fill(
            child: ValueListenableBuilder(
              valueListenable: _controlsAnchorId,
              builder: (context, anchorId, _) {
                if (anchorId != value.id) return const SizedBox.shrink();
                return ListenableBuilder(
                  listenable: Listenable.merge([renderState, ?resource]),
                  builder: (context, _) {
                    final state = renderState.value;
                    return state == null
                        ? const SizedBox.shrink()
                        : _buildControlsPortal(state.data, active: state.active);
                  },
                );
              },
            ),
          ),
        ],
      ),
      id: value.id,
      childSize: bounds.size,
      rotation: _rotation(value),
    );
    if (resource != null) {
      void sync() {
        final current = _session.element(value.id);
        if (current == null) return;
        _syncGeometry(current);
        if (current is MediaElementData) {
          _scheduleArrowLayoutSync(refreshBackdrops: _backdropFootprint(current) != _backdropFootprints[current.id]);
        }
      }

      _geometryListeners[value.id] = sync;
      resource.addListener(sync);
    }
  }

  void _publishElementRenderStates() {
    final candidates = _drops(_input.moving).values.toSet();
    if (_arrowEndpointDraft case final draft?) {
      final arrow = _session.element(draft.id);
      if (arrow is ArrowElementData && _session.canDrop(arrow)) {
        final geometry = _arrowGeometries[draft.id]!;
        final snap = _arrowEndpointSnap;
        final preview = draft.start
            ? arrow.copyWith(startAttachment: snap?.attachment, clearStartAttachment: snap == null)
            : arrow.copyWith(endAttachment: snap?.attachment, clearEndAttachment: snap == null);
        candidates.addAll(_session.resolveFrames([preview], _center, (_) => geometry).values);
      }
    }
    final editing = _session.editing;
    final activeId = _session.activeId;
    for (final value in _elements) {
      final id = value.id;
      _renderStates[id]!.value = (
        data: value,
        selected: _session.isSelected(id),
        locked: _session.isLocked(id),
        candidate: candidates.contains(id),
        active: activeId == id,
        editing: editing?.id == id ? editing?.field : null,
        arrowGeometry: _arrowGeometries[id],
        blurEnabled: !_clearGlassBackdrops.contains(id),
      );
    }
  }

  Widget _buildElement(_ElementRenderState state) {
    final value = state.data;
    final target = _target(value);
    final selected = state.selected;
    final active = state.active;
    final blurEnabled = state.blurEnabled;
    final child = switch (value) {
      final FrameElementData a => ValueListenableBuilder(
        valueListenable: _frameScale,
        builder: (context, scale, _) => FrameElementView(
          frame: a,
          resources: _resources[a.id]! as FrameEditorResources,
          onActivate: target.activate,
          onActivateWithoutPress: target.activateWithoutPress,
          onTitlePointerDown: (event) => target.pointerDown(event, onDoubleClick: () => target.activate(edit: true)),
          onMove: target.move,
          onChangeEnd: target.finish,
          onResize: (delta) => target.transform(() => _session.resizeFrame(a.id, delta / scale)),
          onControlPointerDown: (event) => target.pointerDown(event, control: true),
          modifierPressed: _input.modifierPressed,
          toolListenable: _session.toolListenable,
          scale: scale,
          active: active,
          highlight: selected || state.candidate,
          finishEditing: () {
            if (!target.attached) return;
            (_resources[a.id]! as FrameEditorResources).finishEditing();
            _canvasFocus.requestFocus();
          },
        ),
      ),
      final TextElementData a => TextElementView(
        data: a,
        resources: _resources[a.id]! as TextEditorResources,
        selected: selected,
        active: active,
        blurEnabled: blurEnabled,
        onEdit: () => target.activate(edit: true),
        onInteract: target.interact,
        onMove: target.move,
        onChangeEnd: target.finish,
        onResize: (size, delta) => _resizeTextBlock(a, size, delta),
        onControlPointerDown: (event) => target.pointerDown(event, control: true),
      ),
      final CodeElementData a => CodeElementView(
        data: a,
        resources: _resources[a.id]! as CodeEditorResources,
        selected: selected,
        active: active,
        blurEnabled: blurEnabled,
        onEdit: () => target.activate(edit: true),
        onInteract: target.interact,
        onMove: target.move,
        onResize: (delta) => _resizeCodeBlock(a, delta),
        onChangeBoundary: target.finish,
        onControlPointerDown: (event) => target.pointerDown(event, control: true),
        canHandlePointer: _canHandleCanvasPointer,
      ),
      final MediaElementData a => MediaElementView(
        data: a,
        resources: _resources[a.id]! as MediaResources,
        selected: selected,
        active: active,
        blurEnabled: blurEnabled,
        onActivate: target.activate,
        onActivateLink: (openLink, {required fromPointer}) => fromPointer
            ? target.activate(afterActivate: openLink, fromPointer: true)
            : target.activateWithoutPress(afterActivate: openLink),
        onMove: target.move,
        onChangeEnd: target.finish,
        onResize: (delta) => _resizeMedia(a, delta),
        onControlPointerDown: (event) => target.pointerDown(event, control: true),
        onDeactivate: () {
          if (!_contextMenuController.isOpen && _session.activeId == a.id) _setActiveElement(null);
        },
      ),
      final ShapeElementData a => ShapeElementView(
        data: a,
        resources: _resources[a.id]! as ShapeEditorResources,
        selected: selected,
        active: active,
        onActivate: target.activate,
        onMove: target.move,
        onChangeEnd: target.finish,
        onResize: (delta) => _resizeShape(a, delta),
        onControlPointerDown: (event) => target.pointerDown(event, control: true),
      ),
      final PenElementData a => PenElementView(
        data: a,
        resources: _resources[a.id]! as PenResources,
        selected: selected,
        active: active,
        onTap: target.interact,
        onMove: target.move,
        onChangeEnd: target.finish,
      ),
      final ArrowElementData a => ArrowElementView(
        data: a,
        geometry: state.arrowGeometry!,
        selected: selected,
        active: active,
        onActivate: target.activate,
        onMove: target.move,
        onChangeEnd: target.finish,
      ),
    };
    return _CanvasElementHost(
      key: _selectionKey(value),
      model: value,
      session: _session,
      modifierPressed: _selectionModifierPressed,
      onPointerDown: (event) => target.pointerDown(
        event,
        onDoubleClick: value is ShapeElementData ? () => target.activate(edit: true) : null,
      ),
      child: CanvasPressScope(
        entry: target,
        onSemanticTap: switch (value) {
          TextElementData() => () => target.activateWithoutPress(edit: true),
          ShapeElementData() || MediaElementData() => target.activateWithoutPress,
          PenElementData() => target.interactWithoutPress,
          _ => null,
        },
        child: child,
      ),
    );
  }

  Rect _bounds(CanvasElementData value) => value is FrameElementData
      ? FrameGeometry.outerBounds(value, scale, elementTitleHeight)
      : value is ArrowElementData
      ? (_arrowGeometries[value.id] ?? value.geometry).bounds
      : elementBounds(
          value,
          codeTitleHeight: elementTitleHeight,
          mediaSize: value is MediaElementData
              ? (_resources[value.id] as MediaResources?)?.canvasSize ??
                    (isLinkMediaSource(value.url)
                        ? mediaLinkCardSize(value.url, value.width)
                        : const Size(mediaUrlPanelMinimumWidth, mediaUrlPanelCanvasHeight))
              : Size.zero,
        );

  ArrowAnchorFrame _anchorFrame(CanvasElementData value) {
    final bounds = _bounds(value);
    Size measuredSize() => _canvasController.hasChild(value.id)
        ? _canvasController.getInfo(value.id).childSize ?? bounds.size
        : bounds.size;
    return switch (value) {
      MediaElementData(:final position, :final width, :final rotation, pdf: final pdf?) => ArrowAnchorFrame(
        body: position & Size(width, pdf.height),
        rotation: rotation,
      ),
      ShapeElementData(:final kind) => ArrowAnchorFrame(body: bounds, shape: kind),
      CodeElementData(:final position, :final size, :final rotation) => ArrowAnchorFrame(
        body: position & size,
        rotation: rotation,
      ),
      TextElementData(height: null, :final rotation) => ArrowAnchorFrame(
        body: bounds.topLeft & measuredSize(),
        rotation: rotation,
      ),
      MediaElementData() when (_resources[value.id] as MediaResources?)?.canRotate == false => ArrowAnchorFrame(
        body: bounds.topLeft & measuredSize(),
        rotation: value.rotation,
      ),
      _ => ArrowAnchorFrame(body: bounds, rotation: _rotation(value)),
    };
  }

  ArrowSnap? _snapArrow(Offset requested) {
    ArrowSnap? best;
    var bestDistance = double.infinity;
    final active = _activeElement;
    for (final value in [?active, ..._elements.reversed.where((value) => value.id != active?.id)]) {
      if (!isArrowAttachmentTarget(value)) continue;
      final frame = _anchorFrame(value);
      final inside = frame.contains(requested);
      for (final side in ArrowAnchorSide.values) {
        final position = frame.point(side);
        final distance = (position - requested).distance * scale;
        if (distance < bestDistance && (inside || distance <= 12)) {
          bestDistance = distance;
          best = (attachment: ArrowAttachment(targetId: value.id, side: side), position: position);
        }
      }
    }
    return best;
  }

  Offset? _resolveArrowAnchor(ArrowAttachment attachment) {
    final target = _session.element(attachment.targetId);
    return target != null && isArrowAttachmentTarget(target) ? _anchorFrame(target).point(attachment.side) : null;
  }

  Offset _resolvedEnd(ArrowAttachment? attachment, Offset fallback) {
    return (attachment == null ? null : _resolveArrowAnchor(attachment)) ?? fallback;
  }

  ArrowGeometry _resolveArrow(ArrowElementData arrow) => ArrowGeometry(
    start: _resolvedEnd(arrow.startAttachment, arrow.start),
    controls: arrow.controls,
    end: _resolvedEnd(arrow.endAttachment, arrow.end),
  );

  (ArrowGeometry, ArrowSnap?) _previewArrowEndpoint(ArrowElementData arrow) {
    final geometry = _resolveArrow(arrow);
    final draft = _arrowEndpointDraft;
    if (draft == null || draft.id != arrow.id) return (geometry, null);
    final pointer = screenToCanvas(draft.screenPointer);
    final snap = _snapArrow(pointer);
    final position =
        snap?.position ??
        minimumLengthArrowPoint(
          pointer + draft.grabOffset,
          draft.start ? geometry.end : geometry.start,
          draft.start ? geometry.start : geometry.end,
        );
    return (
      ArrowGeometry(
        start: draft.start ? position : geometry.start,
        controls: geometry.controls,
        end: draft.start ? geometry.end : position,
      ),
      snap,
    );
  }

  void _scheduleArrowLayoutSync({bool refreshBackdrops = false}) {
    _backdropSyncPending |= refreshBackdrops;
    if (_arrowLayoutSyncPending || (_arrowGeometries.isEmpty && !_backdropSyncPending && _input.moving.isEmpty)) return;
    _arrowLayoutSyncPending = true;
    scheduleMicrotask(() {
      _arrowLayoutSyncPending = false;
      final refreshBackdrops = _backdropSyncPending;
      _backdropSyncPending = false;
      if (mounted && _projectedDocument != null) _updateArrowPresentation(refreshBackdrops: refreshBackdrops);
    });
  }

  void _updateArrowPresentation({bool refreshBackdrops = false}) {
    final arrowsChanged = _syncArrowGeometries();
    if (!arrowsChanged &&
        !refreshBackdrops &&
        _input.moving.isEmpty &&
        _arrowEndpointDraft == null &&
        !_hasCandidateFrames) {
      return;
    }
    if (arrowsChanged || refreshBackdrops) _updateBackdropFootprints();
    _publishElementRenderStates();
  }

  bool _syncArrowGeometries() {
    var changed = false;
    ArrowSnap? endpointSnap;
    for (final arrow in _elements.whereType<ArrowElementData>()) {
      final (geometry, snap) = _previewArrowEndpoint(arrow);
      if (snap != null) endpointSnap = snap;
      final previous = _arrowGeometries[arrow.id];
      if (previous != null &&
          previous.start == geometry.start &&
          previous.end == geometry.end &&
          listEquals(previous.controls, geometry.controls)) {
        continue;
      }
      _arrowGeometries[arrow.id] = geometry;
      _syncGeometry(arrow);
      changed = true;
    }
    if (changed || endpointSnap != _arrowEndpointSnap) {
      _arrowEndpointSnap = endpointSnap;
      _arrowLayout.value++;
    }
    return changed;
  }

  void _updateBackdropFootprints() {
    final footprints = {
      for (final value in _elements)
        if (value is! FrameElementData) value.id: _backdropFootprint(value),
    };
    if (!listEquals(_backdropFootprints.keys.toList(), footprints.keys.toList()) ||
        !mapEquals(_backdropFootprints, footprints)) {
      _backdropFootprints
        ..clear()
        ..addAll(footprints);
      _refreshGlassBackdrops();
    } else if (_backdropActiveId != _foregroundIdOf(_session)) {
      _refreshGlassBackdrops();
    }
  }

  void _refreshGlassBackdrops() {
    final activeId = _foregroundIdOf(_session);
    _backdropActiveId = activeId;
    final active = _backdropFootprints[activeId];
    _clearGlassBackdrops = glassCardsWithClearBackdrop([
      for (final entry in _backdropFootprints.entries)
        if (entry.key != activeId) entry,
      if (activeId != null && active != null) MapEntry(activeId, active),
    ]);
  }

  GlassBackdropFootprint _backdropFootprint(CanvasElementData value) {
    final background = switch (value) {
      TextElementData(:final style) => style.background,
      CodeElementData(:final background) => background,
      _ => null,
    };
    final resource = _resources[value.id];
    final media = resource is MediaResources && value is MediaElementData && resource.data.url == value.url
        ? resource
        : null;
    final mediaHasSurface = media != null && !media.hasImage;
    final glass = background == BlockBackgroundKind.glass || mediaHasSurface && _mediaUsesGlass;
    final bounds = switch (value) {
      TextElementData(height: null) => null,
      MediaElementData(pdf: != null) => _bounds(value),
      MediaElementData(:final position) =>
        media == null
            ? null
            : position &
                  (media.isLink || media.hasImage
                      ? media.canvasSize
                      : Size(media.urlPanelWidth, _inlineUrlPanelMaxHeight)),
      final PenElementData pen =>
        resource is PenResources ? _bounds(pen).expandToInclude(_penPaintBounds(pen, resource)) : null,
      _ => _bounds(value),
    };
    final paintOutset = switch (value) {
      // Default miter joins can extend to four times the stroke's half-width.
      ShapeElementData(:final strokeWidth) => 2 * strokeWidth,
      _ when glass => _glassHaloOutset,
      // Solid cards can paint an elevation shadow outside their bounds.
      _ when background == BlockBackgroundKind.card || mediaHasSurface => math.max(_glassHaloOutset, 48),
      _ => 0.0,
    };
    return (
      bounds: bounds == null ? null : rotatedBackdropBounds(bounds, _rotation(value)),
      paintOutset: paintOutset + 1,
      glass: glass,
    );
  }

  Rect _penPaintBounds(PenElementData pen, PenResources resource) {
    final measured = resource.data;
    // A document notification can arrive before the retained path is synchronized.
    final path =
        identical(measured.points, pen.points) && measured.width == pen.width && measured.streamline == pen.streamline
        ? resource.path
        : createPenPath(pen.points, pen.width, pen.streamline);
    return penPaintBounds(pen, path);
  }

  double _rotation(CanvasElementData value) => switch (value) {
    TextElementData(:final rotation) ||
    CodeElementData(:final rotation) ||
    MediaElementData(:final rotation) => rotation,
    _ => 0,
  };
  bool _canRotate(CanvasElementData value) => switch (value) {
    TextElementData() || CodeElementData() => true,
    MediaElementData() => (_resources[value.id]! as MediaResources).canRotate,
    _ => false,
  };
  void _syncGeometry(CanvasElementData value) {
    final bounds = _bounds(value);
    _canvasController.update(
      value.id,
      position: bounds.topLeft,
      rotation: _rotation(value),
      childSize: bounds.size != _declaredSizes[value.id] ? bounds.size : null,
    );
    _declaredSizes[value.id] = bounds.size;
  }

  // ---------- Drawing tools ----------

  void _handleCanvasPointerExit(PointerExitEvent event) => _input.exit(event);

  void _handleCanvasPointerHover(PointerHoverEvent event) => _input.hover(event);

  CodeElementData _toCode(TextElementData text) {
    final code = parseSingleFencedCodeBlock(text.markdown);
    final height = text.height ?? _canvasController.getInfo(text.id).childSize?.height ?? 0;
    return CodeElementData(
      id: text.id,
      position: text.position,
      rotation: text.rotation,
      autoArrange: text.autoArrange,
      frameId: text.frameId,
      autoFrame: text.autoFrame,
      locked: text.locked,
      background: text.style.background,
      size: Size(
        math.max(codeBlockMinimumSize.width, text.width),
        math.max(codeBlockMinimumSize.height, height),
      ),
      language: code?.language ?? CodeLanguage.plainText,
      source: code?.source ?? text.markdown,
      title: '',
      showLineNumbers: true,
    );
  }

  TextElementData _toText(CodeElementData code) => TextElementData(
    id: code.id,
    position: code.position,
    rotation: code.rotation,
    autoArrange: code.autoArrange,
    frameId: code.frameId,
    autoFrame: code.autoFrame,
    locked: code.locked,
    width: code.size.width,
    height: code.size.height,
    markdown: formatCodeBlockAsMarkdown(code),
    style: TextNodeStyle(fontFamily: defaultFontFamily, color: defaultCanvasColor, background: code.background),
  );

  CodeElementData _newCodeBlock(
    Offset position,
    BlockBackgroundKind background,
    Size size,
    String source,
    CodeLanguage language,
  ) => CodeElementData(
    id: const Uuid().v4(),
    position: position,
    size: size,
    language: language,
    source: source,
    title: '',
    showLineNumbers: true,
    background: background,
  );

  void _addCodeBlock(Offset position) {
    if (!_documentLoaded) return;
    final size = _fittedBlockSize(const Size(600, 400), codeBlockMinimumSize);
    final value = _newCodeBlock(position, _newBlockBackground, size, '', CodeLanguage.dart);
    _session.insert([value.copyWith(frameId: _session.frameAt(position))], returnToSelect: true);
    final model = _elements.firstWhere((model) => model.id == value.id);
    _setActiveElement(model);
    _editorFocusNode(model)?.requestFocus();
  }

  Size _fittedBlockSize(Size preferred, Size minimum) {
    final scale = _canvasController.scale;
    final viewport = _canvasController.canvasSize;
    return Size(
      math.max(
        minimum.width,
        math.min(preferred.width, (viewport.width - 32) / scale),
      ),
      math.max(
        minimum.height,
        math.min(preferred.height, (viewport.height - 32) / scale),
      ),
    );
  }

  Offset _center(FrameMemberData v) => _anchorFrame(v).body.center;
  Rect _fitBounds(CanvasElementData v) {
    if (v is ArrowElementData) return _resolveArrow(v).paintBounds(v.strokeWidth);
    if (v is PenElementData) return _penPaintBounds(v, _resources[v.id]! as PenResources);
    if (v is ShapeElementData) return _bounds(v).inflate(v.strokeWidth / 2);
    return rotatedBounds(
      v is CodeElementData || v is MediaElementData && v.pdf != null ? _bounds(v) : _anchorFrame(v).body,
      _rotation(v),
    );
  }

  void _placeMember(FrameMemberData v, {bool returnToSelect = true}) {
    _session.placeMember(v, _center, _resolveArrow, returnToSelect: returnToSelect);
  }

  Map<String, String?> _drops(Set<String> ids) {
    if (ids.isEmpty) return const {};
    return _session.resolveFrames(_session.dropMembers(ids).toList(), _center, _resolveArrow);
  }

  void _createFrame(Rect rect, {Set<String>? wrap}) {
    if (!_documentLoaded) return;
    _session.createFrame(
      FrameElementData(id: const Uuid().v4(), position: rect.topLeft, size: rect.size, color: defaultCanvasColor),
      _center,
      _resolveArrow,
      wrap: wrap,
    );
  }

  @override
  void fitFrame(String id) => _session.fitFrame(id, _fitBounds);
  void _wrap(Set<String> ids) {
    if (!_session.canTransfer(ids)) return;
    _createFrame(fittedFrame(ids.map((id) => _fitBounds(_session.element(id)!))), wrap: ids);
  }

  void _command(ValueChanged<Set<String>> action) {
    final ids = _arrangeTargets.map((v) => v.id).toSet();
    _closeContextMenu();
    if (ids.isNotEmpty) action(ids);
  }

  void _addStroke(RawPenStroke rawStroke) {
    if (!_documentLoaded) return;
    final stroke = positionStroke(
      rawStroke,
      id: const Uuid().v4(),
      canvasOffset: _canvasController.offset,
      canvasScale: _canvasController.scale,
    );
    _placeMember(stroke, returnToSelect: false);
  }

  void _addArrow(ArrowElementData value) {
    if (!_documentLoaded) return;
    for (final attachment in [value.startAttachment, value.endAttachment]) {
      if (attachment == null) continue;
      final target = _session.element(attachment.targetId);
      if (target == null || !isArrowAttachmentTarget(target)) return;
    }
    _placeMember(value);
    _setActiveElement(_elements.firstWhere((model) => model.id == value.id));
  }

  void _addShape(ShapeElementData value) {
    if (!_documentLoaded) return;
    _placeMember(value);
    _setActiveElement(_elements.firstWhere((model) => model.id == value.id));
  }

  void _startArrowPointEdit() {
    if (_canvasInputBlocked || _input.modifierPressed.value) return;
    _finishHistoryOperation();
    _clearSelection();
  }

  void _editArrowPoint(
    CanvasInputTarget target,
    ArrowElementData model,
    int point,
    Offset position,
    Offset globalPointer,
  ) {
    if (_canvasInputBlocked || _input.modifierPressed.value) return;
    if (!_documentLoaded ||
        _session.isLocked(model.id) ||
        _session.activeId != model.id ||
        _session.element(model.id) == null) {
      return;
    }
    if (point == 0 || point == model.pointCount - 1) {
      final press = target.pressIdentity;
      if (press == null) return;
      final screenPointer = globalToScreen(globalPointer);
      final draft = _arrowEndpointDraft;
      _arrowEndpointDraft = (
        id: model.id,
        press: press,
        start: point == 0,
        screenPointer: screenPointer,
        grabOffset: draft != null && draft.press == press ? draft.grabOffset : position - screenToCanvas(screenPointer),
      );
      _updateArrowPresentation();
      return;
    }
    target.transform(() => _session.setArrowPoint(model.id, point, position));
  }

  void _finishArrowPointEdit(CanvasInputTarget target, ArrowElementData model, {required bool canceled}) {
    if (_arrowEndpointDraft case final draft? when draft.id == model.id && draft.press == target.pressIdentity) {
      final live = _session.element(model.id);
      final preview = !canceled && _session.activeId == model.id && target.current && live is ArrowElementData
          ? (_arrowGeometries[live.id]!, _arrowEndpointSnap)
          : null;
      _arrowEndpointDraft = null;
      if (preview case (final geometry, final snap)) {
        target.transform(() {
          _session.setArrowEndpoint(
            model.id,
            start: draft.start,
            position: draft.start ? geometry.start : geometry.end,
            opposite: draft.start ? geometry.end : geometry.start,
            attachment: snap?.attachment,
          );
          _session.applyDrop(_drops({model.id}));
        });
      }
      // shortcut: cancel and no-op release need this refresh; skip it after publication if measured.
      _updateArrowPresentation();
    }
    if (!canceled) target.finish();
  }

  // ---------- Editing commands ----------

  void _selectAll() {
    if (!_documentLoaded) return;
    _session.setSelection(_session.document.elements.map((value) => value.id));
  }

  // ---------- Media drops ----------

  bool get _dropBlocked => outlineBlocked || _contextMenuController.isOpen;

  void _setDropHover(bool hovering) {
    if (mounted) _dropHovering.value = hovering;
  }

  Future<void> _performDrop(PerformDropEvent event) async {
    _setDropHover(false);
    if (_dropBlocked) return;
    final session = _session;
    final position = screenToCanvas(globalToScreen(event.position.global));
    await _clipboard.dropMedia(
      [for (final item in event.session.items) () => readCanvasFile(item.dataReader, canvasMediaFormats)],
      position,
      attached: () => mounted && identical(session, _session),
    );
  }

  // ---------- Clipboard ----------

  bool get _editingElement {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    return focusContext?.widget is EditableText ||
        focusContext?.findAncestorWidgetOfExactType<EditableText>() != null ||
        _elements.whereType<TextElementData>().any(
          (model) => _editorFocusNode(model)?.hasFocus ?? false,
        ) ||
        _elements.whereType<CodeElementData>().any(
          (model) => _editorFocusNode(model)?.hasFocus ?? false,
        ) ||
        _elements.whereType<MediaElementData>().any(
          (model) => _editorFocusNode(model)?.hasFocus ?? false,
        ) ||
        _elements.whereType<ShapeElementData>().any(
          (model) => _editorFocusNode(model)?.hasFocus ?? false,
        ) ||
        _session.editing?.field == EditorField.frameName ||
        _session.editing?.field == EditorField.shapeText;
  }

  List<CanvasElementData> get _selectedInStackingOrder =>
      _elements.where((model) => _session.isSelected(model.id)).toList();

  void _handleWebCopy(ClipboardWriteEvent event) => _handleWebWrite(event, cut: false);

  void _handleWebCut(ClipboardWriteEvent event) => _handleWebWrite(event, cut: true);

  void _handleWebWrite(ClipboardWriteEvent event, {required bool cut}) {
    final targets = _contextMenuController.isOpen ? _contextMenuTargets : null;
    if (targets != null) _closeContextMenu();
    unawaited(_copySelection(event, cut: cut, targets: targets));
  }

  void _handleWebPaste(ClipboardReadEvent event) {
    if (!_documentLoaded || _filePickerOpen || ModalRoute.of(context)?.isCurrent == false || _editingElement) return;
    final position = _objectMenu.value?.position;
    _closeContextMenu();
    unawaited(_pasteSelection(event.getClipboardReader(), position: position));
  }

  Future<void> _copySelection(ClipboardWriter? writer, {bool cut = false, List<CanvasElementData>? targets}) =>
      _clipboard.copy(writer, cut: cut, targets: targets?.map((a) => a.id).toList());
  Future<void> _pasteSelection(Future<ClipboardReader>? reader, {Offset? position}) {
    final background = _newBlockBackground;
    final size = _fittedBlockSize(const Size(600, 400), codeBlockMinimumSize);
    return _clipboard.paste(
      reader,
      position: position,
      newCodeBlock: (source, language) => _newCodeBlock(Offset.zero, background, size, source, language),
      newTextBlock: (markdown) => _newTextBlock(Offset.zero, background, markdown),
    );
  }

  MediaElementData _newMediaData(String url) => _clipboard.newMedia(url);

  // ---------- Erasing ----------

  void _removeElements(Iterable<CanvasElementData> models, {bool finishHistory = true}) {
    if (!_documentLoaded) return;
    final ids = models.where((a) => _session.element(a.id) != null).map((model) => model.id).toList();
    if (ids.isEmpty) return;
    if (finishHistory) _finishHistoryOperation();
    _removeIds(ids);
    if (finishHistory) _finishHistoryOperation();
  }

  void _removeIds(Iterable<String> ids) {
    final removed = ids.toSet();
    final resolvedEnds = <String, ({Offset? start, Offset? end})>{};
    for (final arrow in _elements.whereType<ArrowElementData>()) {
      if (removed.contains(arrow.id)) continue;
      final start = removed.contains(arrow.startAttachment?.targetId);
      final end = removed.contains(arrow.endAttachment?.targetId);
      if (!start && !end) continue;
      final geometry = _resolveArrow(arrow);
      resolvedEnds[arrow.id] = (start: start ? geometry.start : null, end: end ? geometry.end : null);
    }
    _session.remove(removed, resolvedEnds: resolvedEnds);
  }

  void _detachModels(List<CanvasElementData> values) {
    if (values.isEmpty) return;
    final ids = values.map((a) => a.id).toSet();
    if (ids.contains(_activeJump?.id)) _interruptJump();
    if (_objectMenu.value?.targetIds.any(ids.contains) ?? false) _closeContextMenu();
    if (ids.contains(_controlsAnchorId.value)) _controlsAnchorId.value = null;
    final retired = <ChangeNotifier>[];
    for (final id in ids) {
      retired.add(_renderStates.remove(id)!);
      final resource = _resources.remove(id);
      if (resource != null) {
        resource.detach();
        final listener = _geometryListeners.remove(id);
        if (listener != null) resource.removeListener(listener);
        retired.add(resource);
      }
      _canvasController.removeChild(id);
      _elements.removeWhere((a) => a.id == id);
      _targets.remove(id);
      _selectionKeys.remove(id);
      _declaredSizes.remove(id);
      _laidOutTextIds.remove(id);
      _arrowGeometries.remove(id);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final notifier in retired) {
        notifier.dispose();
      }
    });
  }

  // ---------- Workspace presentation and replacement ----------

  void _showCanvasError(String message) {
    if (mounted) context.read<NotificationController>().showError(message);
  }

  // ---------- Keyboard commands ----------

  bool _handleKeyEvent(KeyEvent event) => _shortcuts.find(event) || _shortcuts.handle(event);

  KeyEventResult _handleFindKey(KeyEvent event) =>
      _shortcuts.find(event) ? KeyEventResult.handled : KeyEventResult.ignored;

  bool _openFind() {
    final open = widget.onOpenFind;
    if (open == null || _canvasInputBlocked) return false;
    if (_findOpen) return true;
    final search = _search;
    _setDropHover(false);
    _findOpen = true;
    scheduleMicrotask(() {
      if (!mounted || !identical(search, _search) || _canvasInputBlocked) {
        _findOpen = false;
        return;
      }
      unawaited(_find(open));
    });
    return true;
  }

  Future<void> _find(
    Future<CanvasFindChoice?> Function(CanvasSearchClient, List<CanvasFindRow> Function(CanvasSearchResults)) open,
  ) async {
    final session = _session;
    final search = _search;
    final jump = ++_jumpGeneration;
    _canvasController.stopAnimation();
    final origin = screenToCanvas(_canvasController.canvasSize.center(Offset.zero));
    final wasEditing = _editingElement;
    _input.endInteraction();
    CanvasFindChoice? choice;
    try {
      // Let re_editor close its web input connection before Find requests focus.
      if (wasEditing) await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !identical(search, _search) || !_documentLoaded || ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      choice = await open(search, (results) => _rankFind(session, origin, results));
    } finally {
      _findOpen = false;
      search.setQuery('');
    }
    if (choice == null) return;
    final row = choice.row;
    final id = row.element.id;
    if (!_canJump(session, id, row.lifetime, jump)) return;
    if (!sameCanvasSearchText(row.element, session.element(id)) && !await search.matchesLive(id, choice.query)) return;
    await _jumpToElement(session, id, row.lifetime, jump);
  }

  @override
  void jumpToOutlineItem(String id) {
    final lifetime = _session.elementLifetime(id);
    if (outlineBlocked || lifetime == null || !_session.isElementInOutline(id)) return;
    unawaited(_jumpToElement(_session, id, lifetime, ++_jumpGeneration));
  }

  @override
  void focusCanvas() => _canvasFocus.requestFocus();

  @override
  Object? get activeTapRegionGroup => switch (_resources[_session.activeId]) {
    final MediaResources media => media,
    _ => null,
  };

  void _interruptJump() {
    final wasActive = _activeJump?.generation == _jumpGeneration;
    _activeJump = null;
    _jumpGeneration++;
    if (wasActive) _canvasController.stopAnimation();
  }

  bool _canJump(EditorSession session, String id, Object lifetime, int jump) =>
      mounted &&
      jump == _jumpGeneration &&
      identical(session, _session) &&
      session.isLive &&
      ModalRoute.of(context)?.isCurrent != false &&
      identical(session.elementLifetime(id), lifetime) &&
      _canvasController.hasChild(id);

  Future<void> _jumpToElement(EditorSession session, String id, Object lifetime, int jump) async {
    if (!_canJump(session, id, lifetime, jump)) return;
    final activeJump = _activeJump = (id: id, generation: jump);
    final target = session.element(id)!;
    final needsLayout = target is TextElementData && target.height == null && !_laidOutTextIds.contains(id);
    final zoom = scale;
    final viewport = _canvasController.canvasSize;
    final middle = viewport.center(Offset.zero) / zoom;
    final offset = _elementCanvasCenter(target) - middle;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    Future<void> centerAt(Offset destination) async {
      if (reducedMotion) {
        _canvasController.scrollBy((destination - _canvasController.offset) * zoom);
      } else {
        await _canvasController.animateToOffsetAndScale(offset: destination, scale: zoom);
      }
    }

    try {
      await centerAt(offset);
      if (!needsLayout || !_canJump(session, id, lifetime, jump)) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!_canJump(session, id, lifetime, jump) ||
          !_laidOutTextIds.contains(id) ||
          viewport != _canvasController.canvasSize ||
          scale != zoom ||
          (_canvasController.offset - offset).distanceSquared > 0.000001) {
        return;
      }
      final landed = session.element(id);
      if (landed is! TextElementData || landed.height != null) return;
      final destination = _elementCanvasCenter(landed) - middle;
      if ((destination - offset).distanceSquared > 0.000001) await centerAt(destination);
    } finally {
      if (_activeJump == activeJump) _activeJump = null;
    }
  }

  Offset _elementCanvasCenter(CanvasElementData element) {
    if (element is FrameElementData) return frameBody(element).center;
    if (!_canvasController.hasChild(element.id)) return _bounds(element).center;
    final layout = _canvasController.getInfo(element.id);
    return layout.gsPosition + (layout.childSize ?? _bounds(element).size).center(Offset.zero);
  }

  List<CanvasFindRow> _rankFind(EditorSession session, Offset origin, CanvasSearchResults results) {
    if (!mounted || !identical(session, _session) || !session.isLive) return const [];
    final ranked = <({CanvasFindRow row, double distance, int order})>[];
    final elements = results.document.elements;
    for (var i = 0; i < elements.length; i++) {
      final element = elements[i];
      final hit = results.hits[element.id];
      final lifetime = session.elementLifetime(element.id);
      if (hit == null || lifetime == null) continue;
      ranked.add((
        row: (
          element: element,
          lifetime: lifetime,
          type: switch (element) {
            TextElementData() => 'Markdown',
            CodeElementData() => 'Code',
            _ => 'Shape',
          },
          title: hit[1],
          excerpt: hit[2],
        ),
        distance: (_elementCanvasCenter(element) - origin).distanceSquared,
        order: i,
      ));
    }
    ranked.sort((a, b) {
      final nearby = a.distance.compareTo(b.distance);
      return nearby == 0 ? a.order.compareTo(b.order) : nearby;
    });
    return [for (final item in ranked) item.row];
  }

  // ---------- History ----------

  void _finishHistoryOperation() => _input.finishOperation();

  // ---------- Rendering ----------

  Widget _buildControlsPortal(CanvasElementData anchor, {required bool active}) => _ElementControlsPortal(
    key: _controlsPortalKey,
    overlayChildBuilder: (_, layout) {
      final locked = _session.isLocked(anchor.id);
      final bodyOffset = switch (anchor) {
        FrameElementData() => FrameGeometry.bodyOffset(scale, elementTitleHeight),
        MediaElementData(pdf: != null) => const Offset(0, elementTitleHeight),
        CodeElementData() => Offset(0, layout.childSize.height - anchor.size.height),
        _ => Offset.zero,
      };
      return Positioned(
        left: 0,
        top: 0,
        child: Transform(
          transform: layout.childPaintTransform,
          child: Transform.translate(
            offset: bodyOffset - Offset(ElementTransformControls.size.width + 10, 0),
            child: AnimatedSwitcher(
              layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
              duration: const Duration(milliseconds: 260),
              reverseDuration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeOutCubic,
              transitionBuilder: _textEditingChromeTransition,
              child: switch (active ? anchor : null) {
                final CanvasElementData editing => _ActiveElementControls(
                  key: ValueKey(editing.id),
                  id: editing.id,
                  child: Listener(
                    onPointerDown: _handleObjectControlPointerDown,
                    child: CanvasPressScope(
                      entry: _target(editing),
                      child: ElementTransformControls(
                        key: ValueKey(editing.id),
                        elementName: editing.type,
                        locked: locked,
                        inherited: _session.ownerLocked(editing) && !editing.locked,
                        onLock: _session.ownerLocked(editing) && !editing.locked
                            ? null
                            : () => _session.toggleLock({editing.id}),
                        rotation: _rotation(editing),
                        tapRegionGroupId: editing is MediaElementData ? _resources[editing.id] : null,
                        onMove: (delta) => _moveSelectedChildren(editing, delta),
                        onArrange: (bounds) => _openArrangeMenu(editing, bounds),
                        onRotate: switch (editing) {
                          final CanvasElementData model when _canRotate(model) => (angle) => _rotateElement(
                            model,
                            angle,
                          ),
                          _ => null,
                        },
                        onDelete: () {
                          if (!_canvasInputBlocked) _removeElements([editing]);
                        },
                        onTransformStart: () {
                          if (_canvasInputBlocked) return;
                          if (editing is TextElementData) {
                            _clearTextEditing();
                          } else if (editing is ShapeElementData) {
                            _clearShapeTextEditing();
                          } else {
                            _finishHistoryOperation();
                          }
                        },
                        onTransformEnd: _target(editing).finish,
                        rotationCenter: () => _elementCenter(editing),
                      ),
                    ),
                  ),
                ),
                _ => const SizedBox(
                  key: ValueKey('text-editing-chrome-hidden'),
                ),
              },
            ),
          ),
        ),
      );
    },
  );

  Widget _buildActiveArrowEditor(BuildContext context) {
    // The lifetime differs when undo restores an equal arrow, whose press target must be renewed.
    final active = context.select<EditorSession, ({ArrowElementData arrow, Object? lifetime})?>((session) {
      final value = session.element(session.activeId ?? '');
      return value is ArrowElementData && !session.isLocked(value.id)
          ? (arrow: value, lifetime: session.elementLifetime(value.id))
          : null;
    });
    if (active == null) return const SizedBox.shrink();
    final arrow = active.arrow;
    final target = _target(arrow);
    return ListenableBuilder(
      listenable: Listenable.merge([_canvasController, _arrowLayout]),
      builder: (context, _) => Listener(
        // Ctrl/Cmd-click toggles selection here, as it does on every other resize handle.
        onPointerDown: (event) => target.pointerDown(event, control: !_input.modifierPressed.value),
        child: CanvasPressScope(
          entry: target,
          child: ArrowEditor(
            key: ValueKey(arrow.id),
            geometry: _arrowGeometries[arrow.id] ?? arrow.geometry,
            snapPoint: _arrowEndpointSnap?.position,
            canvasOffset: _canvasController.offset,
            canvasScale: _canvasController.scale,
            onChangeStart: _startArrowPointEdit,
            onPointChanged: (press, point, position, globalPointer) =>
                _editArrowPoint(press, arrow, point, position, globalPointer),
            onChangeEnd: (press) => _finishArrowPointEdit(press, arrow, canceled: false),
            onCancel: (press) => _finishArrowPointEdit(press, arrow, canceled: true),
          ),
        ),
      ),
    );
  }

  Widget _buildContextMenu(BuildContext context, _ObjectMenu? menu, Widget? child) {
    // Edits can change the targets, their order or the frames they can move to while the menu is open.
    context.select<EditorSession, List<CanvasElementData>?>(
      (session) => menu == null ? null : session.document.elements,
    );
    return ContextMenu(
      key: _contextMenuKey,
      controller: _contextMenuController,
      // A replaced menu reports closing after the new targets are captured.
      onClose: () {
        if (identical(menu, _objectMenu.value)) _contextMenuClosed();
      },
      onTapOutside: _handleContextMenuOutsideTap,
      consumeOutsideTap: false,
      title: menu != null && menu.arrangeOnly ? 'Arrange' : null,
      groups: switch (menu) {
        null => const [],
        _ObjectMenu(arrangeOnly: true) => _arrangeContextMenuActions(standalone: true),
        _ => _objectContextMenuActions(),
      },
      tapRegionGroupId: _contextMenuTapRegionGroup,
      child: child!,
    );
  }

  // Shared state that these widgets show is selected below, so edits and gestures do not rebuild the view.
  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider<CanvasInput>.value(value: _input),
      ChangeNotifierProvider<LazyCanvasController>.value(value: _canvasController),
      Provider<CanvasActions>.value(value: this),
    ],
    child: Stack(
      children: [
        DropRegion(
          formats: [...canvasMediaFormats.keys, Formats.fileUri],
          onDropOver: (event) {
            final hasMedia = event.session.items.any((item) => canvasMediaFormats.keys.any(item.canProvide));
            final accept = !_dropBlocked && hasMedia;
            _setDropHover(accept);
            return accept ? DropOperation.copy : DropOperation.none;
          },
          onDropLeave: (_) => _setDropHover(false),
          onDropEnded: (_) => _setDropHover(false),
          onPerformDrop: _performDrop,
          child: Focus(
            focusNode: _canvasFocus,
            child: IgnorePointer(
              ignoring: !_documentLoaded || _filePickerOpen,
              child: _CanvasPointerRegion(
                onExit: _handleCanvasPointerExit,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => _interruptJump(),
                  onPointerPanZoomStart: (_) => _interruptJump(),
                  onPointerSignal: (_) => _interruptJump(),
                  onPointerHover: _handleCanvasPointerHover,
                  child: _CanvasGrid(
                    controller: _canvasController,
                    overlays: [
                      const Positioned.fill(child: CanvasDraftLayers()),
                      Positioned.fill(child: Builder(builder: _buildActiveArrowEditor)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ValueListenableBuilder(
            valueListenable: _dropHovering,
            builder: (context, hovering, child) => hovering ? child! : const SizedBox.shrink(),
            child: const _DropHighlight(),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          child: ValueListenableBuilder(
            valueListenable: _objectMenu,
            builder: _buildContextMenu,
            child: const SizedBox.shrink(),
          ),
        ),
        const SafeArea(
          child: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.only(right: 16, bottom: 12),
              child: ZoomControl(),
            ),
          ),
        ),
        Positioned.fill(child: widget.chrome),
      ],
    ),
  );

  // ---------- Measured viewport ----------
  @override
  Offset globalToScreen(Offset position) => (context.findRenderObject()! as RenderBox).globalToLocal(position);
  @override
  void stopAnimation() => _canvasController.stopAnimation();
  @override
  double get scale => _canvasController.scale;
  @override
  Offset screenToCanvas(Offset screenPosition) => _canvasController.offset + screenPosition / scale;
  @override
  Iterable<String> overlapping(Rect screenRect) {
    final rect = Rect.fromPoints(screenToCanvas(screenRect.topLeft), screenToCanvas(screenRect.bottomRight));
    return _canvasController.overlappingChildren(rect).where((id) {
      final value = _session.element(id);
      return value is! FrameElementData ||
          frameLayout(context, value, _resources[id]! as FrameEditorResources, scale).overlaps(rect);
    });
  }

  @override
  Iterable<String> hitTest(Offset globalPosition) sync* {
    for (final model in _elements) {
      final box = _selectionKeys[model.id]?.currentContext?.findRenderObject();
      if (box is RenderBox &&
          box.hitTest(BoxHitTestResult(), position: box.globalToLocal(globalPosition)) &&
          _hitsLine(model, screenToCanvas(globalToScreen(globalPosition)))) {
        yield model.id;
      }
    }
  }

  /// Outside Select, hosts absorb presses across their whole box, but a stroke or arrow is only its line.
  bool _hitsLine(CanvasElementData value, Offset canvasPosition) => switch (value) {
    PenElementData(:final position, :final points, :final width, :final hitSlop) => hitTestPenStroke(
      canvasPosition - position,
      points: points,
      width: width,
      hitSlop: hitSlop,
    ),
    ArrowElementData(:final id, :final strokeWidth) => _arrowGeometries[id]!.hitTest(
      canvasPosition,
      strokeWidth: strokeWidth,
    ),
    _ => true,
  };

  @override
  void startPan(Offset screenPosition) {
    _canvasController.onScaleStart(ScaleStartDetails(localFocalPoint: screenPosition));
  }

  @override
  void updatePan(Offset screenPosition, Offset screenDelta) {
    _canvasController.onScaleUpdate(ScaleUpdateDetails(localFocalPoint: screenPosition, focalPointDelta: screenDelta));
  }

  @override
  void endPan(Velocity velocity) {
    _canvasController.onScaleEnd(ScaleEndDetails(velocity: velocity));
  }
}

// ---------- Canvas surface ----------

/// Hides the system cursor while the pen or eraser draws its own.
class _CanvasPointerRegion extends StatelessWidget {
  const _CanvasPointerRegion({required this.onExit, required this.child});

  final PointerExitEventListener onExit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final drawsCursor = context.select<EditorSession, bool>(
      (session) => session.tool == CanvasTool.pen || session.tool == CanvasTool.eraser,
    );
    final spaceHeld = context.select<CanvasInput, bool>((input) => input.spaceHeld);
    return MouseRegion(
      cursor: drawsCursor && !spaceHeld ? SystemMouseCursors.none : MouseCursor.defer,
      onExit: onExit,
      child: child,
    );
  }
}

/// Mounts the grid with [overlays] above its content, inside the canvas gesture region.
class _CanvasGrid extends StatelessWidget {
  const _CanvasGrid({required this.controller, required this.overlays});

  final LazyCanvasController controller;
  final List<Widget> overlays;

  @override
  Widget build(BuildContext context) {
    final selecting = context.select<EditorSession, bool>((session) => session.tool == CanvasTool.select);
    final spaceHeld = context.select<CanvasInput, bool>((input) => input.spaceHeld);
    return LazyCanvas(
      controller: controller,
      foregroundChildId: context.select(_foregroundIdOf),
      viewportBuilder: (context, viewport) => Overlay.wrap(
        clipBehavior: Clip.none,
        child: Stack(children: [viewport, ...overlays]),
      ),
      mousePanButtons:
          (selecting ? 0 : kSecondaryMouseButton) | kMiddleMouseButton | (spaceHeld ? kPrimaryMouseButton : 0),
    );
  }
}

class _DropHighlight extends StatelessWidget {
  const _DropHighlight();

  @override
  Widget build(BuildContext context) {
    final colors = BTheme.of(context).colors;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.accent.withValues(alpha: 0.08),
          border: Border.all(color: colors.accent, width: 2),
        ),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(24)),
            child: Text('Drop media to add', style: TextStyle(color: colors.textPrimary)),
          ),
        ),
      ),
    );
  }
}

// ---------- Selection chrome ----------

/// Refuses presses once [id] is no longer active, while its controls animate away.
class _ActiveElementControls extends StatelessWidget {
  const _ActiveElementControls({required this.id, required this.child, super.key});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: context.select<EditorSession, bool>((session) => session.activeId != id),
    child: child,
  );
}

class _CanvasElementHost extends StatelessWidget {
  const _CanvasElementHost({
    required this.model,
    required this.session,
    required this.modifierPressed,
    required this.onPointerDown,
    required this.child,
    super.key,
  });

  final CanvasElementData model;
  final EditorSession session;
  final ValueListenable<bool> modifierPressed;
  final ValueChanged<PointerDownEvent> onPointerDown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final listener = Listener(
      onPointerDown: (event) {
        if (session.tool == CanvasTool.select) {
          onPointerDown(event);
        }
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([session.toolListenable, modifierPressed]),
        builder: (context, child) => AbsorbPointer(
          absorbing: switch (model) {
            FrameElementData() => false,
            // Absorbing hits the whole box, but modifier clicks may only select these on their path.
            PenElementData() || ArrowElementData() => session.tool != CanvasTool.select,
            _ => session.tool != CanvasTool.select || modifierPressed.value,
          },
          child: child,
        ),
        child: child,
      ),
    );
    return listener;
  }
}

class _ElementControlsPortal extends StatefulWidget {
  const _ElementControlsPortal({required this.overlayChildBuilder, super.key});

  final Widget Function(BuildContext, OverlayChildLayoutInfo) overlayChildBuilder;

  @override
  State<_ElementControlsPortal> createState() => _ElementControlsPortalState();
}

class _ElementControlsPortalState extends State<_ElementControlsPortal> {
  // Visibility belongs to each mounted portal, including after culling or deletion.
  final _controller = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _controller,
    overlayChildBuilder: widget.overlayChildBuilder,
    child: const SizedBox.shrink(),
  );
}

Widget _textEditingChromeTransition(
  Widget child,
  Animation<double> animation,
) {
  return FadeTransition(
    opacity: animation,
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
      alignment: Alignment.centerLeft,
      child: child,
    ),
  );
}
