// Keeps one Find worker in sync with a live editor session.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/search/canvas_search_service.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:flutter/foundation.dart';

typedef CanvasSearchResults = ({CanvasDocument document, Map<String, List<String>> hits});

class CanvasSearchClient extends ChangeNotifier {
  CanvasSearchClient(this._session, {CanvasSearchServiceWorker? worker})
    : _worker = worker ?? CanvasSearchServiceWorker() {
    _session.documentChanges.addListener(_documentChanged);
  }

  static const _workerDeadline = Duration(seconds: 10);

  final EditorSession _session;
  final CanvasSearchServiceWorker _worker;
  List<CanvasElementData>? _acknowledged;
  Map<String, CanvasElementData> _indexedElements = const {};
  Map<String, List<String>>? _hits;
  String _query = '';
  bool _started = false;
  bool _connected = false;
  bool _running = false;
  bool _disposed = false;
  bool _unavailable = false;
  Timer? _deadline;

  bool get unavailable => _unavailable;
  bool get retired => _disposed || !_session.isLive;
  bool get ready => _live && identical(_acknowledged, _session.document.elements);
  bool get _live => !_disposed && !_unavailable && _session.isLive;

  /// A null result is pending or unavailable, never a completed empty search.
  CanvasSearchResults? get results {
    final hits = _hits;
    return ready && hits != null ? (document: _session.document, hits: hits) : null;
  }

  void start() {
    if (!_live || _started) return;
    _started = true;
    _schedule();
  }

  Future<bool> matchesLive(String id, String query) async {
    if (!_live || !_connected) return false;
    final element = _session.element(id);
    final fields = _searchableFields(element);
    if (fields == null) return false;
    try {
      return await _worker.matches(query, [fields.$1, fields.$2]).timeout(_workerDeadline) &&
          _live &&
          sameCanvasSearchText(element, _session.element(id));
    } on Object {
      _fail();
      return false;
    }
  }

  void setQuery(String query) {
    if (!_live) return;
    final next = query.trim();
    if (_query == next) return;
    _query = next;
    _hits = null;
    notifyListeners();
    _schedule();
  }

  void _documentChanged() {
    if (!_live || ready) return;
    notifyListeners();
    _schedule();
  }

  void _schedule() {
    if (!_live || !_started || _running) return;
    _running = true;
    scheduleMicrotask(_sync);
  }

  Future<void> _sync() async {
    try {
      if (!_live) return;
      if (!_connected) {
        await _call(_worker.start);
        // Squadron cannot close a connection that has not opened yet.
        if (!_live) {
          _worker.terminate();
          return;
        }
        _connected = true;
      }
      while (_live) {
        final elements = _session.document.elements;
        if (!identical(elements, _acknowledged)) {
          await _reconcile(elements);
          if (!_live || !identical(elements, _session.document.elements)) continue;
          notifyListeners();
          continue;
        }
        final query = _query;
        if (query.isEmpty || _hits != null) return;
        final hits = await _call(() => _worker.search(query));
        if (!_live || query != _query || !identical(elements, _session.document.elements)) continue;
        _hits = decodeCanvasSearchHits(hits);
        notifyListeners();
      }
    } on Object {
      _fail();
    } finally {
      _running = false;
    }
  }

  Future<T> _call<T>(Future<T> Function() operation) async {
    _deadline = Timer(_workerDeadline, _fail);
    try {
      return await operation();
    } finally {
      _deadline?.cancel();
      _deadline = null;
    }
  }

  Future<void> _reconcile(List<CanvasElementData> elements) async {
    final next = <String, CanvasElementData>{};
    final markdown = <String, String>{};
    final titles = <String, String>{};
    final codeSources = <String, String>{};
    final shapeLabels = <String, String>{};
    final removed = <String>[];

    for (final element in elements) {
      if (_searchableFields(element) == null) continue;
      final id = element.id;
      next[id] = element;
      final previous = _indexedElements[id];
      if (identical(element, previous)) continue;
      if (previous != null && previous.runtimeType != element.runtimeType) removed.add(id);
      switch (element) {
        case TextElementData(markdown: final text):
          if (text != (previous is TextElementData ? previous.markdown : '')) markdown[id] = text;
        case CodeElementData(:final title, :final source):
          if (title != (previous is CodeElementData ? previous.title : '')) titles[id] = title;
          if (source != (previous is CodeElementData ? previous.source : '')) codeSources[id] = source;
        case ShapeElementData(:final text):
          if (text != (previous is ShapeElementData ? previous.text : '')) shapeLabels[id] = text;
        case FrameElementData(:final name):
          if (name != (previous is FrameElementData ? previous.name : '')) titles[id] = name;
        case MediaElementData(pdf: final pdf?):
          if (pdf.title != (previous is MediaElementData ? previous.pdf?.title ?? '' : '')) titles[id] = pdf.title;
        case MediaElementData() || PenElementData() || ArrowElementData():
          break;
      }
    }
    for (final id in _indexedElements.keys) {
      if (!next.containsKey(id)) removed.add(id);
    }
    if (removed.isNotEmpty ||
        markdown.isNotEmpty ||
        titles.isNotEmpty ||
        codeSources.isNotEmpty ||
        shapeLabels.isNotEmpty) {
      _hits = null;
      await _call(
        () => _worker.update(
          removed: removed,
          markdown: markdown,
          titles: titles,
          codeSources: codeSources,
          shapeLabels: shapeLabels,
        ),
      );
      if (!_live) return;
    }
    _indexedElements = next;
    _acknowledged = elements;
  }

  void _fail() {
    if (!_live) return;
    _unavailable = true;
    _clearIndex();
    _terminate();
    notifyListeners();
  }

  void _clearIndex() {
    _deadline?.cancel();
    _deadline = null;
    _acknowledged = null;
    _indexedElements = const {};
    _hits = null;
  }

  void _terminate() {
    if (!_connected) return;
    _connected = false;
    _worker.terminate();
  }

  @override
  void dispose() {
    _disposed = true;
    _session.documentChanges.removeListener(_documentChanged);
    _clearIndex();
    _terminate();
    notifyListeners();
    super.dispose();
  }
}

(String, String)? _searchableFields(CanvasElementData? element) => switch (element) {
  TextElementData(:final markdown) => (markdown, ''),
  CodeElementData(:final title, :final source) => (title, source),
  ShapeElementData(:final text) => (text, ''),
  FrameElementData(:final name) => (name, ''),
  MediaElementData(pdf: final pdf?) => (pdf.title, ''),
  MediaElementData() || PenElementData() || ArrowElementData() || null => null,
};

bool sameCanvasSearchText(CanvasElementData? a, CanvasElementData? b) =>
    a?.runtimeType == b?.runtimeType && _searchableFields(a) == _searchableFields(b);
