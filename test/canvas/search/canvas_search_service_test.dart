import 'package:elseplane/canvas/search/canvas_search_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('live recheck uses the same literal match without joining fields', () async {
    final service = CanvasSearchService();
    expect(await service.matches(' Σ ', ['ΟΣ', '']), isTrue);
    expect(await service.matches('ship today', ['ship', 'today']), isFalse);
    expect(await service.matches('ship today', ['ship **today**', '']), isFalse);
    expect(await service.matches(' ', ['ship today', '']), isFalse);
  });

  test('matches literal fields with one hit per block and updates only supplied fields', () async {
    final service = CanvasSearchService();
    await service.update(
      removed: [],
      markdown: {'note': 'ship **today**', 'multiline': 'Earlier paragraph.\n\nNeedle here'},
      titles: {'code': 'Ship Today', 'frame': 'Ship Today Frame', 'pdf': '${'Long ' * 30}Ship Today PDF'},
      codeSources: {'code': 'ship today();', 'other': 'a();'},
      shapeLabels: {'shape': 'ship today'},
    );

    expect(decodeCanvasSearchHits(await service.search('  SHIP TODAY ')), {
      'code': ['title', 'Ship Today', ''],
      'frame': ['title', 'Ship Today Frame', ''],
      'pdf': ['title', '…g Long Long Long Long Long Long Ship Today PDF', ''],
      'shape': ['shapeLabel', '', 'ship today'],
    });
    expect(decodeCanvasSearchHits(await service.search('ship  today')), isEmpty);
    expect(decodeCanvasSearchHits(await service.search('Today ship')), isEmpty);
    expect(decodeCanvasSearchHits(await service.search('a();')).keys, ['other']);
    expect(decodeCanvasSearchHits(await service.search('Needle'))['multiline']?.last, 'Earlier paragraph. Needle here');

    await service.update(
      removed: ['shape', 'frame'],
      markdown: {},
      titles: {'code': '', 'pdf': ''},
      codeSources: {},
      shapeLabels: {},
    );
    expect(decodeCanvasSearchHits(await service.search('ship today')), {
      'code': ['codeSource', '', 'ship today();'],
    });
    expect(decodeCanvasSearchHits(await service.search('')), isEmpty);
  });

  test('bounds excerpts around a match without splitting surrogate pairs', () async {
    final service = CanvasSearchService();
    await service.update(
      removed: [],
      markdown: {'note': '${'😀' * 100}Apollo${'😀' * 100}'},
      titles: {},
      codeSources: {},
      shapeLabels: {},
    );
    final excerpt = decodeCanvasSearchHits(await service.search('apollo'))['note']!.last;
    expect(excerpt, startsWith('…😀'));
    expect(excerpt, endsWith('😀…'));
    expect(excerpt.length, lessThanOrEqualTo(122));
    expect(excerpt, contains('Apollo'));
  });

  test('matches Greek sigma without depending on its position in a word', () async {
    final service = CanvasSearchService();
    await service.update(
      removed: [],
      markdown: {'prefix': 'ΟΣΑ', 'suffix': 'ΟΣ'},
      titles: {},
      codeSources: {},
      shapeLabels: {},
    );

    expect(decodeCanvasSearchHits(await service.search('ΟΣ')), {
      'prefix': ['markdown', '', 'ΟΣΑ'],
      'suffix': ['markdown', '', 'ΟΣ'],
    });
    expect(decodeCanvasSearchHits(await service.search('σ')).keys, ['prefix', 'suffix']);
  });
}
