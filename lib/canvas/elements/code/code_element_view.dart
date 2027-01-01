// Provides minimal, syntax-highlighted code blocks with inline editing controls.
// Used by the canvas code tool and element renderer.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/elements/code_language.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/canvas_keys.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/widgets/block_title_tab.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:elseplane/canvas/widgets/selection_ring.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/paste_into_field.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:elseplane/ui/common/surface.dart';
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
    this.onInteract,
    this.onOptionPointerDown,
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
  final ValueChanged<PointerDownEvent>? onOptionPointerDown;

  @override
  State<CodeElementView> createState() => _CodeElementViewState();
}

class _CodeElementViewState extends State<CodeElementView> {
  // Moves the open editor to its new background. re_editor 0.10.0 throws if it is recreated while typing.
  final GlobalKey _bodyKey = GlobalKey();

  /// The press that the closed preview follows, until it ends or something interrupts it.
  PointerDownEvent? _previewDown;

  /// The accepted press, once the preview is being dragged.
  CanvasInputTarget? _previewDrag;

  /// A dragged block unmounts when it is scrolled away, and then never handles the release.
  @override
  void dispose() {
    _previewDown = null;
    // Canceling notifies widgets, which is not allowed while the tree is being unmounted.
    if (_previewDrag case final press?) WidgetsBinding.instance.addPostFrameCallback((_) => press.cancel());
    super.dispose();
  }

  Future<void> _paste({bool intoTitle = false}) async {
    try {
      await widget.resources.paste(intoTitle: intoTitle);
    } on Object {
      if (!mounted) return;
      context.read<NotificationController>().showError('Could not paste code');
    }
  }

  // re_editor handles pointers itself, so the closed preview cannot use CanvasBodyGesture.

  void _handlePreviewPointerDown(PointerDownEvent event, EditorField field) {
    if (widget.resources.openField == field || event.buttons != kPrimaryButton) return;
    // A finger down is not a press for the canvas, so it must not keep the mouse out.
    if (_previewDown case final down? when _bindPreview(down) != null) return;
    _previewDown = event;
    _previewDrag = null;
  }

  void _handlePreviewPointerMove(PointerMoveEvent event) {
    final down = _previewDown;
    if (event.pointer != down?.pointer) return;
    final press = _bindPreview(event);
    if (press == null) {
      _previewDown = null;
      return;
    }
    if (_previewDrag == null) {
      final slop = computePanSlop(event.kind, MediaQuery.maybeGestureSettingsOf(context));
      if ((event.position - down!.position).distance <= slop) return;
      _previewDrag = press;
    }
    press.moveTo(event.position);
    // re_editor still performs text-selection drags while read-only.
    // Collapse that transient selection after every canvas drag update.
    widget.resources.controller.cancelSelection();
  }

  void _handlePreviewPointerUp(PointerUpEvent event, EditorField field, VoidCallback onClick) {
    if (event.pointer != _previewDown?.pointer) {
      if (widget.resources.openField == field) widget.onInteract?.call();
      return;
    }
    _previewDown = null;
    final press = _bindPreview(event);
    if (press == null) return;
    if (_previewDrag != null) {
      press.finish();
      widget.resources.controller.cancelSelection();
    } else {
      onClick();
    }
  }

  void _handlePreviewPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _previewDown?.pointer) return;
    _previewDown = null;
    if (_bindPreview(event) != null) widget.resources.controller.cancelSelection();
  }

  /// The press as the canvas accepted it, or null once it no longer counts.
  CanvasInputTarget? _bindPreview(PointerEvent event) => CanvasPressScope.of(context).entry.bindPress(event.pointer);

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
        final transparent = widget.data.background == BlockBackgroundKind.transparent;
        final blurEnabled = widget.data.background == BlockBackgroundKind.glass && widget.blurEnabled;
        final editing = model.openField == EditorField.source;
        final border = _codeSurfaceBorder(colors, widget.data, editing: model.editing);
        final showTitle = widget.showControls || widget.data.title.trim().isNotEmpty;
        final titleTab = BlockTitleTab(
          kind: 'code',
          field: EditorField.title,
          controller: model.titleController,
          focusNode: model.titleFocusNode,
          size: widget.data.size,
          transparent: transparent,
          border: border,
          editing: model.openField == EditorField.title,
          finishEditing: model.finishEditing,
          onPaste: () => unawaited(_paste(intoTitle: true)),
        );
        final codeBody = Stack(
          key: _bodyKey,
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
                        ? (context, controller, chunkController, notifier) => Padding(
                            key: const ValueKey('code-line-numbers'),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: DefaultCodeLineNumber(
                              controller: controller,
                              notifier: notifier,
                              minNumberCount: 1,
                              textStyle: codeStyle.copyWith(color: colors.secondary),
                              focusedTextStyle: codeStyle.copyWith(color: colors.strong),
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
          onTap: CanvasPressScope.of(context).onSemanticTap,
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
                        enabled: blurEnabled,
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
                          child: !transparent
                              ? Surface(
                                  key: const ValueKey('code-block-surface'),
                                  blurEnabled: blurEnabled,
                                  borderRadius: BGeo.radiusMedium,
                                  child: codeBody,
                                )
                              : Material(
                                  // Material would fade its edge into a new theme.
                                  animationDuration: Duration.zero,
                                  key: const ValueKey('code-block-surface'),
                                  type: MaterialType.transparency,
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
  List<ShortcutActivator>? build(CodeShortcutType type) =>
      type == CodeShortcutType.redo ? [...?super.build(type), CanvasKeys.redoAlternative] : super.build(type);
}

// ---------- Backgrounds ----------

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
