// Provides Markdown source entry for Text blocks and shape labels.
// Used while either is open for typing.

import 'dart:async';

import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_field.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:super_clipboard/super_clipboard.dart';

// ---------- Editor ----------

/// Renders the focused Markdown source editor and handles rich paste data.
class TextMarkdownEditor extends StatefulWidget {
  const TextMarkdownEditor({
    required this.field,
    required this.fontSize,
    this.color,
    this.centered = false,
    this.padding = EdgeInsets.zero,
    this.hintText,
    this.onInteract,
    super.key,
  });

  final TextMarkdownField field;
  final double fontSize;

  /// Null means the theme's color.
  final Color? color;
  final bool centered;
  final EdgeInsets padding;
  final String? hintText;
  final VoidCallback? onInteract;

  @override
  State<TextMarkdownEditor> createState() => _TextMarkdownEditorState();
}

class _TextMarkdownEditorState extends State<TextMarkdownEditor> {
  // ---------- State ----------

  ClipboardEvents? get _events => ClipboardEvents.instance;

  // ---------- Lifecycle ----------

  @override
  void initState() {
    super.initState();
    _events?.registerPasteEventListener(_onWebPaste);
  }

  @override
  void dispose() {
    _events?.unregisterPasteEventListener(_onWebPaste);
    super.dispose();
  }

  // ---------- Event handlers ----------

  void _onWebPaste(ClipboardReadEvent event) {
    if (!widget.field.focusNode.hasFocus) return;
    unawaited(_paste(event.getClipboardReader()));
  }

  Future<void> _paste(Future<ClipboardReader> readerFuture) async {
    try {
      await widget.field.paste(readerFuture);
    } on Object catch (error) {
      if (!mounted) return;
      context.read<NotificationController>().showError(
        error is AttachmentTooLarge ? 'File exceeds $attachmentMaximumLabel' : 'Could not paste image',
      );
    }
  }

  KeyEventResult _handleFormattingShortcut(FocusNode _, KeyEvent event) {
    final delimiter = switch (event.logicalKey) {
      LogicalKeyboardKey.keyB => '**',
      LogicalKeyboardKey.keyI => '*',
      _ => null,
    };
    if (delimiter == null) return KeyEventResult.ignored;
    final macOS = Theme.of(context).platform == TargetPlatform.macOS;
    final shortcut = SingleActivator(event.logicalKey, control: !macOS, meta: macOS, includeRepeats: false);
    if (!shortcut.accepts(event, HardwareKeyboard.instance)) return KeyEventResult.ignored;

    final field = widget.field;
    if (!field.resources.editing || !field.focusNode.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final value = field.controller.value;
    final selection = value.selection;
    if (value.composing.isValid || !selection.isValid || selection.isCollapsed || selection.end > value.text.length) {
      return KeyEventResult.ignored;
    }

    final start = selection.start;
    final end = selection.end;
    field.controller.value = value.copyWith(
      text: value.text.replaceRange(start, end, '$delimiter${value.text.substring(start, end)}$delimiter'),
      selection: selection.copyWith(
        baseOffset: selection.baseOffset + delimiter.length,
        extentOffset: selection.extentOffset + delimiter.length,
      ),
    );
    return KeyEventResult.handled;
  }

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final colors = theme.colors;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _handleFormattingShortcut,
      child: CanvasFieldRegion(
        field: EditorField.markdown,
        onPaste: () {
          final clipboard = SystemClipboard.instance;
          if (clipboard != null) unawaited(_paste(clipboard.read()));
        },
        child: TextField(
          key: const ValueKey('text-markdown-editor'),
          contextMenuBuilder: null,
          onTap: widget.onInteract,
          onTapAlwaysCalled: true,
          controller: widget.field.controller,
          focusNode: widget.field.focusNode,
          scrollController: widget.field.scrollController,
          expands: true,
          maxLines: null,
          textAlign: widget.centered ? TextAlign.center : TextAlign.start,
          textAlignVertical: widget.centered ? TextAlignVertical.center : null,
          cursorColor: colors.accent,
          decoration: InputDecoration(
            border: InputBorder.none,
            filled: false,
            contentPadding: widget.padding,
            hintText: widget.hintText,
            maintainHintSize: false,
            hintStyle: theme.typo.code.copyWith(color: colors.secondary, fontSize: widget.fontSize),
            floatingLabelBehavior: FloatingLabelBehavior.never,
          ),
          style: theme.typo.code.copyWith(color: widget.color ?? colors.text, fontSize: widget.fontSize),
        ),
      ),
    );
  }
}
