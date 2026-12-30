import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/editor/canvas_search_service.activator.g.dart';
import 'package:squadron/squadron.dart';

part 'canvas_search_service.worker.g.dart';

enum CanvasSearchField { markdown, title, codeSource, shapeLabel }

@SquadronService(baseUrl: '/workers', pool: false)
base class CanvasSearchService {
  final _blocks = <String, Map<CanvasSearchField, _SearchText>>{};

  @SquadronMethod()
  FutureOr<void> update({
    required List<String> removed,
    required Map<String, String> markdown,
    required Map<String, String> titles,
    required Map<String, String> codeSources,
    required Map<String, String> shapeLabels,
  }) {
    removed.forEach(_blocks.remove);
    _updateField(CanvasSearchField.markdown, markdown);
    _updateField(CanvasSearchField.title, titles);
    _updateField(CanvasSearchField.codeSource, codeSources);
    _updateField(CanvasSearchField.shapeLabel, shapeLabels);
  }

  void _updateField(CanvasSearchField field, Map<String, String> changes) {
    for (final MapEntry(key: id, value: source) in changes.entries) {
      if (source.isEmpty) {
        final fields = _blocks[id];
        fields?.remove(field);
        if (fields?.isEmpty ?? false) _blocks.remove(id);
      } else {
        final fields = _blocks.putIfAbsent(id, () => {});
        if (fields[field]?.source != source) fields[field] = _SearchText(source);
      }
    }
  }

  @SquadronMethod()
  FutureOr<bool> matches(String phrase, List<String> fields) {
    final query = _foldCase(phrase.trim());
    return query.isNotEmpty && fields.any((field) => _foldCase(field).contains(query));
  }

  /// Each hit occupies four slots: block ID, field, display title, and excerpt.
  /// A single string avoids copying each hit through Wasm interop separately.
  @SquadronMethod()
  FutureOr<String> search(String phrase) {
    final query = _foldCase(phrase.trim());
    if (query.isEmpty) return '[]';
    final hits = <String>[];
    for (final MapEntry(key: id, value: fields) in _blocks.entries) {
      for (final field in CanvasSearchField.values) {
        final text = fields[field];
        if (text == null) continue;
        final offset = text.folded.indexOf(query);
        if (offset < 0) continue;
        hits
          ..add(id)
          ..add(field.name)
          ..addAll(
            field == CanvasSearchField.title
                ? [text.excerpt(offset), '']
                : [_clip(fields[CanvasSearchField.title]?.source ?? '', 0), text.excerpt(offset)],
          );
        break;
      }
    }
    return jsonEncode(hits);
  }
}

Map<String, List<String>> decodeCanvasSearchHits(String message) {
  final hits = (jsonDecode(message) as List<Object?>).cast<String>();
  return {
    for (var i = 0; i < hits.length; i += 4) hits[i]: [hits[i + 1], hits[i + 2], hits[i + 3]],
  };
}

class _SearchText {
  _SearchText(this.source) : folded = _foldCase(source);

  final String source;
  final String folded;

  String excerpt(int matchOffset) {
    var sourceOffset = matchOffset;
    if (source.length != folded.length) {
      sourceOffset = 0;
      var foldedOffset = 0;
      for (final rune in source.runes) {
        final character = String.fromCharCode(rune);
        foldedOffset += _foldCase(character).length;
        if (foldedOffset > matchOffset) break;
        sourceOffset += character.length;
      }
    }
    return _clip(source, sourceOffset > 32 ? sourceOffset - 32 : 0).replaceAll(_lineBreak, ' ');
  }
}

// JavaScript lowercasing chooses a sigma form based on neighboring letters.
String _foldCase(String text) => text.toLowerCase().replaceAll('ς', 'σ');

final _lineBreak = RegExp(r'[\r\n\u2028\u2029]+');

String _clip(String source, int from) {
  const limit = 120;
  var start = from;
  var end = start + limit;
  if (end >= source.length) {
    end = source.length;
  } else if (_isLowSurrogate(source.codeUnitAt(end))) {
    end--;
  }
  if (start > 0 && _isLowSurrogate(source.codeUnitAt(start))) start--;
  return '${start > 0 ? '…' : ''}${source.substring(start, end)}${end < source.length ? '…' : ''}';
}

bool _isLowSurrogate(int unit) => unit >= 0xdc00 && unit <= 0xdfff;
