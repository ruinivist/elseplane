// Renders and resizes a persisted canvas text tool element.
// Used by the canvas element stack for text display and editing.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_editor.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_preview.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_press.dart';
import 'package:elseplane/canvas/editor/widgets/selection_ring.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Creation defaults ----------

const textNodeDefaultWidth = 420.0;
const textNodeDefaultHeight = 220.0;

const _padding = EdgeInsets.all(24);

// ---------- Text tool ----------

/// Switches a text element between Markdown editing and preview surfaces.
/// Used by the canvas element stack with resize and selection chrome.
class TextElementView extends StatefulWidget {
  const TextElementView({
    required this.resources,
    required this.data,
    required this.selected,
    required this.onActivate,
    required this.onEdit,
    required this.onMove,
    this.onInteract,
    this.onChangeEnd,
    this.blurEnabled = true,
    super.key,
  });

  final TextEditorResources resources;
  final TextElementData data;
  final bool selected;
  final bool blurEnabled;
  final VoidCallback onActivate;
  final VoidCallback onEdit;
  final VoidCallback? onInteract;
  final ValueChanged<Offset> onMove;
  final VoidCallback? onChangeEnd;

  @override
  State<TextElementView> createState() => _TextElementViewState();
}

class _TextElementViewState extends State<TextElementView> {
  Offset? _dragPosition;

  @override
  Widget build(BuildContext context) {
    final model = widget.resources;
    final data = widget.data;
    final selected = widget.selected;
    final theme = BTheme.of(context);
    final colors = theme.colors;
    return Material(
      // Material would fade its default text style into a new theme.
      animationDuration: Duration.zero,
      type: MaterialType.transparency,
      child: ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final transparent = data.style.background == BlockBackgroundKind.transparent;
          final glass = data.style.background == BlockBackgroundKind.glass;
          final fontSize = data.style.fontSize ?? defaultTextFontSize;
          final body = model.editing
              ? TextMarkdownEditor(
                  field: model.field,
                  fontSize: fontSize,
                  padding: _padding,
                  hintText: 'Type something...',
                  onInteract: widget.onInteract,
                )
              : CanvasBodyGesture(
                  key: const ValueKey('text-markdown-preview-surface'),
                  onTap: widget.onEdit,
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
                  child: SingleChildScrollView(
                    controller: model.field.scrollController,
                    padding: _padding,
                    child: data.markdown.isEmpty
                        ? Align(
                            key: const ValueKey('text-markdown-preview'),
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Click to edit',
                              style: textFontStyle(
                                data.style.fontFamily,
                                TextStyle(fontSize: fontSize, color: colors.secondary),
                              ),
                            ),
                          )
                        : TextMarkdownPreview(
                            source: data.markdown,
                            images: model.field.images,
                            fontFamily: data.style.fontFamily,
                            fontSize: fontSize,
                            color: data.style.color?.resolve(colors),
                            onActivate: widget.onActivate,
                          ),
                  ),
                );
          final configuredBody = ScrollConfiguration(
            behavior: const _TextBlockScrollBehavior(),
            child: body,
          );
          final surfaceBody = SizedBox.fromSize(
            size: data.size,
            child: Scrollbar(
              controller: model.field.scrollController,
              thumbVisibility: true,
              child: configuredBody,
            ),
          );
          final surface = Material(
            // Material would fade its edge and shadow into a new theme.
            animationDuration: Duration.zero,
            key: const ValueKey('text-block-surface'),
            type: transparent ? MaterialType.transparency : MaterialType.canvas,
            color: transparent ? null : colors.surface,
            elevation: transparent ? 0 : BGeo.elevationLow,
            shadowColor: colors.shadow,
            shape: RoundedRectangleBorder(
              borderRadius: BGeo.radiusLarge,
              side: transparent && !model.editing ? BorderSide.none : BorderSide(color: colors.divider),
            ),
            child: surfaceBody,
          );
          return Semantics(
            container: true,
            selected: selected,
            child: SelectionRing(
              outline: selected ? (size) => Path()..addRRect(BGeo.radiusLarge.toRRect(Offset.zero & size)) : null,
              child: glass
                  ? Surface(
                      key: const ValueKey('text-block-surface'),
                      blurEnabled: widget.blurEnabled,
                      child: surfaceBody,
                    )
                  : surface,
            ),
          );
        },
      ),
    );
  }
}

// ---------- Scrolling ----------

class _TextBlockScrollBehavior extends MaterialScrollBehavior {
  const _TextBlockScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;
}
