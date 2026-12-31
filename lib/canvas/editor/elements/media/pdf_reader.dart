// Continuous local PDF pages and the controls anchored to the Media viewport.
import 'dart:math' as math;

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/media/media_resources.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

class PdfReader extends StatelessWidget {
  const PdfReader({required this.resources, required this.showControls, this.onControlPointerDown, super.key});

  final MediaResources resources;
  final bool showControls;
  final PointerDownEventListener? onControlPointerDown;

  @override
  Widget build(BuildContext context) => PdfDocumentViewBuilder(
    documentRef: resources.pdfDocument!,
    loadingBuilder: (_) => const Center(child: CircularProgressIndicator()),
    errorBuilder: (_, _, _) => const Center(child: Text('PDF missing or unreadable')),
    builder: (_, document) => _Pages(
      document: document!,
      data: resources.data,
      showControls: showControls,
      onControlPointerDown: onControlPointerDown,
      onPosition: (position) {
        if (resources.attached) resources.session.setPdfPosition(resources.data.id, position);
      },
    ),
  );
}

class _Pages extends StatefulWidget {
  const _Pages({
    required this.document,
    required this.data,
    required this.showControls,
    required this.onPosition,
    required this.onControlPointerDown,
  });

  final PdfDocument document;
  final MediaElementData data;
  final bool showControls;
  final ValueChanged<PdfPosition> onPosition;
  final PointerDownEventListener? onControlPointerDown;

  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  static const double _maxPageOffset = 1 - 1e-12;
  final _pageNumber = TextEditingController();
  final _pageFocus = FocusNode();
  late final ScrollController _scroll;
  // Prefix heights in page widths stay valid as the block is resized.
  final _tops = <double>[0];
  bool _suppressRecord = false;
  bool _restoreScheduled = false;
  PdfPosition get _position => widget.data.pdf!.position;
  double get _width => widget.data.width * _position.zoom;
  int get _count => widget.document.pages.length;
  int get _page => _position.page.clamp(1, _count);
  double _extent(int index) => _tops[index + 1] - _tops[index];
  double get _maxScroll => math.max(0, _tops.last * _width - widget.data.pdf!.height);
  double get _offset => math.min(_maxScroll, (_tops[_page - 1] + _position.offset * _extent(_page - 1)) * _width);

  @override
  void initState() {
    super.initState();
    for (final page in widget.document.pages) {
      _tops.add(_tops.last + page.height / page.width);
    }
    _scroll = ScrollController(initialScrollOffset: _offset, keepScrollOffset: false)..addListener(_record);
    _pageNumber.text = '$_page';
    _pageFocus.addListener(_resetPage);
  }

  void _resetPage() {
    if (!_pageFocus.hasFocus) _pageNumber.text = '$_page';
  }

  @override
  void didUpdateWidget(_Pages oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.data.pdf!;
    if (old.position.page != _page) _resetPage();
    if (oldWidget.data.width != widget.data.width ||
        old.position.zoom != _position.zoom ||
        old.height != widget.data.pdf!.height) {
      _scheduleRestore();
    }
  }

