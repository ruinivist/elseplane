// Provides minimal, syntax-highlighted code blocks with inline editing controls.
// Used by the canvas code tool and element renderer.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_clipboard.dart';
import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/code/code_language.dart';
import 'package:elseplane/canvas/editor/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/selection_ring.dart';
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
    required this.showControls,
    required this.onActivate,
    required this.onEdit,
    required this.onMove,
    required this.onChangeBoundary,
    this.onInteract,
    this.onOptionPointerDown,
    this.canHandlePointer,
    this.blurEnabled = true,
    super.key,
  });

  final CodeEditorResources resources;
  final CodeElementData data;
  final bool selected;
  final bool showControls;
  final bool blurEnabled;
  final VoidCallback onActivate;
  final VoidCallback onEdit;
  final VoidCallback? onInteract;
  final ValueChanged<Offset> onMove;
  final VoidCallback onChangeBoundary;
  final ValueChanged<PointerDownEvent>? onOptionPointerDown;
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

  Future<void> _paste({bool intoTitle = false}) async {
    try {
      await widget.resources.paste(intoTitle: intoTitle);
    } on Object {
      if (!mounted) return;
      context.read<NotificationController>().showError('Could not paste code');
    }
  }

  void _handlePreviewPointerDown(PointerDownEvent event, EditorField field) {
    if (widget.resources.openField == field || widget.canHandlePointer?.call(event) == false) return;
    if (event.buttons != kPrimaryButton || _previewPointer != null) return;
    _previewPointer = event.pointer;
    _previewPointerStart = event.position;
    _previewPointerPosition = event.position;
    _previewDragSlop = computePanSlop(
      event.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    _previewDragging = false;
  }

  void _handlePreviewPointerMove(PointerMoveEvent event) {
    if (event.pointer != _previewPointer) return;
    if (widget.canHandlePointer?.call(event) == false || !_hasPreviewPress(event.pointer)) {
      _clearPreviewPointer();
      return;
    }
    final start = _previewPointerStart!;
    final previous = _previewPointerPosition!;
    if (!_previewDragging) {
      if ((event.position - start).distance <= _previewDragSlop) return;
      _previewDragging = true;
      widget.onMove(event.position - start);
    } else {
      widget.onMove(event.position - previous);
    }
    // re_editor still performs text-selection drags while read-only.
    // Collapse that transient selection after every canvas drag update.
    widget.resources.controller.cancelSelection();
    _previewPointerPosition = event.position;
  }

  void _handlePreviewPointerUp(PointerUpEvent event, EditorField field, VoidCallback onClick) {
    if (event.pointer != _previewPointer) {
      if (widget.resources.openField == field) widget.onInteract?.call();
      return;
    }
    final dragging = _previewDragging;
    final accepted = _hasPreviewPress(event.pointer);
    _clearPreviewPointer();
    if (widget.canHandlePointer?.call(event) == false || !accepted) return;
    if (dragging) {
      widget.onChangeBoundary();
      widget.resources.controller.cancelSelection();
    } else {
      onClick();
    }
  }

  void _handlePreviewPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _previewPointer) return;
    _clearPreviewPointer();
    if (widget.canHandlePointer?.call(event) == false) return;
    widget.resources.controller.cancelSelection();
  }

  void _clearPreviewPointer() {
    _previewPointer = null;
    _previewPress = null;
    _previewPointerStart = null;
    _previewPointerPosition = null;
    _previewDragging = false;
  }

  bool _hasPreviewPress(int pointer) {
    final scope = CanvasPressScope.read(context);
    if (scope == null) return true;
    return (_previewPress ??= scope.entry.bindPress(pointer))?.current == true;
  }

  Widget _previewInteraction(
    Widget child, {
    required EditorField field,
    required VoidCallback onClick,
    required Key key,
  }) {
    return Listener(
      key: key,
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _handlePreviewPointerDown(event, field),
      onPointerMove: _handlePreviewPointerMove,
      onPointerUp: (event) => _handlePreviewPointerUp(event, field, onClick),
      onPointerCancel: _handlePreviewPointerCancel,
      child: child,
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
        final codeStyle = theme.typo.code.copyWith(color: colors.text);
        final background = _codeSurfaceColor(colors, widget.data);
        final transparent = widget.data.background == BlockBackgroundKind.transparent;
        final card = widget.data.background == BlockBackgroundKind.card;
        final editing = model.openField == EditorField.source;
        final border = _codeSurfaceBorder(colors, widget.data, editing: model.editing);
        final showTitle = widget.showControls || widget.data.title.trim().isNotEmpty;
        final titleTab = BlockTitleTab(
          kind: 'code',
          field: EditorField.title,
          controller: model.titleController,
          focusNode: model.titleFocusNode,
          size: widget.data.size,
          glass: widget.data.background == BlockBackgroundKind.glass,
          color: background,
          border: border,
          editing: model.openField == EditorField.title,
          finishEditing: model.finishEditing,
          onPaste: () => unawaited(_paste(intoTitle: true)),
        );
        final codeBody = Stack(
          children: [
            Positioned.fill(
              child: CanvasFieldRegion(
                field: EditorField.source,
                child: _previewInteraction(
                  key: const ValueKey('code-block-preview-surface'),
                  field: EditorField.source,
                  onClick: widget.onEdit,
                  CodeEditor(
                    // re_editor 0.10.0 keeps drawn lines when only their color changes, so a new theme needs a new editor.
                    key: ValueKey(colors.text),
                    controller: model.controller,
                    scrollController: model.scrollController,
                    focusNode: model.focusNode,
                    autofocus: false,
                    // re_editor's own scrollbar ignores the theme.
                    scrollbarBuilder: (context, child, details) => Scrollbar(
                      controller: details.controller,
                      thumbVisibility: details.direction == AxisDirection.down,
                      child: child,
                    ),
                    // Enabling wrapping reintroduces re_editor 0.10.0's scroll jump after culling.
                    wordWrap: false,
                    shortcutsActivatorsBuilder: const _CodeShortcuts(),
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
                      textColor: colors.text,
                      backgroundColor: Colors.transparent,
                      cursorColor: colors.accent,
                      selectionColor: colors.selection,
                      codeTheme: widget.data.language.theme(theme.syntaxTheme),
                    ),
                    indicatorBuilder: widget.data.showLineNumbers
                        ? (context, controller, chunkController, notifier) => ColoredBox(
                            key: const ValueKey('code-line-numbers'),
                            color: card ? colors.inset : Colors.transparent,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: DefaultCodeLineNumber(
                                controller: controller,
                                notifier: notifier,
                                minNumberCount: 1,
                                textStyle: codeStyle.copyWith(color: colors.secondary),
                                focusedTextStyle: codeStyle.copyWith(color: colors.strong),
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
                ignoring: !widget.showControls,
                child: AnimatedSwitcher(
                  duration: BMotion.quick,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  transitionBuilder: _codeControlTransition,
                  child: widget.showControls
                      ? Listener(
                          onPointerDown: widget.onOptionPointerDown,
                          child: SearchableSelect<CodeLanguage>(
                            key: const ValueKey('code-language-picker'),
                            value: widget.data.language,
                            preferredValues: CodeLanguage.values,
                            searchHint: 'Search languages…',
                            onMenuPointerDown: widget.onOptionPointerDown,
                            options: [
                              for (final language in CodeLanguage.values)
                                SelectOption(value: language, label: language.label),
                            ],
                            filled: false,
                            onChanged: (language) {
                              model.session.editOption<CodeElementData>(
                                model.data.id,
                                (code) => code.copyWith(language: language),
                              );
                              model.focusOpenField();
                            },
                          ),
                        )
                      : const SizedBox(key: ValueKey('code-language-picker-hidden')),
                ),
              ),
            ),
          ],
        );
        return Semantics(
          container: true,
          selected: widget.selected,
          onTap: CanvasPressScope.of(context)?.onSemanticTap,
          child: SelectionRing(
            outline: widget.selected
                ? titledBlockOutline(
                    context,
                    showTitle: showTitle,
                    title: widget.data.title,
                    borderWidth: border.width,
                  )
                : null,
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
                          duration: widget.data.title.trim().isEmpty ? BMotion.quick : Duration.zero,
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeOutCubic,
                          transitionBuilder: _codeControlTransition,
                          child: showTitle
                              ? _previewInteraction(
                                  titleTab,
                                  key: const ValueKey('code-title-preview-surface'),
                                  field: EditorField.title,
                                  onClick: widget.onActivate,
                                )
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
                                  blurEnabled: widget.blurEnabled,
                                  borderRadius: BGeo.radiusMedium,
                                  child: codeBody,
                                )
                              : Material(
                                  // Material would fade its edge and shadow into a new theme.
                                  animationDuration: Duration.zero,
                                  key: const ValueKey('code-block-surface'),
                                  type: transparent ? MaterialType.transparency : MaterialType.canvas,
                                  color: transparent ? null : background,
                                  elevation: card ? BGeo.elevationLow : 0,
                                  shadowColor: colors.shadow,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BGeo.radiusMedium,
                                    side: border,
                                  ),
                                  // Clips the content only, because clipping the edge too fades its corners.
                                  child: ClipRRect(borderRadius: BGeo.radiusMedium, child: codeBody),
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
          ),
        );
      },
    );
  }
}

