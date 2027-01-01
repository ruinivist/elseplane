// Retains code controllers and synchronizes accepted editor snapshots.
// Used by code views, clipboard insertion, and editing controls.

import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/element_resources.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/ui/common/retained_scroll_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:re_editor/re_editor.dart';

// ---------- Resources ----------

/// Owns code editor controllers and keeps them synchronized with element data.
/// Used by code block rendering and canvas persistence.
class CodeEditorResources extends ElementResources<CodeElementData> {
  // ---------- Construction ----------

  CodeEditorResources(EditorSession session, CodeElementData data) : super(session, data) {
    controller.text = data.source;
    controller.addListener(_syncSource);
    focusNode.canRequestFocus = openField == EditorField.source;
    titleController = TextEditingController(text: data.title)..addListener(_syncTitle);
  }

  final controller = CodeLineEditingController(options: const CodeLineOptions(indentSize: 4));
  late final TextEditingController titleController;
  // Focus alone decides whether the source accepts typing. re_editor takes focus on any press, and turning off
  // its readOnly while focused would start neither the caret nor the keyboard.
  final focusNode = FocusNode(canRequestFocus: false);
  final titleFocusNode = FocusNode();
  final scrollController = CodeScrollController(
    verticalScroller: RetainedScrollController(),
    horizontalScroller: RetainedScrollController(),
  );

  // ---------- Editing ----------

  @override
  late final fields = {EditorField.source: focusNode, EditorField.title: titleFocusNode};

  // ---------- Geometry and language ----------

  @override
  Offset get canvasPosition {
    // The title extends above the body without moving its rotation center.
    const halfTitle = elementTitleHeight / 2;
    return data.position +
        Offset(
          math.sin(rotation) * halfTitle,
          -halfTitle - math.cos(rotation) * halfTitle,
        );
  }

  @override
  Size get canvasSize => Size(size.width, size.height + elementTitleHeight);

  Size get size => data.size;

  double get rotation => data.rotation;
  CodeLanguage get language => data.language;
  String get title => data.title;
  BlockBackgroundKind get background => data.background;
  bool get showLineNumbers => data.showLineNumbers;

  // ---------- Synchronization ----------

  @override
  void synchronizeData(CodeElementData previous, {required bool restored}) {
    focusNode.canRequestFocus = openField == EditorField.source;
    if (openField != EditorField.source) controller.cancelSelection();
    if (controller.text != data.source) {
      controller.text = data.source;
      controller.clearHistory();
    }
    if (titleController.text != data.title) titleController.text = data.title;
  }

  void _syncTitle() {
    if (attached) session.setCodeTitle(data.id, titleController.text);
  }

  void _syncSource() {
    if (!attached || data.source == controller.text) return;
    session.setCodeSource(data.id, controller.text);
  }

  // ---------- Lifecycle ----------

  @override
  void dispose() {
    controller
      ..removeListener(_syncSource)
      ..dispose();
    titleController
      ..removeListener(_syncTitle)
      ..dispose();
    focusNode.dispose();
    titleFocusNode.dispose();
    scrollController
      ..verticalScroller.dispose()
      ..horizontalScroller.dispose()
      ..dispose();
    super.dispose();
  }
}
