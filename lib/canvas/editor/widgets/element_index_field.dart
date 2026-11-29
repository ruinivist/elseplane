import 'package:elseplane/canvas/editor/canvas_input.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class ElementIndexField extends StatefulWidget {
  const ElementIndexField({required this.input, required this.id, super.key});

  final CanvasInput input;
  final String id;

  @override
  State<ElementIndexField> createState() => _ElementIndexFieldState();
}

class _ElementIndexFieldState extends State<ElementIndexField> {
  late final CanvasInput _input = widget.input;
  late final EditorSession _session = _input.session;
  late final String _id = widget.id;
  late final Object? _lifetime = _session.elementLifetime(_id);
  late final VoidCallback _complete = _applyAndLeave;
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _draftOpen = false;
  bool _retired = false;

  bool get _targetLive => _session.isLive && _lifetime != null && identical(_session.elementLifetime(_id), _lifetime);
  bool get _active => !_retired && _targetLive && _session.activeId == _id && _input.enabled();

  @override
  void initState() {
    super.initState();
    _syncLabel();
    _session.addListener(_sessionChanged);
    _focus.addListener(_focusChanged);
  }

  void _syncLabel() {
    if (!_targetLive) return;
    final label = _session.elementIndexLabel(_id) ?? '';
    if (_controller.text != label) _controller.text = label;
  }

  void _sessionChanged() {
    if (!_retired && (!_targetLive || _session.activeId != _id)) {
      setState(() => _retired = true);
    }
    if (!_focus.hasFocus) _syncLabel();
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      if (!_active) return;
      _draftOpen = true;
      _input.applyOptionsDraft = _complete;
      final editing = _session.editing;
      if (editing?.id == _id && (editing?.field == EditorField.markdown || editing?.field == EditorField.shapeText)) {
        _session.editField(null);
      }
    } else {
      _retireCallback();
      _apply();
      _syncLabel();
    }
  }

  void _retireCallback() {
    if (identical(_input.applyOptionsDraft, _complete)) _input.applyOptionsDraft = null;
  }

  void _apply() {
    if (!_draftOpen) return;
    _draftOpen = false;
    if (_targetLive) _session.setElementIndexLabel(_id, _controller.text);
  }

  void _applyAndLeave() {
    _apply();
    _focus.unfocus();
  }

  @override
  void dispose() {
    _retireCallback();
    _session.removeListener(_sessionChanged);
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (!_focus.hasFocus || event.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
        if (event is KeyDownEvent) _applyAndLeave();
        return KeyEventResult.handled;
      },
      child: TextField(
        groupId: this,
        controller: _controller,
        focusNode: _focus,
        enabled: _active,
        decoration: InputDecoration(labelText: 'Index', labelStyle: BTheme.of(context).typo.label),
        textInputAction: TextInputAction.done,
        onEditingComplete: () {
          if (_controller.value.composing.isCollapsed) _applyAndLeave();
        },
        onTapOutside: (_) => _applyAndLeave(),
      ),
    ),
  );
}