// Provides the code tool's compact title, language, and settings controls.
// Used internally by code rendering and by the settings panel.

// ---------- Geometry ----------

const _codeControlInset = 8.0;
const _codeEditorPadding = 10.0;

Widget _codeControlTransition(Widget child, Animation<double> animation) {
  return FadeTransition(
    opacity: animation,
    child: SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero).animate(animation),
      child: child,
    ),
  );
}

// ---------- Keys ----------

class _CodeShortcuts extends DefaultCodeShortcutsActivatorsBuilder {
  const _CodeShortcuts();

  @override
  List<ShortcutActivator>? build(CodeShortcutType type) => type == CodeShortcutType.redo
      ? [...?super.build(type), const SingleActivator(LogicalKeyboardKey.keyY, control: true)]
      : super.build(type);
}

// ---------- Backgrounds ----------

Color _codeSurfaceColor(BColors colors, CodeElementData data) {
  return data.background == BlockBackgroundKind.transparent ? Colors.transparent : colors.surface;
}

BorderSide _codeSurfaceBorder(BColors colors, CodeElementData data, {required bool editing}) {
  if (data.background == BlockBackgroundKind.transparent && !editing) return BorderSide.none;
  return BorderSide(color: colors.divider);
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
        pasteIntoField(titleController, text, singleLine: true);
      } else {
        controller.replaceSelection(text);
      }
    } on Object {
      if (!attached) return;
      rethrow;
    }
  }
}
