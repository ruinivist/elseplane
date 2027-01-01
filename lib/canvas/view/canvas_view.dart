// Projects editor snapshots into the grid and retains element rendering resources.
// Used by CanvasPage beneath page chrome and application dialogs.

import 'dart:async';

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/attachments/media_files.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/arrow/arrow_element_view.dart';
import 'package:elseplane/canvas/elements/frame/frame_editor_resources.dart';
import 'package:elseplane/canvas/elements/frame/frame_element_view.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/geometry/hit_test.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/canvas_input_viewport.dart';
import 'package:elseplane/canvas/input/canvas_keys.dart';
import 'package:elseplane/canvas/input/canvas_shortcuts.dart';
import 'package:elseplane/canvas/input/gestures/arrow_end_drag.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/input/gestures/marquee_gesture.dart';
import 'package:elseplane/canvas/search/canvas_search_client.dart';
import 'package:elseplane/canvas/search/canvas_search_ranking.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_background.dart';
import 'package:elseplane/canvas/view/canvas_clipboard.dart';
import 'package:elseplane/canvas/view/canvas_draft_layers.dart';
import 'package:elseplane/canvas/view/canvas_find_dialog.dart';
import 'package:elseplane/canvas/view/canvas_jumps.dart';
import 'package:elseplane/canvas/view/canvas_outline_panel.dart';
import 'package:elseplane/canvas/view/element_transform_controls.dart';
import 'package:elseplane/canvas/view/element_types.dart';
import 'package:elseplane/canvas/view/glass_backdrops.dart';
import 'package:elseplane/canvas/view/mounted_element.dart';
import 'package:elseplane/canvas/view/object_menu.dart';
import 'package:elseplane/canvas/view/resize_handle.dart';
import 'package:elseplane/canvas/view/selection_popup.dart';
import 'package:elseplane/canvas/view/zoom_control.dart';
import 'package:elseplane/canvas/widgets/canvas_actions.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/icon_drag.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart' show DropOperation, DropRegion, PerformDropEvent;

/// How far from its visible line an element can be pressed, in screen pixels.
const _clickMargin = 8.0;

