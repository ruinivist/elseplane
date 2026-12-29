// Provides minimal, syntax-highlighted code blocks with inline editing controls.
// Used by the canvas code tool and element renderer.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/code/code_language.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/resize_handle.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/glass_surface.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:re_editor/re_editor.dart';

// ---------- Rendering ----------

/// Renders a movable preview or an editable code surface.
/// Used by the canvas element stack.
class CodeElementView extends StatefulWidget {
  const CodeElementView({
    required this.resources,
    required this.data,
    required this.selected,
    required this.active,
    required this.onEdit,
    required this.onMove,
    required this.onResize,
    required this.onChangeBoundary,
    this.onInteract,
    this.onControlPointerDown,
    this.canHandlePointer,
    this.blurEnabled = true,
    super.key,
  });

  final CodeEditorResources resources;
  final CodeElementData data;
  final bool selected;
  final bool active;
  final bool blurEnabled;
  final VoidCallback onEdit;
  final VoidCallback? onInteract;
  final ValueChanged<Offset> onMove;
  final ValueChanged<Offset> onResize;
  final VoidCallback onChangeBoundary;
  final ValueChanged<PointerDownEvent>? onControlPointerDown;
  final bool Function(PointerEvent event)? canHandlePointer;

  @override
  State<CodeElementView> createState() => _CodeElementViewState();
}

class _CodeElementViewState extends State<CodeElementView> {
  int? _previewPointer;
  CanvasInputTarget? _previewPress;
  Offset? _previewPointerStart;
  Offset? _previewPointerPosition;
  double _previewDragSlop = 0;
  bool _previewDragging = false;
  bool _previewEditing = false;

  Future<void> _paste({bool intoTitle = false}) async {
    try {
      await widget.resources.paste(intoTitle: intoTitle);
    } on Object {
      if (!mounted) return;
      context.read<NotificationController>().showError('Could not paste code');
    }
  }

