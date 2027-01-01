// Verifies canvas document serialization and boundary validation.
// Exercises every persisted element model and malformed input path.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Tests ----------

void main() {
  test('v11 frames enforce flat ownership, canonical flags and strict types', () {
    const f = FrameElementData(id: 'f', position: Offset.zero, size: frameMinimumSize, color: ExactColor(0xff123456));
    final member = TextElementData.fromJson(_encodedText());
    expect(member.toJson().keys, isNot(contains('frameId')));
    expect(member.toJson().keys, isNot(contains('autoFrame')));
    expect(f.toJson().keys, isNot(contains('locked')));
    expect(FrameElementData.fromJson(f.toJson()..remove('autoArrange')).autoArrange, isFalse);
    final owned = member.copyWith(frameId: 'f', autoFrame: false, locked: true);
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [owned, f],
      outline: [
        CanvasOutlineNode(
          elementId: 'f',
          children: [CanvasOutlineNode(elementId: owned.id)],
        ),
      ],
    );
    expect(CanvasDocument.fromJson(document.toJson()), document);
    for (final bad in [
      {'autoArrange': true},
      {'frameId': 'f'},
      {'autoFrame': false},
      {'locked': null},
      {'name': 3},
      {'rotation': 0},
      {
        'size': {'width': 160, 'height': 119},
      },
    ]) {
      expect(() => CanvasElementData.fromJson({...f.toJson(), ...bad}), throwsFormatException);
    }
    for (final bad in [
      {'frameId': member.id},
      {'frameId': 'missing'},
      {'frameId': null},
      {'autoFrame': null},
      {'locked': 0},
    ]) {
      expect(
        () => CanvasDocument.fromJson(
          _document(
            elements: [
              {...member.toJson(), ...bad},
              f.toJson(),
            ],
          ),
        ),
        throwsFormatException,
      );
    }
  });

  test('viewport is canonical JSON and v11 documents default to the origin', () {
    final original = CanvasDocument.fromJson(_document());
    expect(original.viewport, defaultCanvasViewport);
    expect(original.toJson()['viewport'], {'x': 0, 'y': 0, 'scale': 1});
    const viewport = (offset: Offset(-31.25, 20), scale: 1.5);
    final changed = original.copyWith(viewport: viewport);
    expect(changed, isNot(original));
    expect(changed.toJson()['viewport'], {'x': -31.25, 'y': 20, 'scale': 1.5});
    expect(CanvasDocument.fromJson(jsonDecode(jsonEncode(changed.toJson()))), changed);
  });

  test('rejects malformed or unsafe viewport values at the document boundary', () {
    for (final value in [
      null,
      [1, 2, 3],
      {'x': 1, 'y': 2},
      {'x': '1', 'y': 2, 'scale': 3},
      {'x': 1, 'y': 2, 'scale': 3, 'extra': 4},
      {'x': 1e30, 'y': 2, 'scale': 3},
      {'x': 1, 'y': double.nan, 'scale': 3},
      {'x': 1, 'y': 2, 'scale': 0},
      {'x': 1, 'y': 2, 'scale': double.infinity},
    ]) {
      expect(() => CanvasDocument.fromJson({..._document(), 'viewport': value}), throwsFormatException);
    }
  });

  test('normalizes supported zoom on read and rejects invalid programmatic views', () {
    final document = CanvasDocument.fromJson({
      ..._document(),
      'viewport': {'x': 6, 'y': 8, 'scale': 10},
    });
    expect(document.toJson()['viewport'], {'x': 6, 'y': 8, 'scale': canvasMaxScale});
    const invalid = (offset: Offset.zero, scale: 0.0);
    expect(() => document.copyWith(viewport: invalid), throwsFormatException);
    expect(
      () => CanvasDocument(background: CanvasBackgroundKind.plain, elements: [], viewport: invalid),
      throwsFormatException,
    );
  });

  test('v11 outline round-trips absent, empty, and nested immutable snapshots', () {
    final json = _document(
      elements: [
        for (final id in ['a', 'b', 'c']) _encodedText(id: id),
      ],
    );
    final empty = CanvasDocument.fromJson(json);
    expect(empty.outline, isEmpty);
    expect(empty.toJson().containsKey('outline'), isFalse);
    expect(CanvasDocument.fromJson({...json, 'outline': <Object?>[]}), empty);
    final leaf = CanvasOutlineNode(elementId: 'c');
    final children = [
      CanvasOutlineNode(elementId: 'b', children: [leaf]),
    ];
    final root = [CanvasOutlineNode(elementId: 'a', children: children)];
    final outlined = empty.copyWith(outline: root);
    children.clear();
    root.clear();
    expect(outlined.outline, hasLength(1));
    expect(outlined.outline.single.children.single.children.single, same(leaf));
    expect(outlined.outline.clear, throwsUnsupportedError);
    expect(() => outlined.outline.single.children.clear(), throwsUnsupportedError);
    expect(outlined, isNot(empty));
    expect(outlined.toJson()['outline'], [
      {
        'elementId': 'a',
        'children': [
          {
            'elementId': 'b',
            'children': [
              {'elementId': 'c'},
            ],
          },
        ],
      },
    ]);
    final decoded = CanvasDocument.fromJson(jsonDecode(jsonEncode(outlined.toJson())));
    expect(decoded, outlined);
    expect(decoded.hashCode, outlined.hashCode);
    expect(outlined.copyWith(background: CanvasBackgroundKind.plain).outline, same(outlined.outline));
    expect(
      CanvasDocument.fromJson({
        ...json,
        'outline': [
          _outlineEntry('a', [
            _outlineEntry('b', [_outlineEntry('c', [])]),
          ]),
        ],
      }),
      outlined,
    );
  });

  test('rejects malformed outline lists, invalid targets, duplicates, and excess depth', () {
    final json = _document(
      elements: [
        for (final id in ['a', 'b', 'c', 'd']) _encodedText(id: id),
        _encodedCode(),
        _encodedMedia(),
        _encodedPen(),
        _encodedArrow(),
      ],
    );
    const entry = {'elementId': 'a'};
    for (final invalid in [
      null,
      <String, Object?>{},
      [null],
      [<String, Object?>{}],
      [
        {'elementId': 9},
      ],
      [
        {...entry, 'extra': true},
      ],
      [
        {...entry, 'children': null},
      ],
      [
        {...entry, 'children': <String, Object?>{}},
      ],
      [
        {
          ...entry,
          'children': [entry],
        },
      ],
      [entry, entry],
      [
        _outlineEntry('a', [
          _outlineEntry('b', [
            _outlineEntry('c', [_outlineEntry('d')]),
          ]),
        ]),
      ],
      for (final id in [
        'missing',
        _encodedCode()['id'],
        _encodedMedia()['id'],
        _encodedPen()['id'],
        _encodedArrow()['id'],
      ])
        [
          {...entry, 'elementId': id},
        ],
    ]) {
      expect(() => CanvasDocument.fromJson({...json, 'outline': invalid}), throwsFormatException, reason: '$invalid');
    }
  });

  test('Auto defaults, copies, and strict serialization cover every element type', () {
    final fixtures = [
      _encodedText(),
      _encodedCode(),
      _encodedMedia(),
      _encodedPen(),
      _encodedArrow(),
      _encodedShape(),
    ];
    for (final fixture in fixtures) {
      var element = CanvasElementData.fromJson(fixture);
      expect(element.autoArrange, isTrue);
      element = element.copyWith(autoArrange: false);
      expect(element.copyWith(id: 'copy').autoArrange, isFalse);
      expect(CanvasElementData.fromJson(element.toJson()).autoArrange, isFalse);
      expect(
        () => CanvasElementData.fromJson({...fixture, 'autoArrange': 'yes'}),
        throwsFormatException,
      );
    }
  });

  test('canvas documents round-trip mixed element data', () {
    const source = '## Authentication\n\n- [x] OAuth callback\n\n\$a^2 + b^2 = c^2\$';
    final document = CanvasDocument(
      background: CanvasBackgroundKind.plain,
      elements: [
        ArrowElementData(
          id: 'arrow-1',
          start: const Offset(10, 20),
          controls: const [Offset(40, 5), Offset(60, 40)],
          end: const Offset(80, 60),
          color: const ExactColor(0xffdc3f3f),
          strokeStyle: ArrowStrokeStyle.dashed,
          strokeWidth: 3,
        ),
        TextElementData(
          id: 'text-1',
          position: const Offset(-120, 200),
          size: const Size(320, 180),
          markdown: source,
          rotation: math.pi * 3,
          style: const TextNodeStyle(
            fontFamily: 'Inter',
            color: ExactColor(0xff201C1A),
            background: BlockBackgroundKind.transparent,
          ),
        ),
        PenElementData(
          id: 'pen-1',
          position: const Offset(-40, 30),
          color: const ExactColor(0xff000000),
          width: 3,
          streamline: 0.75,
          points: const [
            PenPointData(Offset(6, 6), pressure: 0.4),
          ],
        ),
        CodeElementData(
          id: 'code-1',
          position: const Offset(100, 200),
          size: const Size(600, 400),
          language: CodeLanguage.dart,
          source: 'void main() {}',
          title: 'main.dart',
          showLineNumbers: true,
          rotation: math.pi / 2,
        ),
        MediaElementData(
          id: 'media-1',
          position: const Offset(220, -80),
          width: 400,
          url: 'https://example.com/image.png',
          rotation: math.pi / 4,
        ),
        ShapeElementData(
          id: 'shape-1',
          kind: ShapeKind.ellipse,
          position: const Offset(300, 120),
          size: const Size(180, 100),
          strokeColor: const ExactColor(0xff2f6fde),
          fillColor: const ExactColor(0xffffc936),
          strokeWidth: 3,
          rotation: math.pi / 6,
        ),
      ],
    );

    final encoded = jsonEncode(document.toJson());
    final restored = CanvasDocument.fromJson(jsonDecode(encoded));
    final elements = restored.elements;

    expect(restored.toJson()['version'], CanvasDocument.version);
    expect(restored.background, CanvasBackgroundKind.plain);
    expect(elements.map((element) => element.id), [
      'arrow-1',
      'text-1',
      'pen-1',
      'code-1',
      'media-1',
      'shape-1',
    ]);
    final node = elements[1] as TextElementData;
    expect(node.position, const Offset(-120, 200));
    expect(node.size, const Size(320, 180));
    expect(node.rotation, math.pi * 3);
    expect(node.markdown, source);
    expect(node.style.fontFamily, 'Inter');
    expect(node.style.color, const ExactColor(0xff201C1A));
    expect(node.style.background, BlockBackgroundKind.transparent);

    final pen = elements[2] as PenElementData;
    expect(pen.position, const Offset(-40, 30));
    expect(pen.width, 3);
    expect(pen.points.single.position, const Offset(6, 6));
    expect(pen.streamline, 0.75);
    expect(pen.points.single.pressure, 0.4);

    final code = elements[3] as CodeElementData;
    expect(code.position, const Offset(100, 200));
    expect(code.size, const Size(600, 400));
    expect(code.language, CodeLanguage.dart);
    expect(code.source, 'void main() {}');
    expect(code.title, 'main.dart');
    expect(code.showLineNumbers, isTrue);
    expect(code.rotation, math.pi / 2);

    final media = elements[4] as MediaElementData;
    expect(media.position, const Offset(220, -80));
    expect(media.width, 400);
    expect(media.url, 'https://example.com/image.png');
    expect(media.rotation, math.pi / 4);
    expect(media.toJson(), isNot(contains('kind')));

    final shape = elements[5] as ShapeElementData;
    expect(shape.kind, ShapeKind.ellipse);
    expect(shape.position, const Offset(300, 120));
    expect(shape.size, const Size(180, 100));
    expect(shape.strokeColor, const ExactColor(0xff2f6fde));
    expect(shape.fillColor, const ExactColor(0xffffc936));
    expect(shape.strokeWidth, 3);
    expect(shape.rotation, math.pi / 6);

    final arrow = elements[0] as ArrowElementData;
    expect(arrow.start, const Offset(10, 20));
    expect(arrow.controls, const [Offset(40, 5), Offset(60, 40)]);
    expect(arrow.end, const Offset(80, 60));
    expect(arrow.color, const ExactColor(0xffdc3f3f));
    expect(arrow.strokeStyle, ArrowStrokeStyle.dashed);
    expect(arrow.strokeWidth, 3);
  });

  test('snapshots freeze incoming collections and share unchanged immutable values', () {
    final controls = [const Offset(40, 5)];
    final arrow = ArrowElementData(
      id: 'arrow',
      start: Offset.zero,
      controls: controls,
      end: const Offset(80, 60),
      color: const ExactColor(0xff123456),
      strokeStyle: ArrowStrokeStyle.solid,
      strokeWidth: 2,
    );
    final points = [const PenPointData(Offset.zero, pressure: 0.5)];
    final pen = PenElementData(
      id: 'pen',
      position: Offset.zero,
      points: points,
      color: const ExactColor(0xff123456),
      width: 2,
    );
    final elements = <CanvasElementData>[arrow, pen];
    final document = CanvasDocument(background: CanvasBackgroundKind.plain, elements: elements);
    controls.clear();
    points.clear();
    elements.clear();
    expect(document.elements, [arrow, pen]);
    expect(arrow.controls, [const Offset(40, 5)]);
    expect(pen.points, hasLength(1));
    expect(document.elements.clear, throwsUnsupportedError);
    expect(arrow.controls.clear, throwsUnsupportedError);
    expect(pen.points.clear, throwsUnsupportedError);
    expect(document.copyWith().elements.first, same(arrow));
    expect(arrow.copyWith(color: const ExactColor(0xffabcdef)).controls, same(arrow.controls));
    expect(pen.copyWith(position: const Offset(10, 10)).points, same(pen.points));
    final replacement = [const Offset(20, 20)];
    final changed = arrow.copyWith(controls: replacement);
    replacement.clear();
    expect(changed.controls, [const Offset(20, 20)]);
    expect(arrow.controls, [const Offset(40, 5)]);
    final next = <CanvasElementData>[changed];
    final snapshot = document.copyWith(elements: next);
    next.clear();
    expect(snapshot.elements, [changed]);
    expect(document.elements, [arrow, pen]);
  });

  test('elements are equal when every saved field matches, and only then', () {
    const moved = {'x': 1.0, 'y': 0.0};
    const larger = {'width': 500.0, 'height': 500.0};
    const member = {'id': 'other', 'autoArrange': false, 'locked': true, 'frameId': 'f', 'autoFrame': false};
    const rotating = {...member, 'rotation': 1.0};
    const frame = FrameElementData(id: 'f', position: Offset.zero, size: frameMinimumSize, color: ExactColor(0));
    final pdfMedia = MediaElementData(
      id: 'pdf',
      position: Offset.zero,
      width: 480,
      url: 'attachments/00000000-0000-4000-8000-000000000000.pdf',
      pdf: newPdfView('a.pdf'),
    );
    for (final (json, changes) in <(Map<String, Object?>, Map<String, Object?>)>[
      (frame.toJson(), {'id': 'other', 'locked': true, 'position': moved, 'size': larger, 'color': 1, 'name': 'Name'}),
      (
        _encodedText(),
        {
          ...rotating,
          'position': moved,
          'size': larger,
          'markdown': 'text',
          'style': {'fontFamily': 'Inter', 'color': 0xff201C1A, 'background': 'card'},
        },
      ),
      (
        _encodedCode(),
        {
          ...rotating,
          'position': moved,
          'size': larger,
          'language': 'go',
          'source': 'source',
          'title': 'title',
          'showLineNumbers': false,
          'background': 'glass',
        },
      ),
      (_encodedMedia(), {...rotating, 'position': moved, 'width': 500.0, 'url': 'a.png', 'aspectRatio': 2.0}),
      (
        pdfMedia.toJson(),
        {
          'pdf': pdfMedia.withPdfPosition((page: 2, offset: 0, zoom: 1)).toJson()['pdf'],
          'url': 'attachments/11111111-1111-4111-8111-111111111111.pdf',
        },
      ),
      (
        _encodedShape(),
        {
          ...rotating,
          'kind': 'ellipse',
          'position': moved,
          'size': larger,
          'strokeColor': 1,
          'fillColor': 1,
          'strokeWidth': 3.0,
          'text': 'label',
          'labelFontSize': 18.0,
          'labelFontFamily': 'Inter',
          'labelColor': 1,
        },
      ),
      (
        _encodedPen(),
        {
          ...member,
          'position': moved,
          'color': 1,
          'width': 2.0,
          'streamline': 1.0,
          'points': [
            {'x': 0.0, 'y': 0.0, 'pressure': 1.0},
          ],
        },
      ),
      (
        _encodedArrow(),
        {
          ...member,
          'start': moved,
          'controls': [moved],
          'end': moved,
          'color': 1,
          'strokeStyle': 'dashed',
          'strokeWidth': 3.0,
          'startAttachment': {'targetId': 'shape', 'side': 'left'},
          'endAttachment': {'targetId': 'shape', 'side': 'left'},
        },
      ),
    ]) {
      final element = CanvasElementData.fromJson(json);
      final copy = CanvasElementData.fromJson(json);
      expect(copy, element);
      expect(copy.hashCode, element.hashCode);
      for (final MapEntry(:key, :value) in changes.entries) {
        final changed = CanvasElementData.fromJson({...json, key: value});
        expect(changed, isNot(element), reason: '${element.type} $key');
      }
    }
  });

  test('nullable replacements can clear text color and shape fill', () {
    const style = TextNodeStyle(fontFamily: 'Inter', color: ExactColor(0xff123456));
    final shape = ShapeElementData(
      id: 'shape',
      kind: ShapeKind.rectangle,
      position: Offset.zero,
      size: const Size(80, 80),
      strokeColor: const ExactColor(0xff000000),
      fillColor: const ExactColor(0xff123456),
      strokeWidth: 2,
    );
    expect(style.copyWith(clearColor: true).color, isNull);
    expect(style.copyWith().color, style.color);
    expect(shape.copyWith(clearFillColor: true).fillColor, isNull);
    expect(shape.copyWith().fillColor, shape.fillColor);
  });

  test('saved font names round-trip independently of the available catalog', () {
    const style = TextNodeStyle(fontFamily: 'Unavailable saved family');
    expect(TextNodeStyle.fromJson(style.toJson()).fontFamily, style.fontFamily);
    for (final family in ['', '   ']) {
      expect(() => TextNodeStyle.fromJson({'fontFamily': family, 'background': 'card'}), throwsFormatException);
    }
  });

  test('image shape round-trips, survives copies and resets with its source', () {
    final media = MediaElementData.fromJson({
      ..._encodedMedia(),
      'url': 'https://example.com/a.gif',
      'aspectRatio': 1.5,
    });
    expect(media.aspectRatio, 1.5);
    expect(MediaElementData.fromJson(media.toJson()), media);
    expect(media.copyWith(width: 200).aspectRatio, 1.5);
    expect(media.copyWith(url: 'https://example.com/b.gif').aspectRatio, isNull);
    final unmeasured = MediaElementData.fromJson(_encodedMedia());
    expect(unmeasured.aspectRatio, isNull);
    expect(unmeasured.toJson(), isNot(contains('aspectRatio')));
    expect(media, isNot(media.copyWith(aspectRatio: 2)));
    for (final invalid in [0, -1, 1e-310, double.infinity, double.nan, 'wide']) {
      expect(() => MediaElementData.fromJson({..._encodedMedia(), 'aspectRatio': invalid}), throwsFormatException);
    }
  });

  test('every preset and an exact color stay apart in saved data', () {
    final colors = [
      for (final preset in CanvasPreset.values) PresetColor(preset),
      const ExactColor(0xffff9088),
      const ExactColor(0x00ff9088),
    ];
    expect(colors.toSet(), hasLength(colors.length));
    for (final color in colors) {
      final shape = ShapeElementData.fromJson(
        _encodedShape(),
      ).copyWith(strokeColor: color, fillColor: color, labelColor: color);
      expect(ShapeElementData.fromJson(jsonDecode(jsonEncode(shape.toJson()))), shape);
    }
  });

  test('unknown document versions are rejected', () {
    for (final (version, message) in [
      (CanvasDocument.version - 1, 'Unsupported document version'),
      (CanvasDocument.version + 1, 'Unsupported document version'),
      (2.5, 'value must be an integer'),
    ]) {
      expect(() => CanvasDocument.fromJson({..._document(), 'version': version}), _rejects(message));
    }
  });

  test('theme-default text colors round-trip, copy, and retain explicit overrides', () {
    const style = TextNodeStyle(fontFamily: 'Inter', background: BlockBackgroundKind.glass);
    expect(style.toJson(), isNot(contains('color')));
    for (final json in [style.toJson(), style.toJson()..['color'] = null]) {
      final restored = TextNodeStyle.fromJson(jsonDecode(jsonEncode(json)));
      expect(restored.color, isNull);
      expect(restored.fontFamily, style.fontFamily);
      expect(restored.background, style.background);
      expect(restored.copyWith().toJson(), style.toJson());
      expect(restored.copyWith(background: BlockBackgroundKind.transparent).color, isNull);
    }
    final custom = style.copyWith(color: const ExactColor(0x80ABCDEF));
    expect(TextNodeStyle.fromJson(custom.toJson()).color, custom.color);
    expect(custom.copyWith(background: BlockBackgroundKind.card).color, custom.color);
  });

  test('text backgrounds round-trip and reject invalid or legacy styles', () {
    const defaultStyle = TextNodeStyle(fontFamily: 'Inter', color: ExactColor(0xff201C1A));
    expect(defaultStyle.background, BlockBackgroundKind.card);
    for (final background in BlockBackgroundKind.values) {
      final style = defaultStyle.copyWith(background: background);
      final restored = TextNodeStyle.fromJson(jsonDecode(jsonEncode(style.toJson())));
      expect(style.toJson()['background'], background.name);
      expect(restored.background, background);
      expect(restored.fontFamily, defaultStyle.fontFamily);
      expect(restored.color, defaultStyle.color);
    }
    final json = defaultStyle.toJson();
    for (final (invalid, message) in [
      ({...json, 'background': 'unsupported'}, '`unsupported` is not one of the supported values'),
      ({...json, 'background': true}, '`true` is not one of the supported values'),
      ({...json, 'background': null}, 'A value must be provided'),
      ({...json}..remove('background'), 'A value must be provided'),
      ({...json, 'noFill': false}, 'Unrecognized keys: [noFill]'),
    ]) {
      expect(() => TextNodeStyle.fromJson(invalid), _rejects(message), reason: '$invalid');
    }
  });

  test('rotation defaults to zero when omitted', () {
    for (final json in [_encodedText(), _encodedCode(), _encodedMedia(), _encodedShape()]) {
      final element = CanvasElementData.fromJson(json..remove('rotation')) as RotatingMemberData;
      expect(element.rotation, 0, reason: element.type);
    }
  });

  test('code backgrounds default to card and survive serialization and copying', () {
    var code = CodeElementData.fromJson(_encodedCode());
    expect(code.background, BlockBackgroundKind.card);
    for (final background in BlockBackgroundKind.values) {
      code = code.copyWith(background: background);
      final restored = CodeElementData.fromJson(jsonDecode(jsonEncode(code.toJson())));
      expect(restored.background, background);
      expect(code.copyWith(id: 'copy').background, background);
    }
    for (final invalid in ['unsupported', true, 1]) {
      expect(
        () => CodeElementData.fromJson(_encodedCode()..['background'] = invalid),
        throwsFormatException,
      );
    }
  });

  test('Text size is optional, strict, and only normalized when chosen', () {
    final legacy = TextElementData.fromJson(_encodedText()).style;
    final json = legacy.toJson();
    expect(legacy.fontSize, isNull);
    expect(json, _encodedText()['style']);

    final sized = legacy.copyWith(fontSize: 24);
    final restored = TextNodeStyle.fromJson({...json, 'fontSize': 24});
    expect(restored, sized);
    expect(restored.hashCode, sized.hashCode);
    expect(restored.copyWith().toJson()['fontSize'], 24.0);
    expect(restored.copyWith(fontSize: defaultTextFontSize), legacy);
    expect(restored.copyWith(clearFontSize: true), legacy);
    expect(TextNodeStyle.fromJson({...json, 'fontSize': 14}).copyWith().fontSize, 14);
    for (final invalid in [15, '24', double.nan, double.infinity]) {
      expect(() => TextNodeStyle.fromJson({...json, 'fontSize': invalid}), throwsFormatException);
    }
  });

  test('shape text and label style default, round-trip, copy, and decode strictly', () {
    final legacy = ShapeElementData.fromJson(_encodedShape());
    expect(legacy.text, '');
    expect(legacy.toJson()['text'], '');
    expect(legacy.labelFontSize, isNull);
    expect(legacy.labelFontFamily, isNull);
    expect(legacy.labelColor, isNull);
    for (final key in ['labelFontSize', 'labelFontFamily', 'labelColor']) {
      expect(legacy.toJson(), isNot(contains(key)));
    }

    const text = 'Shapes keep labels: café — 🪐';
    final shape = legacy.copyWith(
      text: text,
      labelFontSize: 18,
      labelFontFamily: 'Unavailable Family',
      labelColor: const ExactColor(0x802f6fde),
    );
    final restored = ShapeElementData.fromJson(jsonDecode(jsonEncode(shape.toJson())));
    expect(restored.text, text);
    expect(restored, shape);
    expect(restored.hashCode, shape.hashCode);
    expect(restored.copyWith().text, text);
    expect(restored.copyWith(text: '').text, '');
    expect(restored.copyWith().labelFontFamily, 'Unavailable Family');
    expect(restored.labelFontSize, 18);
    expect(restored.toJson()['labelColor'], 0x802f6fde);
    expect(restored.copyWith(clearLabelColor: true).labelColor, isNull);
    expect(restored.copyWith(labelFontSize: defaultShapeLabelFontSize).labelFontSize, isNull);
    expect(ShapeElementData.fromJson({..._encodedShape(), 'labelFontSize': 13}).copyWith().labelFontSize, 13);

    for (final (key, invalid) in [
      ('labelFontSize', 15),
      ('labelFontSize', '18'),
      ('labelFontSize', double.nan),
      ('labelFontFamily', ' \t'),
      ('labelFontFamily', 18),
      ('labelColor', -1),
      ('labelColor', 0x100000000),
      ('labelColor', 1.5),
    ]) {
      expect(() => ShapeElementData.fromJson({..._encodedShape(), key: invalid}), throwsFormatException);
    }

    for (final malformed in [null, 42, true, <String, Object?>{}]) {
      expect(
        () => ShapeElementData.fromJson(_encodedShape()..['text'] = malformed),
        throwsA(isA<FormatException>()),
      );
    }
  });

  test('unknown keys are rejected at every level', () {
    final text = _encodedText();
    Map<String, Object?> withExtra(String key) => {
      ...text,
      key: {...text[key]! as Map<String, Object?>, 'extra': true},
    };
    for (final invalid in [
      {..._document(), 'extra': true},
      _document(
        elements: [
          {...text, 'extra': true},
        ],
      ),
      for (final key in ['position', 'size', 'style']) _document(elements: [withExtra(key)]),
    ]) {
      expect(() => CanvasDocument.fromJson(invalid), _rejects('Unrecognized keys: [extra]'), reason: '$invalid');
    }
    expect(
      () => MediaElementData.fromJson({..._encodedMedia(), 'kind': 'link'}),
      _rejects('Unrecognized keys: [kind]'),
    );
    expect(
      () => PenElementData.fromJson({
        ..._encodedPen(),
        'size': {'width': 10.0, 'height': 10.0},
        'hitSlop': 0.0,
      }),
      _rejects('Unrecognized keys: [size, hitSlop]'),
    );
  });

  test('duplicate IDs are rejected across element types', () {
    expect(
      () => CanvasDocument.fromJson(
        _document(
          elements: [
            _encodedText(id: 'same'),
            _encodedCode(id: 'same'),
          ],
        ),
      ),
      _rejects('Duplicate canvas element id: same'),
    );
  });

  test('minimum dimensions are accepted', () {
    for (final element in [
      {
        ..._encodedText(),
        'size': {'width': textNodeMinimumWidth, 'height': textNodeMinimumHeight},
      },
      {
        ..._encodedShape(),
        'size': {'width': 32.0, 'height': 32.0},
      },
      {..._encodedMedia(), 'width': 120.0},
    ]) {
      final document = CanvasDocument.fromJson(_document(elements: [element]));
      expect(CanvasDocument.fromJson(document.toJson()), document);
    }
  });

  test('invalid element geometry is rejected', () {
    const belowMinimum = 'Element size is below the minimum';
    const invalidArrow = 'Invalid arrow geometry';
    for (final (element, key, value, message) in [
      (_encodedText(), 'position', {'x': double.infinity, 'y': 0}, 'offset.x must be finite'),
      (_encodedText(), 'size', {'width': 420.0}, 'Required keys are missing: height'),
      (_encodedText(), 'size', {'height': 220.0}, 'Required keys are missing: width'),
      (_encodedText(), 'size', {'width': double.nan, 'height': 220.0}, 'size.width must be finite'),
      (_encodedText(), 'size', {'width': 420.0, 'height': double.nan}, 'size.height must be finite'),
      (_encodedText(), 'size', {'width': textNodeMinimumWidth - 1, 'height': 220.0}, belowMinimum),
      (_encodedText(), 'size', {'width': 420.0, 'height': textNodeMinimumHeight - 1}, belowMinimum),
      (_encodedText(), 'rotation', double.infinity, 'rotation must be finite'),
      (_encodedCode(), 'rotation', double.infinity, 'rotation must be finite'),
      (_encodedMedia(), 'rotation', double.infinity, 'rotation must be finite'),
      (_encodedShape(), 'rotation', double.infinity, 'rotation must be finite'),
      (_encodedMedia(), 'width', mediaNodeMinimumWidth - 1, belowMinimum),
      (_encodedShape(), 'size', {'width': 31.0, 'height': 32.0}, belowMinimum),
      (_encodedShape(), 'strokeWidth', 0.0, 'strokeWidth must be positive'),
      (_encodedPen(), 'points', <Object?>[], 'Invalid stroke geometry'),
      (_encodedPen(), 'streamline', -0.25, 'Invalid stroke geometry'),
      (_encodedPen(), 'streamline', 1.25, 'Invalid stroke geometry'),
      (_encodedPen(), 'streamline', double.nan, 'streamline must be finite'),
      (_encodedArrow(), 'controls', <Object?>[], invalidArrow),
      (
        _encodedArrow(),
        'controls',
        [
          {'x': double.nan, 'y': 0},
        ],
        'offset.x must be finite',
      ),
      (
        _encodedArrow(),
        'controls',
        [
          {'x': 1},
        ],
        'Required keys are missing: y',
      ),
      (_encodedArrow(), 'controls', null, 'There is a problem with "controls"'),
      (_encodedArrow(), 'strokeWidth', arrowStrokeWidthMinimum - 0.1, invalidArrow),
      (_encodedArrow(), 'strokeWidth', arrowStrokeWidthMaximum + 0.1, invalidArrow),
    ]) {
      expect(
        () => CanvasDocument.fromJson(
          _document(
            elements: [
              {...element, key: value},
            ],
          ),
        ),
        _rejects(message),
        reason: '${element['type']} $key: $value',
      );
    }
  });

  test('invalid element kinds, languages, colors and fonts are rejected', () {
    Map<String, Object?> textStyle(String key, String value) => {
      ..._encodedText()['style']! as Map<String, Object?>,
      key: value,
    };
    for (final (element, key, value, message) in [
      (_encodedShape(), 'kind', 'star', '`star` is not one of the supported values'),
      (_encodedShape(), 'strokeColor', -1, 'color must be an ARGB integer'),
      (_encodedShape(), 'strokeColor', 1.5, 'value must be an integer'),
      (_encodedShape(), 'fillColor', 'White', 'color must be a known preset'),
      (_encodedShape(), 'labelColor', 'teal', 'color must be a known preset'),
      (_encodedCode(), 'language', 'unknown', '`unknown` is not one of the supported values'),
      (_encodedArrow(), 'color', -1, 'color must be an ARGB integer'),
      (_encodedArrow(), 'strokeStyle', 'dotted', '`dotted` is not one of the supported values'),
      (_encodedText(), 'style', textStyle('fontFamily', '   '), 'style.fontFamily must not be blank'),
      (_encodedText(), 'style', textStyle('color', '#201C1A'), 'color must be a known preset'),
    ]) {
      expect(
        () => CanvasDocument.fromJson(
          _document(
            elements: [
              {...element, key: value},
            ],
          ),
        ),
        _rejects(message),
        reason: '${element['type']} $key: $value',
      );
    }
  });

  test('arrow width boundaries round trip', () {
    for (final width in [arrowStrokeWidthMinimum, arrowStrokeWidthMaximum]) {
      final arrow = ArrowElementData.fromJson(_encodedArrow()..['strokeWidth'] = width);
      expect(ArrowElementData.fromJson(arrow.toJson()).strokeWidth, width);
    }
  });

  test('arrow attachments round trip with targets on either side of the arrow', () {
    final shape = _encodedShape();
    final code = _encodedCode();
    final document = CanvasDocument.fromJson(
      _document(
        elements: [
          shape,
          _encodedArrow()
            ..['startAttachment'] = {'targetId': shape['id'], 'side': 'left'}
            ..['endAttachment'] = {'targetId': code['id'], 'side': 'top'}
            ..['end'] = {'x': 0.0, 'y': 0.0},
          code,
        ],
      ),
    );
    final arrow = document.elements[1] as ArrowElementData;
    expect(arrow.start, arrow.end);
    expect(arrow.startAttachment, ArrowAttachment(targetId: shape['id']! as String, side: ArrowAnchorSide.left));
    expect(arrow.endAttachment, const ArrowAttachment(targetId: 'code-1', side: ArrowAnchorSide.top));
    final decoded = CanvasDocument.fromJson(jsonDecode(jsonEncode(document.toJson())));
    expect(decoded, document);
    expect(decoded.hashCode, document.hashCode);

    const replacement = ArrowAttachment(targetId: 'code-1', side: ArrowAnchorSide.bottom);
    final changed = arrow.copyWith(startAttachment: replacement, clearEndAttachment: true);
    expect(changed.startAttachment, replacement);
    expect(changed.endAttachment, isNull);
    expect(changed, isNot(arrow));
    expect(changed.toJson(), isNot(contains('endAttachment')));
    expect(arrow.copyWith(clearStartAttachment: true).endAttachment, arrow.endAttachment);
  });

  test('every eligible target type accepts a relationship', () {
    for (final target in [_encodedShape(), _encodedText(), _encodedCode(), _encodedMedia()]) {
      final document = CanvasDocument.fromJson(
        _document(
          elements: [
            _encodedArrow()..['endAttachment'] = {'targetId': target['id'], 'side': 'right'},
            target,
          ],
        ),
      );
      expect(isArrowAttachmentTarget(document.elements.last), isTrue);
    }
  });

  test('legacy free arrows omit attachment keys and accept coincident endpoints', () {
    final encoded = _encodedArrow()..['end'] = {'x': 0.0, 'y': 0.0};
    final arrow = ArrowElementData.fromJson(encoded);
    expect(arrow.startAttachment, isNull);
    expect(arrow.endAttachment, isNull);
    expect(arrow.start, arrow.end);
    expect(arrow.toJson(), allOf(isNot(contains('startAttachment')), isNot(contains('endAttachment'))));
  });

  test('attachment fields reject invalid values and relationships', () {
    final shape = _encodedShape();
    for (final invalid in [
      null,
      'shape',
      {'targetId': 1, 'side': 'top'},
      {'targetId': '', 'side': 'top'},
      {'targetId': shape['id']},
      {'side': 'top'},
      {'targetId': shape['id'], 'side': 'middle'},
      {'targetId': shape['id'], 'side': 'top', 'extra': true},
      {'targetId': 'missing', 'side': 'top'},
      {'targetId': 'pen-1', 'side': 'top'},
      {'targetId': 'arrow-1', 'side': 'top'},
    ]) {
      for (final key in ['startAttachment', 'endAttachment']) {
        expect(
          () => CanvasDocument.fromJson(
            _document(elements: [_encodedArrow()..[key] = invalid, shape, _encodedPen()]),
          ),
          throwsFormatException,
          reason: '$key: $invalid',
        );
      }
    }
    expect(
      () => validateArrowAttachment(
        const ArrowAttachment(targetId: 'different-id', side: ArrowAnchorSide.left),
        ShapeElementData.fromJson(shape),
      ),
      throwsFormatException,
    );
  });
}

