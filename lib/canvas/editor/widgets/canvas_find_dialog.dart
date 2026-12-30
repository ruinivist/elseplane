import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_search_client.dart';
import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

typedef CanvasFindRow = ({
  CanvasElementData element,
  Object lifetime,
  String type,
  String title,
  String excerpt,
});
typedef CanvasFindChoice = ({CanvasFindRow row, String query});

class CanvasFindDialog extends StatefulWidget {
  const CanvasFindDialog({required this.search, required this.rank, super.key});

  final CanvasSearchClient search;
  final List<CanvasFindRow> Function(CanvasSearchResults) rank;

  @override
  State<CanvasFindDialog> createState() => _CanvasFindDialogState();
}

class _CanvasFindDialogState extends State<CanvasFindDialog> {
  static const _rowHeight = 56.0; // Two lines.
  final _query = TextEditingController();
  late final _focus = FocusNode(
    onKeyEvent: (_, event) =>
        _composing && _navigationKey(event.logicalKey) ? KeyEventResult.skipRemainingHandlers : KeyEventResult.ignored,
  );
  final _scroll = ScrollController();
  List<CanvasFindRow> _rows = const [];
  Map<String, List<String>>? _rowHits;
  Object? _highlight;
  String _effectiveQuery = '';
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.search.addListener(_refresh);
    FocusManager.instance.addEarlyKeyEventHandler(_key);
  }

  void _refresh() {
    if (widget.search.retired) {
      scheduleMicrotask(() {
        if (mounted) {
          setState(() {
            _rows = const [];
            _rowHits = null;
            _highlight = null;
          });
        }
      });
      return;
    }
    final results = widget.search.results;
    setState(() {
      _rowHits = results?.hits;
      if (results != null) {
        _rows = widget.rank(results);
        if (_rows.isNotEmpty && !_rows.any((row) => identical(row.lifetime, _highlight))) {
          _highlight = _rows.first.lifetime;
        }
      } else if (_effectiveQuery.isEmpty || !widget.search.ready) {
        _rows = const [];
      }
    });
    if (results != null && _rows.isNotEmpty) _revealHighlight();
  }

  void _changed(String value) {
    final query = value.trim();
    if (_effectiveQuery == query) return;
    _effectiveQuery = query;
    setState(() => _highlight = null);
    widget.search.setQuery(query);
  }

  void _choose(CanvasFindRow row, Map<String, List<String>>? hits) {
    if (_closing || hits == null || !identical(widget.search.results?.hits, hits)) return;
    _closing = true;
    _focus.unfocus();
    Navigator.of(context).pop<CanvasFindChoice>((row: row, query: _effectiveQuery));
  }

  bool get _composing => _query.value.isComposingRangeValid && !_query.value.composing.isCollapsed;

  bool _navigationKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.escape ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.arrowUp ||
      key == LogicalKeyboardKey.arrowDown;

  KeyEventResult _key(KeyEvent event) {
    if (_closing || ModalRoute.of(context)?.isCurrent != true || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    final mac = Theme.of(context).platform == TargetPlatform.macOS;
    if (SingleActivator(LogicalKeyboardKey.keyF, meta: mac, control: !mac).accepts(event, keyboard)) {
      return KeyEventResult.handled;
    }
    final escape = key == LogicalKeyboardKey.escape;
    final enter = key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
    final up = key == LogicalKeyboardKey.arrowUp;
    if (!escape && (!_focus.hasFocus || (!enter && !up && key != LogicalKeyboardKey.arrowDown))) {
      return KeyEventResult.ignored;
    }
    if (!escape &&
        (keyboard.isAltPressed || keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isShiftPressed)) {
      return KeyEventResult.ignored;
    }
    if (_focus.hasFocus && _composing) return KeyEventResult.ignored;
    if (escape) {
      _closing = true;
      _focus.unfocus();
      Navigator.of(context).pop();
    } else if (_rowHits != null && _rows.isNotEmpty) {
      final index = _rows.indexWhere((row) => identical(row.lifetime, _highlight));
      if (enter) {
        if (event is KeyDownEvent) _choose(_rows[index < 0 ? 0 : index], _rowHits);
      } else {
        final next = (index + (up ? -1 : 1)).clamp(0, _rows.length - 1);
        setState(() => _highlight = _rows[next].lifetime);
        _revealHighlight();
      }
    }
    return KeyEventResult.handled;
  }

  void _revealHighlight() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = _rows.indexWhere((row) => identical(row.lifetime, _highlight));
      if (index < 0) return;
      final position = _scroll.position;
      final extent = (position.maxScrollExtent + position.viewportDimension) / _rows.length;
      final top = index * extent;
      final bottom = top + extent - position.viewportDimension;
      final offset = position.pixels;
      final target = top < offset ? top : (bottom > offset ? bottom : offset);
      if (target != offset) _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    widget.search.removeListener(_refresh);
    _focus.dispose();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    final hits = _rowHits;
    final status = widget.search.retired
        ? 'Canvas changed. Reopen Find to search the current canvas.'
        : widget.search.unavailable
        ? 'Search unavailable'
        : _effectiveQuery.isEmpty
        ? 'Search text, code, shape labels, frames, and PDFs'
        : !widget.search.ready
        ? 'Preparing search…'
        : hits != null && _rows.isEmpty
        ? 'No matches'
        : null;
    return SurfaceDialog(
      child: SizedBox(
        width: 520,
        height: 400,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text('Find in canvas', style: theme.typo.label)),
              const SizedBox(height: 8),
              Semantics(
                // The hint names the field only while it is empty.
                label: _query.text.isEmpty ? null : 'Search this canvas',
                child: TextField(
                  autofocus: true,
                  controller: _query,
                  focusNode: _focus,
                  onChanged: _changed,
                  onEditingComplete: () {},
                  autofillHints: null,
                  autocorrect: false,
                  readOnly: widget.search.retired,
                  decoration: const InputDecoration(hintText: 'Search this canvas'),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: status != null
                    ? Semantics(
                        liveRegion: true,
                        child: Center(child: Text(status, style: theme.typo.body)),
                      )
                    : Semantics(
                        label: hits == null ? 'Searching…' : '${_rows.length} matches',
                        child: ListView.builder(
                          controller: _scroll,
                          prototypeItem: _row(theme, title: ' ', excerpt: ' '),
                          itemCount: _rows.length,
                          itemBuilder: (_, index) {
                            final row = _rows[index];
                            return _row(
                              theme,
                              key: ObjectKey(row.lifetime),
                              title: row.title.isEmpty ? row.type : '${row.type} · ${row.title}',
                              excerpt: row.excerpt,
                              current: identical(row.lifetime, _highlight),
                              onPressed: hits == null ? null : () => _choose(row, hits),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    BTheme theme, {
    required String title,
    required String excerpt,
    Key? key,
    bool current = false,
    VoidCallback? onPressed,
  }) => TextButton(
    key: key,
    style: rowStyle(
      theme,
      current: current,
      marker: ControlMarker.bar,
      radius: BGeo.radiusMedium,
      height: _rowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    ),
    onPressed: onPressed,
    child: Semantics(
      selected: current,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (excerpt.isNotEmpty) Text(excerpt, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    ),
  );
}
