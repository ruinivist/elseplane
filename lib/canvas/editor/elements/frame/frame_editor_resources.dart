// Retains native text editing state for a persisted frame name.
// Owned by CanvasView across lazy culling.

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/element_resources.dart';
import 'package:elseplane/canvas/geometry/frame_geometry.dart';
import 'package:flutter/widgets.dart';

// ---------- Resources ----------

class FrameEditorResources extends ElementResources<FrameElementData> {
  FrameEditorResources(EditorSession session, FrameElementData data) : super(session, data) {
    controller = TextEditingController(text: data.name)..addListener(_syncText);
  }

  late final TextEditingController controller;
  final FocusNode focusNode = FocusNode();

  bool get editing => attached && session.editing == (id: data.id, field: EditorField.frameName);

  @override
  Offset get canvasPosition => data.position;

  @override
  Size get canvasSize => data.size;

  (String, bool, TextStyle, TextScaler, TextDirection)? _tabKey;
  late double _tabWidth;

  double tabWidth(String title, bool locked, TextStyle style, TextScaler scaler, TextDirection direction) {
    final key = (title, locked, style, scaler, direction);
    if (key != _tabKey) {
      final width = TextPainter.computeWidth(
        text: TextSpan(text: title, style: style),
        maxLines: 1,
        textScaler: scaler,
        textDirection: direction,
      );
      _tabWidth = width.ceilToDouble() + frameTabPadding * 2 + (locked ? frameLockWidth : 0);
      _tabKey = key;
    }
    return _tabWidth;
  }

  void enterEditing() {
    if (!attached) return;
    controller.selection = TextSelection.collapsed(offset: controller.text.length);
    session.editField((id: data.id, field: EditorField.frameName));
  }

  void finishEditing() {
    if (!attached) return;
    if (session.editing == (id: data.id, field: EditorField.frameName)) session.editField(null);
    focusNode.unfocus();
  }

  @override
  void synchronizeData(FrameElementData previous, {required bool restored}) {
    if (controller.text == data.name) return;
    controller.value = TextEditingValue(
      text: data.name,
      selection: TextSelection.collapsed(offset: data.name.length),
    );
  }

  void _syncText() {
    if (!attached || data.name == controller.text) return;
    session.setFrameName(data.id, controller.text);
  }

  @override
  void dispose() {
    controller
      ..removeListener(_syncText)
      ..dispose();
    focusNode.dispose();
    super.dispose();
  }
}