  void _scheduleRestore() {
    if (_restoreScheduled) return;
    _restoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      final target = _offset;
      if ((_scroll.offset - target).abs() > 1e-6) _jumpWithoutRecord(target);
    });
  }

  void _jumpWithoutRecord(double offset) {
    _suppressRecord = true;
    try {
      _scroll.jumpTo(offset);
    } finally {
      _suppressRecord = false;
    }
  }

  void _record() {
    if (_suppressRecord || _restoreScheduled) return;
    final y = _scroll.offset.clamp(0.0, _maxScroll);
    final i = _tops.lastIndexWhere((top) => top * _width <= y).clamp(0, _count - 1);
    final rawFraction = (y - _tops[i] * _width) / (_extent(i) * _width);
    final advance = rawFraction >= 1 && i + 1 < _count;
    final page = advance ? i + 2 : i + 1;
    final offset = advance ? 0.0 : rawFraction.clamp(0.0, _maxPageOffset);
    widget.onPosition((page: page, offset: offset, zoom: _position.zoom));
  }

  void _jump(int page) {
    _pageFocus.unfocus();
    final target = page.clamp(1, _count);
    final top = _tops[target - 1] * _width;
    _jumpWithoutRecord(math.min(_maxScroll, top));
    widget.onPosition((page: target, offset: 0, zoom: _position.zoom));
  }

  void _zoom(double zoom) => widget.onPosition((page: _page, offset: _position.offset, zoom: zoom));

  @override
  void dispose() {
    _scroll.dispose();
    _pageFocus.dispose();
    _pageNumber.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zoom = _position.zoom;
    final pageDecoration = BoxDecoration(
      color: Colors.white, // ignore: theme_lints/raw_color, PDF paper is white in every theme
      boxShadow: [BoxShadow(color: BTheme.of(context).colors.shadow, blurRadius: 4)],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Scrollbar(
          controller: _scroll,
          notificationPredicate: (notification) =>
              notification.depth == 1 && notification.metrics.axis == Axis.vertical,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: math.max(_width, widget.data.width),
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  controller: _scroll,
                  itemCount: _count,
                  itemExtentBuilder: (index, _) => _extent(index) * _width,
                  itemBuilder: (_, index) {
                    final page = widget.document.pages[index];
                    return Center(
                      child: SizedBox(
                        width: _width,
                        child: PdfPageView(
                          document: widget.document,
                          pageNumber: index + 1,
                          decoration: pageDecoration,
                          maximumDpi: math.min(300, 72 * 3072 / math.max(page.width, page.height)),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        if (widget.showControls)
          Positioned(
            top: 8,
            right: 16,
            left: 8,
            child: Align(
              alignment: Alignment.topRight,
              child: Listener(
                onPointerDown: widget.onControlPointerDown,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Surface(
                    // PDF paper can be white even when the app theme is dark.
                    blurEnabled: false,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Previous page',
                          icon: const Icon(LucideIcons.chevronLeft),
                          onPressed: _page == 1 ? null : () => _jump(_page - 1),
                        ),
                        SizedBox(
                          width: 40,
                          child: TextField(
                            controller: _pageNumber,
                            focusNode: _pageFocus,
                            contextMenuBuilder: null,
                            textAlign: TextAlign.center,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              isCollapsed: true,
                              border: InputBorder.none,
                              filled: false,
                              contentPadding: EdgeInsets.zero,
                              hintText: 'Page',
                            ),
                            onTap: () => _pageNumber.selection = TextSelection(
                              baseOffset: 0,
                              extentOffset: _pageNumber.text.length,
                            ),
                            onSubmitted: (text) {
                              final page = int.tryParse(text);
                              if (page != null) _jump(page);
                              _resetPage();
                            },
                          ),
                        ),
                        Text('/ $_count'),
                        IconButton(
                          tooltip: 'Next page',
                          icon: const Icon(LucideIcons.chevronRight),
                          onPressed: _page == _count ? null : () => _jump(_page + 1),
                        ),
                        IconButton(
                          tooltip: 'Zoom out',
                          icon: const Icon(LucideIcons.minus),
                          onPressed: zoom <= 0.5 ? null : () => _zoom(math.max(0.5, zoom - 0.25)),
                        ),
                        Text('${(zoom * 100).round()}%'),
                        IconButton(
                          tooltip: 'Zoom in',
                          icon: const Icon(LucideIcons.plus),
                          onPressed: zoom >= 4 ? null : () => _zoom(math.min(4, zoom + 0.25)),
                        ),
                        IconButton(
                          tooltip: 'Fit to width',
                          icon: const Icon(LucideIcons.scan),
                          onPressed: () => _zoom(1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