// ---------- Helpers ----------

Matcher _rejects(String message) =>
    throwsA(isA<FormatException>().having((error) => error.message, 'message', contains(message)));

// ---------- Fixtures ----------

Map<String, Object?> _document({
  int version = CanvasDocument.version,
  List<Map<String, Object?>>? elements,
}) {
  return {
    'version': version,
    'background': 'dotGrid',
    'elements': elements ?? [_encodedText()],
  };
}

Map<String, Object?> _outlineEntry(String id, [List<Object?>? children]) => {
  'elementId': id,
  'children': ?children,
};

Map<String, Object?> _encodedText({String id = 'text-1'}) => {
  'id': id,
  'type': 'text',
  'position': {'x': 0.0, 'y': 0.0},
  'size': <String, Object?>{'width': 420.0, 'height': 220.0},
  'rotation': 0.0,
  'markdown': '',
  'style': <String, Object?>{'fontFamily': 'Source Serif 4', 'color': 0xff201C1A, 'background': 'card'},
};

Map<String, Object?> _encodedCode({String id = 'code-1'}) => {
  'id': id,
  'type': 'code',
  'position': {'x': 0.0, 'y': 0.0},
  'size': {'width': 280.0, 'height': 240.0},
  'language': 'dart',
  'source': '',
  'title': '',
  'showLineNumbers': true,
  'rotation': 0.0,
};