/// The element being typed in, painted above the others. Frames stay below their members.
String? _foregroundIdOf(EditorSession session) => switch (session.editing?.id) {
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
  Attachments get _attachments => context.read<Attachments>();

  /// The layout that the grid shows.
  CanvasLayout? _projectedLayout;
  final _mounted = <String, MountedElement>{};
  CanvasBackgroundKind? _projectedBackground;
  late CanvasSearchClient _search;
  late CanvasJumps _jumps;
  bool _findOpen = false;
  final _dropHovering = ValueNotifier<bool>(false);
  final _canvasFocus = FocusNode(debugLabel: 'Canvas', skipTraversal: true);
  late final _menu = ObjectMenuController(_canvasController);
  late CanvasViewport _inputViewport;

  /// The arrow that the grid shows with a dragged end.
  String? _draggedArrowId;

  final _glass = GlassBackdrops();

  /// The last element that showed its controls, which hosts them while they animate away.
  final ValueNotifier<String?> _controlsAnchorId = ValueNotifier(null);
  final GlobalKey _controlsPortalKey = GlobalKey();
  late CanvasInput _input;

  List<CanvasElementData> get _elements => _projectedLayout?.elements ?? const [];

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
    _menu.addListener(_menuChanged);
    _restoreViewport();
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
    controller.addListener(_viewportChanged);
  }

  void _attachSession() {
    final search = _search = CanvasSearchClient(_session);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(search, _search)) search.start();
    });
    _jumps = CanvasJumps(
      session: _session,
      grid: _canvasController,
      currentRoute: () => ModalRoute.of(context)?.isCurrent != false,
      reducedMotion: () => MediaQuery.disableAnimationsOf(context),
    );
    _input = CanvasInput(
      session: _session,
      viewport: this,
      fontFamily: defaultFontFamily,
      enabled: () => _documentLoaded,
      panSlop: (kind) => computePanSlop(kind, MediaQuery.maybeGestureSettingsOf(context)),
      onCloseMenu: _menu.close,
      onOpenMenu: (id, position) => _menu.open(_input, id, position),
      isOpenFieldAt: _isOpenFieldAt,
      onMarquee: _publishElementRenderStates,
      onArrowEnd: _syncDraggedArrow,
    )..addListener(_inputChanged);
    _session.addListener(_project);
    _canvasController
      ..rawPointerDownListener = _input.pointerDown
      ..rawPointerMoveListener = _input.pointerMove
      ..rawPointerUpListener = _input.pointerUp
      ..rawPointerCancelListener = _input.pointerCancel;
    _clipboard = CanvasClipboard(
      session: _session,
      attachments: _attachments,
      enabled: () => mounted && _documentLoaded && ModalRoute.of(context)?.isCurrent != false,
      editing: () => _editingElement,
      pressing: () => _input.pressing,
      pointerPosition: () => _canvasPointerPosition.value,
      scale: () => _canvasController.scale,
      screenToCanvas: _screenToCanvas,
      viewSize: () => viewSize,
      fontFamily: defaultFontFamily,
      onError: _showCanvasError,
      readClipboard: widget.readClipboard,
      writeClipboardText: widget.writeClipboardText,
    );
    _shortcuts = CanvasShortcuts(
      input: _input,
      keys: () => _keys,
      enabled: () => _documentLoaded,
      blocked: () => widget.libraryOpen,
      currentRoute: () => ModalRoute.of(context)?.isCurrent != false,
      editing: () => _editingElement,
      menuOpen: () => _menu.isOpen,
      foreignMenuOpen: () => _controlMenuOpen,
      nativeClipboard: () => _clipboardEvents != null,
      openLibrary: () => widget.onOpenLibrary(_input),
      openFind: _openFind,
      copy: ({required cut}) => _input.runCommand(() {
        if (_clipboard.canCopyDirectly) unawaited(_clipboard.copy(null, cut: cut));
      }),
      paste: () {
        final position = _menu.value?.position;
        _input.runCommand(() {
          if (_clipboard.canPasteDirectly) unawaited(_clipboard.paste(null, position: position));
        });
      },
      escape: () {
        if (CanvasOutlinePanel.hasPanelFocus) return;
        // The options stay open, and one of their fields would keep the keyboard.
        FocusManager.instance.primaryFocus?.unfocus();
        if (_session.editing != null) {
          _session.endTyping();
        } else if (_session.selectedIds.isNotEmpty) {
          _session.setSelection(const []);
        } else {
          _input.chooseTool(CanvasTool.select);
        }
      },
      selectAll: _selectAll,
    );
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    FocusManager.instance.addEarlyKeyEventHandler(_handleFindKey);
    _clipboardEvents = widget.readClipboard == null && widget.writeClipboardText == null
        ? ClipboardEvents.instance
        : null;
    _clipboardEvents
      ?..registerCopyEventListener(_handleWebCopy)
      ..registerCutEventListener(_handleWebCut)
      ..registerPasteEventListener(_handleWebPaste);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent == false) _dropHovering.value = false;
    final theme = BTheme.of(context);
    _session.setUrlPanelHeight(MediaElementView.urlPanelHeight(context));
    _project();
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
      _session.setUrlPanelHeight(MediaElementView.urlPanelHeight(context));
      _project();
    } else if (!oldWidget.blocked && widget.blocked) {
      _canvasController.stopAnimation();
      _interruptAfterFrame();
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

  void _detachSession(EditorSession session) {
    _dropHovering.value = false;
    _jumps.interrupt();
    _search.dispose();
    session.removeListener(_project);
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    FocusManager.instance.removeEarlyKeyEventHandler(_handleFindKey);
    _menu.close();
    _clipboardEvents
      ?..unregisterCopyEventListener(_handleWebCopy)
      ..unregisterCutEventListener(_handleWebCut)
      ..unregisterPasteEventListener(_handleWebPaste);
    _input.removeListener(_inputChanged);
    _input.dispose();
    _retireElements(_mounted.keys.toList());
    _projectedLayout = null;
  }

  @override
  void dispose() {
    _detachSession(_session);
    _canvasFocus.dispose();
    _controlsAnchorId.dispose();
    _menu.dispose();
    _dropHovering.dispose();
    _canvasController.removeListener(_viewportChanged);
    _canvasController.dispose();
    super.dispose();
  }

  /// Shows the current document. Only a new layout moves, adds or removes elements.
  void _project() {
    final document = _session.document;
    final layout = _session.layout;
    if (!identical(_projectedLayout, layout)) {
      _jumps.interruptIfRemoved();
      _retireElements([
        for (final value in _elements)
          if (layout.element(value.id)?.runtimeType != value.runtimeType) value.id,
      ]);
      _projectedLayout = layout;
      for (final value in _elements) {
        _mounted.containsKey(value.id) ? _syncGeometry(value) : _mountElement(value);
      }
      _canvasController.setChildOrder([for (final value in _elements) value.id]);
      _updateBackdrops();
    } else {
      _glass.update(foregroundId: _foregroundIdOf(_session));
    }
    if (_projectedBackground != document.background) {
      _projectedBackground = document.background;
      _canvasController.background = document.background.build(BTheme.of(context).colors);
    }
    _menu.closeIfStale(_session);
    if (_session.controlsId case final id?) _controlsAnchorId.value = id;
    _publishElementRenderStates();
  }

  // ---------- Input presentation effects ----------

  void _menuChanged() {
    if (_menu.isOpen) _dropHovering.value = false;
  }

  void _inputChanged() {
    if (!mounted) return;
    // Input hears about an edit before this view does.
    _project();
    if (_draggedArrowId != _arrowEnd?.id) _syncDraggedArrow();
  }

  bool _isOpenFieldAt(Offset globalPosition) {
    final editing = _session.editing;
    final field = _mounted[editing?.id]?.resources?.fields[editing?.field]?.context;
    // A field that is scrolled out of view stays open without a widget.
    final box = field != null && field.mounted ? field.findRenderObject() : null;
    return box is RenderBox && box.hitTest(BoxHitTestResult(), position: box.globalToLocal(globalPosition));
  }

  @override
  void resumeEditorFocus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !_textInputFocused && !_controlMenuOpen) _mounted[_session.editing?.id]?.resources?.focusOpenField();
  });

  Offset _screenToCanvas(Offset position) => screenToCanvas(position);

  void _viewportChanged() {
    final viewport = _viewport;
    if (_inputViewport == viewport) return;
    _inputViewport = viewport;
    _input.viewportChanged();
    _menu.closeIfStale(_session);
    (widget.onViewportChanged ?? _session.setViewport)(viewport);
  }

  // ---------- Element transforms ----------

  /// The middle of the element's body on screen, which its title tab moves by half of [bodyOffset].
  Offset _elementCenter(MountedElement element, Offset bodyOffset) {
    final renderObject = element.key.currentContext?.findRenderObject();
    if (renderObject is! RenderBox) return Offset.zero;
    return renderObject.localToGlobal(renderObject.size.center(bodyOffset / 2));
  }

  // ---------- Element mounting ----------

  void _mountElement(CanvasElementData value) {
    final resources = createElementResources(value, _session, _attachments)?..canFocus = () => _documentLoaded;
    final bounds = _shownBounds(value);
    final element = _mounted[value.id] = MountedElement(value.id, resources, size: bounds.size);
    _canvasController.addChild(
      bounds.topLeft,
      _ClickMargin(
        key: element.key,
        closest: (position) => _closestInMargin(value.id, position),
        child: RepaintBoundary(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ValueListenableBuilder(
                valueListenable: element.state,
                builder: (context, state, _) => state == null ? const SizedBox.shrink() : _buildElement(element, state),
              ),
              Positioned.fill(
                child: ValueListenableBuilder(
                  valueListenable: _controlsAnchorId,
                  builder: (context, anchorId, _) {
                    if (anchorId != value.id) return const SizedBox.shrink();
                    return ListenableBuilder(
                      listenable: Listenable.merge([element.state, ?resources]),
                      builder: (context, _) {
                        final state = element.state.value;
                        return state == null ? const SizedBox.shrink() : _buildControlsPortal(element, state);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      id: value.id,
      childSize: bounds.size,
      rotation: _rotation(value),
    );
  }

  void _publishElementRenderStates() {
    final candidates = {
      ..._session.drops(_input.moving).values,
      if (_arrowEnd?.arrow case final arrow? when _session.canDrop(arrow)) ..._session.resolveFrames([arrow]).values,
    };
    final editing = _session.editing;
    final controlsId = _session.controlsId;
    final selected = switch (_input.gesture) {
      MarqueeGesture(:final ids?) => ids,
      _ => _session.selectedIds,
    };
    for (final value in _elements) {
      final id = value.id;
      _mounted[id]!.state.value = (
        data: value,
        selected: selected.contains(id),
        locked: _session.isLocked(id),
        candidate: candidates.contains(id),
        showControls: controlsId == id,
        editing: editing?.id == id ? editing?.field : null,
        arrowGeometry: value is ArrowElementData ? _shownArrow(id) : null,
        blurEnabled: !_glass.isClear(id),
      );
    }
  }

  Widget _buildElement(MountedElement element, ElementRenderState state) {
    final target = element.target(_input);
    final actions = elementActions(state.data, element.resources, target);
    return _CanvasElementHost(
      session: _session,
      modifierPressed: _selectionModifierPressed,
      onPointerDown: (event) => target.pointerDown(event, onDoubleClick: actions.onDoubleClick),
      child: CanvasPressScope(
        entry: target,
        onSemanticTap: actions.onSemanticTap,
        child: buildElement(state, resources: element.resources, target: target, session: _session),
      ),
    );
  }

  ArrowEndDrag? get _arrowEnd => switch (_input.gesture) {
    WidgetGesture(:final arrowEnd) => arrowEnd,
    _ => null,
  };

  /// The line on screen, which follows the pointer while one of its ends is dragged.
  ArrowGeometry _shownArrow(String id) => switch (_arrowEnd?.arrow) {
    final arrow? when arrow.id == id => _session.layout.resolveArrow(arrow),
    _ => _session.layout.arrow(id),
  };

  Rect _shownBounds(CanvasElementData value) =>
      value is ArrowElementData ? _shownArrow(value.id).bounds(value.strokeWidth) : _session.layout.bounds(value);

  /// The closest point of the element's visible line, or null if [position] is outside its click margin.
  Offset? _closestInMargin(String id, Offset position) {
    final element = _mounted[id];
    final state = element?.state.value;
    if (element == null || state == null) return null;
    final line = elementLine(context, state, element.resources);
    if (line == null) return null;
    final reach = _clickMargin / scale + line.width / 2;
    if (!(Offset.zero & element.size).inflate(reach).contains(position)) return null;
    final point = closestPoint(position, line.points());
    return (point - position).distance <= reach ? point : null;
  }

  /// Shows an arrow where its end is dragged, or as it is saved once the drag is over.
  void _syncDraggedArrow() {
    final arrow = _session.element(_arrowEnd?.id ?? _draggedArrowId);
    _draggedArrowId = _arrowEnd?.id;
    if (arrow == null) return;
    _syncGeometry(arrow);
    _updateBackdrops();
    _publishElementRenderStates();
  }

  void _updateBackdrops() => _glass.update(
    foregroundId: _foregroundIdOf(_session),
    backToFront: [
      for (final value in _elements)
        if (elementBackdrop(value) case (:final glass, :final paintOutset))
          (
            value.id,
            (
              bounds: rotatedBackdropBounds(_shownBounds(value), _rotation(value)),
              paintOutset: paintOutset + 1,
              glass: glass,
            ),
          ),
    ],
  );

  double _rotation(CanvasElementData value) => value is RotatingMemberData ? value.rotation : 0;

  void _syncGeometry(CanvasElementData value) {
    final element = _mounted[value.id]!;
    final bounds = _shownBounds(value);
    _canvasController.update(
      value.id,
      position: bounds.topLeft,
      rotation: _rotation(value),
      childSize: bounds.size != element.size ? bounds.size : null,
    );
    element.size = bounds.size;
  }

  // ---------- Pointer events ----------

  void _handleCanvasPointerExit(PointerExitEvent event) => _input.exit(event);

  void _handleCanvasPointerHover(PointerHoverEvent event) => _input.hover(event);

  // ---------- Editing commands ----------

  void _selectAll() {
    if (!_documentLoaded) return;
    _input.chooseTool(CanvasTool.select);
    _session.setSelection(_session.document.elements.map((value) => value.id));
  }

  // ---------- Media drops ----------

  bool get _dropBlocked => outlineBlocked || _menu.isOpen;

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

  bool get _editingElement => _session.editing != null || _textInputFocused;

  bool get _textInputFocused {
    final focus = FocusManager.instance.primaryFocus?.context;
    return focus?.widget is EditableText || focus?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// Whether a menu outside the canvas's own context menu has focus.
  bool get _controlMenuOpen {
    final focus = FocusManager.instance.primaryFocus?.context;
    return focus != null && MenuController.maybeOf(focus)?.isOpen == true;
  }

  void _handleWebCopy(ClipboardWriteEvent event) => _handleWebWrite(event, cut: false);

  void _handleWebCut(ClipboardWriteEvent event) => _handleWebWrite(event, cut: true);

  void _handleWebWrite(ClipboardWriteEvent event, {required bool cut}) {
    _input.runCommand(() => unawaited(_clipboard.copy(event, cut: cut)));
  }

  void _handleWebPaste(ClipboardReadEvent event) {
    if (_filePickerOpen) return;
    if (ModalRoute.of(context)?.isCurrent == false || _editingElement) return;
    final position = _menu.value?.position;
    _input.runCommand(() => unawaited(_clipboard.paste(event.getClipboardReader(), position: position)));
  }

  void _retireElements(List<String> ids) {
    if (ids.isEmpty) return;
    if (ids.contains(_controlsAnchorId.value)) _controlsAnchorId.value = null;
    final retired = [for (final id in ids) _mounted.remove(id)!..detach()];
    ids.forEach(_canvasController.removeChild);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final element in retired) {
        element.dispose();
      }
    });
  }

  // ---------- Workspace presentation and replacement ----------

  void _showCanvasError(String message) {
    if (mounted) context.read<NotificationController>().showError(message);
  }

  // ---------- Keyboard commands ----------

  CanvasKeys get _keys => CanvasKeys(Theme.of(context).platform);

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
    final jumps = _jumps;
    final jump = jumps.begin();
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
      choice = await open(search, (results) => rankCanvasSearch(session, origin, results));
    } finally {
      _findOpen = false;
      search.setQuery('');
    }
    if (choice == null) return;
    final row = choice.row;
    final id = row.element.id;
    if (!jumps.canJump(jump, id, row.lifetime)) return;
    if (!sameCanvasSearchText(row.element, session.element(id)) && !await search.matchesLive(id, choice.query)) return;
    await jumps.jump(jump, id, row.lifetime);
  }

  @override
  void jumpToOutlineItem(String id) {
    final lifetime = _session.elementLifetime(id);
    if (outlineBlocked || lifetime == null || !_session.isElementInOutline(id)) return;
    unawaited(_jumps.jump(_jumps.begin(), id, lifetime));
  }

  @override
  void focusCanvas() => _canvasFocus.requestFocus();

  // ---------- Rendering ----------

  Widget _buildControlsPortal(MountedElement element, ElementRenderState state) => _ElementControlsPortal(
    key: _controlsPortalKey,
    overlayChildBuilder: (_, layout) {
      final anchor = state.data;
      final visible = state.showControls;
      final locked = _session.isLocked(anchor.id);
      final lock = _session.lockChange({anchor.id});
      final body = _session.layout.body(anchor).size;
      // A title tab sits above the body.
      final bodyOffset = Offset(0, _session.layout.bounds(anchor).height - body.height);
      final controls = elementControls(anchor, element.resources);
      final handleSpec = controls.resizeHandle;
      final target = element.target(_input);
      return Positioned.fill(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: Transform(
                transform: layout.childPaintTransform,
                child: Transform.translate(
                  offset: bodyOffset - Offset(ElementTransformControls.size.width + 10, 0),
                  child: AnimatedSwitcher(
                    layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
                    duration: BMotion.reveal,
                    reverseDuration: BMotion.dismiss,
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeOutCubic,
                    transitionBuilder: _textEditingChromeTransition,
                    child: visible
                        ? _LiveControls(
                            key: ValueKey(anchor.id),
                            id: anchor.id,
                            target: target,
                            child: ElementTransformControls(
                              key: ValueKey(anchor.id),
                              elementName: anchor.type,
                              locked: locked,
                              onLock: lock.ids.isEmpty
                                  ? null
                                  : () => _input.runCommand(
                                      () => _session
                                        ..endTyping()
                                        ..toggleLock({anchor.id}),
                                    ),
                              rotation: _rotation(anchor),
                              onMove: target.move,
                              onArrange: (bounds) => _menu.openArrange(_input, bounds),
                              onRotate: controls.canRotate
                                  ? (angle) => target.transform(() => _session.rotate(anchor.id, angle))
                                  : null,
                              onDelete: () => _input.runCommand(() => _session.delete([anchor.id])),
                              onTransformEnd: target.finish,
                              rotationCenter: () => _elementCenter(element, bodyOffset),
                            ),
                          )
                        : const SizedBox(
                            key: ValueKey('text-editing-chrome-hidden'),
                          ),
                  ),
                ),
              ),
            ),
            if (handleSpec != null)
              Positioned(
                left: 0,
                top: 0,
                child: Transform(
                  transform: layout.childPaintTransform,
                  child: Transform.translate(
                    offset: bodyOffset + body.bottomRight(-handleSpec.inset),
                    child: FractionalTranslation(
                      translation: const Offset(-1, -1),
                      child: AnimatedSwitcher(
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.bottomRight,
                          children: [...previous, ?current],
                        ),
                        duration: BMotion.reveal,
                        reverseDuration: BMotion.dismiss,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeOutCubic,
                        transitionBuilder: (child, animation) =>
                            _textEditingChromeTransition(child, animation, alignment: Alignment.bottomRight),
                        child: visible && !locked
                            ? _LiveControls(
                                key: ValueKey(anchor.id),
                                id: anchor.id,
                                target: target,
                                child: Builder(
                                  builder: (context) => ResizeHandle(
                                    key: ValueKey(handleSpec.key),
                                    semanticLabel: handleSpec.semanticLabel,
                                    showCornerSurface: handleSpec.showCornerSurface,
                                    gestures: canvasDragGestures(
                                      context,
                                      (_) => CallbackDrag(target.resize, onEnd: target.finish),
                                    ),
                                  ),
                                ),
                              )
                            : SizedBox(key: ValueKey('${handleSpec.key}-hidden')),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _buildArrowEditor(BuildContext context) {
    // The lifetime differs when undo restores an equal arrow, whose press target must be renewed.
    final shown = context.select<EditorSession, ({ArrowElementData arrow, Object? lifetime})?>((session) {
      final value = session.element(session.controlsId);
      return value is ArrowElementData && !session.isLocked(value.id)
          ? (arrow: value, lifetime: session.elementLifetime(value.id))
          : null;
    });
    if (shown == null) return const SizedBox.shrink();
    final arrow = shown.arrow;
    final target = _mounted[arrow.id]!.target(_input);
    final gesture = context.select<CanvasInput, WidgetGesture?>(
      (input) => switch (input.gesture) {
        final WidgetGesture gesture when gesture.id == arrow.id => gesture,
        _ => null,
      },
    );
    return ListenableBuilder(
      listenable: Listenable.merge([_canvasController, gesture]),
      builder: (context, _) => Listener(
        onPointerDown: (event) => target.pointerDown(event, control: true),
        child: CanvasPressScope(
          entry: target,
          child: ArrowEditor(
            key: ValueKey(arrow.id),
            geometry: _shownArrow(arrow.id),
            snapPoint: _arrowEnd?.snapPoint,
            canvasOffset: _canvasController.offset,
            canvasScale: _canvasController.scale,
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionPopup(BuildContext context) {
    final ids = context
        .select<EditorSession, ({Set<String> ids, List<CanvasElementData>? elements})>(
          (session) => (
            ids: session.selectedIds,
            elements: session.selectedIds.length < 2 ? null : session.document.elements,
          ),
        )
        .ids;
    if (ids.length < 2) return const SizedBox.shrink();
    final lock = _session.lockChange(ids);
    VoidCallback run(VoidCallback command) =>
        () => _input.runCommand(command);
    final popup = SelectionPopup(
      count: ids.length,
      lock: lock.lock,
      onArrange: (bounds) => _menu.openArrange(_input, bounds),
      onLock: lock.ids.isEmpty ? null : run(() => _session.toggleLock(ids)),
      onFrame: _session.canTransfer(ids) ? run(() => _session.wrapInFrame(ids)) : null,
      onDuplicate: run(() => _session.duplicate(ids, scale: scale)),
      onDelete: run(() => _session.delete(ids)),
    );
    return ListenableBuilder(
      listenable: _canvasController,
      builder: (context, child) {
        final bounds = [for (final id in ids) _session.layout.fitBounds(_session.element(id)!)]
            .reduce((a, b) => a.expandToInclude(b));
        final group = Rect.fromPoints(
          (bounds.topLeft - _canvasController.offset) * scale,
          (bounds.bottomRight - _canvasController.offset) * scale,
        );
        return LayoutBuilder(
          builder: (context, constraints) {
            if (!group.overlaps(Offset.zero & constraints.biggest)) return const SizedBox.shrink();
            return CustomSingleChildLayout(
              delegate: SelectionPopupLayout(group: group, safeArea: MediaQuery.paddingOf(context)),
              child: child,
            );
          },
        );
      },
      child: popup,
    );
  }

  // Shared state that these widgets show is selected below, so edits and gestures do not rebuild the view.
  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider<CanvasInput>.value(value: _input),
      ChangeNotifierProvider<LazyCanvasController>.value(value: _canvasController),
      ChangeNotifierProvider<ObjectMenuController>.value(value: _menu),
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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _CanvasPointerRegion(
                    onExit: _handleCanvasPointerExit,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (_) => _jumps.interrupt(),
                      onPointerPanZoomStart: (_) => _jumps.interrupt(),
                      onPointerSignal: (_) => _jumps.interrupt(),
                      onPointerHover: _handleCanvasPointerHover,
                      child: _CanvasGrid(
                        controller: _canvasController,
                        overlays: [
                          const Positioned.fill(child: CanvasDraftLayers()),
                          Positioned.fill(child: Builder(builder: _buildArrowEditor)),
                        ],
                      ),
                    ),
                  ),
                  // Outside the pointer region, so the canvas never sees a press on it.
                  Builder(builder: _buildSelectionPopup),
                ],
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
          child: ObjectMenu(clipboard: _clipboard),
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
  Size get viewSize => _canvasController.canvasSize;
  @override
  Offset screenToCanvas(Offset screenPosition) => _canvasController.offset + screenPosition / scale;
  @override
  Iterable<String> overlapping(Rect screenRect) {
    final rect = Rect.fromPoints(screenToCanvas(screenRect.topLeft), screenToCanvas(screenRect.bottomRight));
    return _canvasController.overlappingChildren(rect).where((id) {
      final value = _session.element(id);
      return value is! FrameElementData ||
          frameLayout(context, value, _mounted[id]!.resources! as FrameEditorResources).overlaps(rect);
    });
  }

  @override
  Iterable<String> hitTest(Offset globalPosition) sync* {
    for (final model in _elements) {
      final box = _mounted[model.id]!.key.currentContext?.findRenderObject();
      if (box is RenderBox && box.hitTest(BoxHitTestResult(), position: box.globalToLocal(globalPosition))) {
        yield model.id;
      }
    }
  }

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
    final spacePans = context.select<CanvasInput, bool>((input) => input.spacePans);
    return MouseRegion(
      cursor: drawsCursor && !spacePans ? SystemMouseCursors.none : MouseCursor.defer,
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
    return LazyCanvas(
      controller: controller,
      // Each element has its own boundary, inside its click margin.
      addRepaintBoundaries: false,
      foregroundChildId: context.select(_foregroundIdOf),
      viewportBuilder: (context, viewport) => Overlay.wrap(
        clipBehavior: Clip.none,
        child: Stack(children: [viewport, ...overlays]),
      ),
      // CanvasInput pans with the other buttons, because their meaning depends on the tool and on Space.
      mousePanButtons: kMiddleMouseButton,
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
          color: colors.dropTarget,
          border: Border.all(color: colors.accent, width: 2),
        ),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(color: colors.surface, borderRadius: BGeo.radiusMedium),
            child: const Text('Drop media to add'),
          ),
        ),
      ),
    );
  }
}

// ---------- Selection chrome ----------

/// Refuses presses once [id] no longer shows its controls, while they animate away.
class _LiveControls extends StatelessWidget {
  const _LiveControls({required this.id, required this.target, required this.child, super.key});

  final String id;
  final CanvasInputTarget target;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: context.select<EditorSession, bool>((session) => session.controlsId != id),
    child: Listener(
      onPointerDown: (event) => target.pointerDown(event, control: true),
      child: ValueListenableBuilder(
        valueListenable: context.read<CanvasInput>().modifierPressed,
        builder: (context, absorbing, child) => AbsorbPointer(absorbing: absorbing, child: child),
        child: CanvasPressScope(entry: target, child: child),
      ),
    ),
  );
}

/// Presses its child at the [closest] point of its line when a press just misses it.
class _ClickMargin extends SingleChildRenderObjectWidget {
  const _ClickMargin({required this.closest, super.child, super.key});

  final Offset? Function(Offset position) closest;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderClickMargin(closest);
}

class _RenderClickMargin extends RenderProxyBox {
  _RenderClickMargin(this.closest);

  final Offset? Function(Offset position) closest;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (super.hitTest(result, position: position)) return true;
    final point = closest(position);
    if (point == null) return false;
    // A box does not count its own right and bottom edge.
    final inside = Offset(point.dx.clamp(0, size.width - 1e-6), point.dy.clamp(0, size.height - 1e-6));
    return super.hitTest(result, position: inside);
  }
}

class _CanvasElementHost extends StatelessWidget {
  const _CanvasElementHost({
    required this.session,
    required this.modifierPressed,
    required this.onPointerDown,
    required this.child,
  });

  final EditorSession session;
  final ValueListenable<bool> modifierPressed;
  final ValueChanged<PointerDownEvent> onPointerDown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        if (session.tool == CanvasTool.select) {
          onPointerDown(event);
        }
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([session.toolListenable, modifierPressed]),
        builder: (context, child) => _ShapedAbsorbPointer(
          absorbing: session.tool != CanvasTool.select || modifierPressed.value,
          child: child,
        ),
        child: child,
      ),
    );
  }
}

/// Absorbs pointers only where [child] actually hits, instead of its whole box.
class _ShapedAbsorbPointer extends AbsorbPointer {
  const _ShapedAbsorbPointer({required super.absorbing, super.child});

  @override
  RenderAbsorbPointer createRenderObject(BuildContext context) => _RenderShapedAbsorbPointer(absorbing: absorbing);
}

class _RenderShapedAbsorbPointer extends RenderAbsorbPointer {
  _RenderShapedAbsorbPointer({super.absorbing});

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => absorbing
      ? child?.hitTest(BoxHitTestResult(), position: position) ?? false
      : super.hitTest(result, position: position);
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
  Animation<double> animation, {
  Alignment alignment = Alignment.centerLeft,
}) {
  return FadeTransition(
    opacity: animation,
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
      alignment: alignment,
      child: child,
    ),
  );
}