  void _handlePreviewPointerDown(PointerDownEvent event) {
    if (widget.canHandlePointer?.call(event) == false) return;
    if (event.buttons != kPrimaryButton || _previewPointer != null) return;
    _previewPointer = event.pointer;
    _previewPointerStart = event.position;
    _previewPointerPosition = event.position;
    _previewDragSlop = computePanSlop(
      event.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    _previewDragging = false;
    _previewEditing = widget.resources.active;
  }

  void _handlePreviewPointerMove(PointerMoveEvent event) {
    if (event.pointer != _previewPointer) return;
    if (widget.canHandlePointer?.call(event) == false || !_hasPreviewPress(event.pointer)) {
      _clearPreviewPointer();
      return;
    }
    final start = _previewPointerStart!;
    final previous = _previewPointerPosition!;
    if (_previewEditing) {
      if (!_previewDragging && (event.position - start).distance > _previewDragSlop) {
        _previewDragging = true;
        widget.onInteract?.call();
      }
      return;
    }
    if (!_previewDragging) {
      if ((event.position - start).distance <= _previewDragSlop) return;
      _previewDragging = true;
      widget.resources.focusNode.unfocus();
      widget.onMove(event.position - start);
    } else {
      widget.onMove(event.position - previous);
    }
    // re_editor still performs text-selection drags while read-only.
    // Collapse that transient selection after every canvas drag update.
    widget.resources.controller.cancelSelection();
    _previewPointerPosition = event.position;
  }

  void _handlePreviewPointerUp(PointerUpEvent event) {
    if (event.pointer != _previewPointer) return;
    final dragging = _previewDragging;
    final editing = _previewEditing;
    final accepted = _hasPreviewPress(event.pointer);
    _clearPreviewPointer();
    if (widget.canHandlePointer?.call(event) == false || !accepted) return;
    if (editing) {
      if (!dragging) widget.onInteract?.call();
      return;
    }
    if (dragging) {
      widget.onChangeBoundary();
      widget.resources
        ..focusNode.unfocus()
        ..controller.cancelSelection();
    } else {
      widget.onEdit();
    }
  }

  void _handlePreviewPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _previewPointer) return;
    final editing = _previewEditing;
    _clearPreviewPointer();
    if (editing || widget.canHandlePointer?.call(event) == false) return;
    widget.resources
      ..focusNode.unfocus()
      ..controller.cancelSelection();
  }

  void _clearPreviewPointer() {
    _previewPointer = null;
    _previewPress = null;
    _previewPointerStart = null;
    _previewPointerPosition = null;
    _previewDragging = false;
    _previewEditing = false;
  }

  bool _hasPreviewPress(int pointer) {
    final scope = CanvasPressScope.read(context);
    if (scope == null) return true;
    return (_previewPress ??= scope.entry.bindPress(pointer))?.current == true;
  }

  Widget _previewInteraction(Widget editor, {Key? key}) {
    return Listener(
      key: key ?? const ValueKey('code-block-preview-surface'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePreviewPointerDown,
      onPointerMove: _handlePreviewPointerMove,
      onPointerUp: _handlePreviewPointerUp,
      onPointerCancel: _handlePreviewPointerCancel,
      child: editor,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.resources,
      builder: (context, _) {
        final model = widget.resources;
        final theme = BTheme.of(context);
        final colors = theme.colors;
        final codeStyle = theme.typo.code.copyWith(color: colors.textPrimary);
        final background = _codeSurfaceColor(colors, widget.data, widget.selected, widget.active);
        final transparent = widget.data.background == BlockBackgroundKind.transparent;
        final card = widget.data.background == BlockBackgroundKind.card;
        final editing = widget.active;
        final showTitle = editing || widget.data.title.trim().isNotEmpty;
        final titleTab = BlockTitleTab(
          kind: 'code',
          controller: model.titleController,
          focusNode: model.titleFocusNode,
          size: widget.data.size,
          glass: widget.data.background == BlockBackgroundKind.glass,
          selected: widget.selected,
          color: background,
          border: _codeSurfaceBorder(colors, widget.data, widget.selected, widget.active),
          editing: editing,
          onInteract: widget.onInteract,
          onPaste: () => unawaited(_paste(intoTitle: true)),
        );
        final codeBody = Stack(
          children: [
            Positioned.fill(
              child: CanvasFieldRegion(
                field: EditorField.source,
                child: _previewInteraction(
                  CodeEditor(
                    controller: model.controller,
                    scrollController: model.scrollController,
                    focusNode: model.focusNode,
                    autofocus: false,
                    // Enabling wrapping reintroduces re_editor 0.10.0's scroll jump after culling.
                    wordWrap: false,
                    readOnly: !editing,
                    shortcutOverrideActions: editing
                        ? {
                            CodeShortcutPasteIntent: CallbackAction<CodeShortcutPasteIntent>(
                              onInvoke: (_) {
                                if (!model.controller.isComposing) unawaited(_paste());
                                return null;
                              },
                            ),
                          }
                        : null,
                    showCursorWhenReadOnly: false,
                    padding: const EdgeInsets.fromLTRB(
                      _codeEditorPadding,
                      _codeEditorPadding,
                      _codeEditorPadding,
                      _codeEditorPadding,
                    ),
                    style: CodeEditorStyle(
                      fontFamily: codeStyle.fontFamily,
                      fontFamilyFallback: codeStyle.fontFamilyFallback,
                      fontSize: codeStyle.fontSize,
                      fontHeight: codeStyle.height,
                      textColor: colors.textPrimary,
                      backgroundColor: Colors.transparent,
                      cursorColor: colors.accent,
                      selectionColor: colors.accentSubtle,
                      codeTheme: widget.data.language.theme(theme.syntaxTheme),
                    ),
                    indicatorBuilder: widget.data.showLineNumbers
                        ? (context, controller, chunkController, notifier) => ColoredBox(
                            key: const ValueKey('code-line-numbers'),
                            color: card ? colors.surfaceSubtle : Colors.transparent,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: DefaultCodeLineNumber(
                                controller: controller,
                                notifier: notifier,
                                minNumberCount: 1,
                                textStyle: codeStyle.copyWith(color: colors.textMuted),
                                focusedTextStyle: codeStyle.copyWith(color: colors.textSecondary),
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
            ),
            Positioned(
              right: _codeControlInset,
              top: _codeControlInset,
              child: IgnorePointer(
                ignoring: !editing,
                child: AnimatedSwitcher(
                  duration: _codeControlAnimationDuration,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  transitionBuilder: _codeControlTransition,
                  child: editing
                      ? SearchableSelect<CodeLanguage>(
                          key: const ValueKey('code-language-picker'),
                          value: widget.data.language,
                          preferredValues: CodeLanguage.values,
                          searchHint: 'Search languages…',
                          onMenuPointerDown: widget.onControlPointerDown,
                          options: [
                            for (final language in CodeLanguage.values)
                              SelectOption(value: language, label: language.label),
                          ],
                          showBorder: false,
                          onChanged: (language) {
                            widget.onChangeBoundary();
                            model.session.setCodeLanguage(model.data.id, language);
                            widget.onChangeBoundary();
                          },
                        )
                      : const SizedBox(key: ValueKey('code-language-picker-hidden')),
                ),
              ),
            ),
            if (editing && !model.locked)
              Positioned(
                right: 0,
                bottom: 0,
                child: ResizeHandle(
                  key: const ValueKey('code-block-resize-handle'),
                  semanticLabel: 'Resize code block',
                  onPointerDown: widget.onControlPointerDown,
                  gestures: canvasScaleGestures(
                    context,
                    (details) => widget.onResize(details.focalPointDelta),
                    (_) => widget.onChangeBoundary(),
                  ),
                ),
              ),
          ],
        );
        return Semantics(
          container: true,
          selected: widget.selected,
          child: SizedBox.fromSize(
            size: model.canvasSize,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: elementTitleHeight,
                  child: IgnorePointer(
                    ignoring: !showTitle,
                    child: BlockTitleBlur(
                      enabled: widget.blurEnabled,
                      child: AnimatedSwitcher(
                        duration: widget.data.title.trim().isEmpty ? _codeControlAnimationDuration : Duration.zero,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeOutCubic,
                        transitionBuilder: _codeControlTransition,
                        child: showTitle
                            ? editing
                                  ? CanvasFieldRegion(field: EditorField.title, child: titleTab)
                                  : _previewInteraction(titleTab, key: const ValueKey('code-title-preview-surface'))
                            : const SizedBox(key: ValueKey('code-title-hidden')),
                      ),
                    ),
                  ),
                ),
                SizedBox.fromSize(
                  size: widget.data.size,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: widget.data.background == BlockBackgroundKind.glass
                            ? GlassSurface(
                                key: const ValueKey('code-block-surface'),
                                selected: widget.selected,
                                blurEnabled: widget.blurEnabled,
                                borderRadius: theme.geo.radiusMedium,
                                child: codeBody,
                              )
                            : Material(
                                key: const ValueKey('code-block-surface'),
                                type: transparent && !widget.selected ? MaterialType.transparency : MaterialType.canvas,
                                color: transparent && !widget.selected ? null : background,
                                elevation: card ? theme.geo.elevationLow : 0,
                                shadowColor: colors.shadow,
                                shape: RoundedRectangleBorder(
                                  borderRadius: theme.geo.radiusMedium,
                                  side: _codeSurfaceBorder(colors, widget.data, widget.selected, widget.active),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: codeBody,
                              ),
                      ),
                      if (!editing)
                        // re_editor hardcodes a text cursor in its code-field renderer.
                        // Keep inactive blocks on the normal canvas pointer instead.
                        const Positioned.fill(
                          child: MouseRegion(
                            cursor: SystemMouseCursors.basic,
                            opaque: false,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// Provides the code tool's compact title, language, and settings controls.
// Used internally by code rendering and by the active-element settings panel.

// ---------- Geometry ----------

const _codeControlInset = 8.0;
const _codeEditorPadding = 10.0;
const _codeControlAnimationDuration = Duration(milliseconds: 220);

Widget _codeControlTransition(Widget child, Animation<double> animation) {
  return FadeTransition(
    opacity: animation,
    child: SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero).animate(animation),
      child: child,
    ),
  );
}

// ---------- Backgrounds ----------

Color _codeSurfaceColor(BColors colors, CodeElementData data, bool selected, bool active) {
  if (selected) return colors.accentSoft;
  return data.background == BlockBackgroundKind.transparent ? Colors.transparent : colors.surface;
}

BorderSide _codeSurfaceBorder(BColors colors, CodeElementData data, bool selected, bool active) {
  if (selected) return BorderSide(color: colors.accent, width: 2);
  if (data.background == BlockBackgroundKind.transparent && !active) return BorderSide.none;
  return BorderSide(
    color: colors.borderSubtle,
  );
}

// ---------- Clipboard edits ----------

extension CodeClipboardEdits on CodeEditorResources {
  Future<void> paste({bool intoTitle = false}) async {
    try {
      final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
      if (!attached) return;
      final text = clipboard?.text;
      if (text == null || text.isEmpty) return;
      if (intoTitle) {
        final value = titleController.value;
        final selection = value.selection.isValid
            ? value.selection
            : TextSelection.collapsed(offset: value.text.length);
        titleController.value = FilteringTextInputFormatter.singleLineFormatter.formatEditUpdate(
          value,
          value
              .replaced(selection, text)
              .copyWith(
                selection: TextSelection.collapsed(offset: selection.start + text.length),
              ),
        );
      } else {
        controller.replaceSelection(text);
      }
    } on Object {
      if (!attached) return;
      rethrow;
    }
  }
}