Map<String, Object?> _encodedShape() => {
  'id': 'shape',
  'type': 'shape',
  'kind': 'rectangle',
  'position': {'x': 0.0, 'y': 0.0},
  'size': {'width': 80.0, 'height': 80.0},
  'strokeColor': 0xff000000,
  'fillColor': null,
  'strokeWidth': 2.0,
  'rotation': 0.0,
};

Map<String, Object?> _encodedMedia() => {
  'id': 'media',
  'type': 'media',
  'position': {'x': 0.0, 'y': 0.0},
  'width': 480.0,
  'url': '',
  'rotation': 0.0,
};

Map<String, Object?> _encodedPen() => {
  'id': 'pen-1',
  'type': 'pen',
  'position': {'x': 0.0, 'y': 0.0},
  'color': 0,
  'width': 1.0,
  'streamline': penStreamlineDefault,
  'points': [
    {'x': 0.0, 'y': 0.0, 'pressure': 0.0},
  ],
};

Map<String, Object?> _encodedArrow() => {
  'id': 'arrow-1',
  'type': 'arrow',
  'start': {'x': 0.0, 'y': 0.0},
  'controls': [
    {'x': 2.0, 'y': 2.0},
  ],
  'end': {'x': 4.0, 'y': 0.0},
  'color': 0xff000000,
  'strokeStyle': 'solid',
  'strokeWidth': 2.0,
};
