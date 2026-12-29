// Defines immutable saved element values and document enums.
// Shared by editing, storage, clipboard, and project transfer.

// Immutable values stay independent of Flutter metadata.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes

part of 'canvas_document.dart';

// ---------- Types ----------

/// Identifies the geometry rendered by a shape element.
/// Used by shape tools, models, and document serialization.
enum ShapeKind {
  rectangle,
  roundedRectangle,
  ellipse,
  diamond,
  triangle,
  hexagon,
}

/// Identifies how an arrow shaft is rendered.
/// Used by arrow tools, models, and document serialization.
enum ArrowStrokeStyle { solid, dashed }

enum ArrowAnchorSide { top, right, bottom, left }

/// Identifies the background treatment of text and code blocks.
/// Used by block settings, rendering, and document serialization.
enum BlockBackgroundKind { transparent, card, glass }

enum CanvasBackgroundKind { dotGrid, plain }

enum CodeLanguage {
  python,
  typescript,
  javascript,
  java,
  csharp,
  cpp,
  c,
  go,
  rust,
  sql,
  bash,
  kotlin,
  swift,
  php,
  ruby,
  dart,
  html,
  css,
  json,
  yaml,
  markdown,
  plainText,
}

/// Defines the shared identity and serialization contract for canvas elements.
/// Used by document parsing and every concrete editor element model.
sealed class CanvasElementData {
  // ---------- Construction ----------

  const CanvasElementData(this.id, this.type, {this.autoArrange = true, this.locked = false});

  factory CanvasElementData.fromJson(Object? json) {
    final value = _jsonMap(json, 'element');
    return switch (value['type']) {
      'frame' => FrameElementData.fromJson(value),
      'text' => TextElementData.fromJson(value),
      'code' => CodeElementData.fromJson(value),
      'media' => MediaElementData.fromJson(value),
      'shape' => ShapeElementData.fromJson(value),
      'pen' => PenElementData.fromJson(value),
      'arrow' => ArrowElementData.fromJson(value),
      final type when type is String => throw FormatException(
        'Unknown canvas element type: $type',
      ),
      _ => throw const FormatException('element.type must be a string'),
    };
  }

  // ---------- State ----------

  final String id;
  final String type;
  @JsonKey(disallowNullValue: true)
  final bool autoArrange;
  @JsonKey(disallowNullValue: true, toJson: _writeTrue)
  final bool locked;

  // ---------- Interface ----------

  Map<String, Object?> toJson();

  CanvasElementData copyWith({String? id, bool? autoArrange, bool? locked});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanvasElementData &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          type == other.type &&
          autoArrange == other.autoArrange &&
          locked == other.locked &&
          _sameElement(this, other);

  @override
  int get hashCode => Object.hash(id, type, autoArrange, locked, _elementHash(this));

  void validate() => _validateElement(this);

  // ---------- Validation ----------

  void validateType(String expected) {
    if (id.isEmpty) throw const FormatException('element.id must not be empty');
    if (type != expected) {
      throw FormatException('element.type must be $expected');
    }
  }
}

sealed class FrameMemberData extends CanvasElementData {
  const FrameMemberData(super.id, super.type, {super.autoArrange, super.locked, this.frameId, this.autoFrame = true});
  @JsonKey(disallowNullValue: true)
  final String? frameId;
  @JsonKey(disallowNullValue: true, toJson: _writeFalse)
  final bool autoFrame;
  @override
  FrameMemberData copyWith({
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
  });

  @override
  bool operator ==(Object other) =>
      other is FrameMemberData && frameId == other.frameId && autoFrame == other.autoFrame && super == other;
  @override
  int get hashCode => Object.hash(super.hashCode, frameId, autoFrame);
}

@_strictJson
final class FrameElementData extends CanvasElementData {
  const FrameElementData({
    required String id,
    required this.position,
    required this.size,
    required this.color,
    this.name = '',
    super.locked,
  }) : super(id, 'frame', autoArrange: false);
  FrameElementData._json({
    required String id,
    required String type,
    required this.position,
    required this.size,
    required this.color,
    required this.name,
    super.locked,
    super.autoArrange = false,
  }) : super(id, type);
  factory FrameElementData.fromJson(Object? json) => _decode(json, 'frame', _$FrameElementDataFromJson)
    ..validateType('frame')
    ..validate();
  @_OffsetConverter()
  final Offset position;
  @_SizeConverter()
  final Size size;
  @_ArgbColorConverter()
  final Color color;
  final String name;
  @JsonKey(includeFromJson: false, includeToJson: false)
  String get displayName => name.trim().isEmpty ? 'Untitled frame' : name;
  @override
  Map<String, Object?> toJson() => _$FrameElementDataToJson(this);
  @override
  FrameElementData copyWith({
    String? id,
    bool? locked,
    bool? autoArrange,
    Offset? position,
    Size? size,
    Color? color,
    String? name,
  }) {
    if (autoArrange == true) throw ArgumentError.value(autoArrange, 'autoArrange', 'Frames cannot auto-arrange');
    return FrameElementData(
      id: id ?? this.id,
      locked: locked ?? this.locked,
      position: position ?? this.position,
      size: size ?? this.size,
      color: color ?? this.color,
      name: name ?? this.name,
    );
  }
}

/// Stores the editable geometry and appearance of a shape element.
/// Used by the shape tool and its canvas model.
@_strictJson
final class ShapeElementData extends FrameMemberData {
  // ---------- Construction ----------

  ShapeElementData({
    required String id,
    required this.kind,
    required this.position,
    required this.size,
    required this.strokeColor,
    required this.fillColor,
    required this.strokeWidth,
    this.text = '',
    this.labelFontSize,
    this.labelFontFamily,
    this.labelColor,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : super(id, 'shape');

  ShapeElementData._json({
    required String id,
    required String type,
    required this.kind,
    required this.position,
    required this.size,
    required this.strokeColor,
    required this.fillColor,
    required this.strokeWidth,
    required this.text,
    required this.labelFontSize,
    required this.labelFontFamily,
    required this.labelColor,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : super(id, type);

  factory ShapeElementData.fromJson(Object? json) {
    final value = _jsonMap(json, 'shape element');
    if (value.containsKey('text') && value['text'] is! String) {
      throw const FormatException('shape.text must be a string');
    }
    return _decode(value, 'shape element', _$ShapeElementDataFromJson)
      ..validateType('shape')
      ..validate();
  }

  // ---------- State ----------

  final ShapeKind kind;
  @_OffsetConverter()
  final Offset position;
  @_SizeConverter()
  final Size size;
  @_ArgbColorConverter()
  final Color strokeColor;
  @JsonKey(fromJson: _nullableArgbFromJson, toJson: _nullableArgbToJson)
  final Color? fillColor;
  final double strokeWidth;
  @JsonKey(defaultValue: '')
  final String text;
  final double? labelFontSize;
  final String? labelFontFamily;
  @JsonKey(fromJson: _nullableArgbFromJson, toJson: _nullableArgbToJson)
  final Color? labelColor;

  // ---------- Serialization ----------

  @override
  Map<String, Object?> toJson() => _$ShapeElementDataToJson(this);

  // ---------- Copying ----------

  @override
  ShapeElementData copyWith({
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    ShapeKind? kind,
    Offset? position,
    Size? size,
    Color? strokeColor,
    Color? fillColor,
    bool clearFillColor = false,
    double? strokeWidth,
    String? text,
    double? labelFontSize,
    String? labelFontFamily,
    Color? labelColor,
    bool clearLabelColor = false,
  }) => ShapeElementData(
    autoArrange: autoArrange ?? this.autoArrange,
    locked: locked ?? this.locked,
    frameId: clearFrameId ? null : frameId ?? this.frameId,
    autoFrame: autoFrame ?? this.autoFrame,
    id: id ?? this.id,
    kind: kind ?? this.kind,
    position: position ?? this.position,
    size: size ?? this.size,
    strokeColor: strokeColor ?? this.strokeColor,
    fillColor: clearFillColor ? null : fillColor ?? this.fillColor,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    text: text ?? this.text,
    labelFontSize: labelFontSize == defaultShapeLabelFontSize ? null : labelFontSize ?? this.labelFontSize,
    labelFontFamily: labelFontFamily ?? this.labelFontFamily,
    labelColor: clearLabelColor ? null : labelColor ?? this.labelColor,
  );
}

typedef PdfPosition = ({int page, double offset, double zoom});
const PdfPosition initialPdfPosition = (page: 1, offset: 0.0, zoom: 1.0);
typedef PdfView = ({String title, double height, PdfPosition position});

PdfView newPdfView(String fileName) => (
  title: fileName.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), ''),
  height: pdfDefaultSize.height,
  position: initialPdfPosition,
);

/// Stores the position, width, rotation, and source URL of a media element.
/// Used by media nodes and document attachment handling.
@_strictJson
final class MediaElementData extends FrameMemberData {
  // ---------- Construction ----------

  MediaElementData({
    required String id,
    required this.position,
    required this.width,
    required this.url,
    this.pdf,
    this.aspectRatio,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
    this.rotation = 0,
  }) : super(id, 'media');

  MediaElementData._json({
    required String id,
    required String type,
    required this.position,
    required this.width,
    required this.url,
    required this.rotation,
    this.pdf,
    this.aspectRatio,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : super(id, type);

  factory MediaElementData.fromJson(Object? json) => _decode(json, 'media element', _$MediaElementDataFromJson)
    ..validateType('media')
    ..validate();

  // ---------- State ----------

  @_OffsetConverter()
  final Offset position;
  final double width;
  final String url;
  @JsonKey(fromJson: _pdfFromJson, toJson: _pdfToJson)
  final PdfView? pdf;

  /// Image width divided by height, or null until the source has been measured.
  final double? aspectRatio;
  @JsonKey(defaultValue: 0.0)
  final double rotation;

  // ---------- Serialization ----------

  @override
  Map<String, Object?> toJson() => _$MediaElementDataToJson(this);

  // ---------- Copying ----------

  MediaElementData withPdfPosition(PdfPosition position) => copyWith(
    pdf: (height: pdf!.height, title: pdf!.title, position: position),
  );

  @override
  MediaElementData copyWith({
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    Offset? position,
    double? width,
    String? url,
    PdfView? pdf,
    double? aspectRatio,
    double? rotation,
  }) {
    final changedSource = url != null && url != this.url;
    final newPdf = changedSource && isPdfReference(url);
    return MediaElementData(
      autoArrange: autoArrange ?? this.autoArrange,
      locked: locked ?? this.locked,
      frameId: clearFrameId ? null : frameId ?? this.frameId,
      autoFrame: autoFrame ?? this.autoFrame,
      id: id ?? this.id,
      position: position ?? this.position,
      width: width ?? (newPdf ? pdfDefaultSize.width : this.width),
      url: url ?? this.url,
      pdf:
          pdf ??
          (newPdf
              ? newPdfView('')
              : changedSource
              ? null
              : this.pdf),
      aspectRatio: aspectRatio ?? (changedSource ? null : this.aspectRatio),
      rotation: rotation ?? this.rotation,
    );
  }
}

/// Stores the font, color, and background settings applied to a text element.
/// Used by text element data and the text editor model.
@_strictJson
final class TextNodeStyle {
  // ---------- Construction ----------

  const TextNodeStyle({
    required this.fontFamily,
    this.fontSize,
    this.color,
    this.background = BlockBackgroundKind.card,
  });

  const TextNodeStyle._json({
    required this.fontFamily,
    required this.fontSize,
    required this.color,
    required this.background,
  });

  factory TextNodeStyle.fromJson(Object? json) => _decode(json, 'style', _$TextNodeStyleFromJson).._validate();

  void _validate() {
    _validateFontFamily(fontFamily, 'style.fontFamily');
    _validateFontSize(fontSize, 'style.fontSize');
  }

  // ---------- State ----------

  final String fontFamily;
  final double? fontSize;

  /// Null uses the theme's heading and body colors.
  @_TextColorConverter()
  final Color? color;
  final BlockBackgroundKind background;

  // ---------- Copying ----------

  TextNodeStyle copyWith({
    String? fontFamily,
    double? fontSize,
    bool clearFontSize = false,
    Color? color,
    bool clearColor = false,
    BlockBackgroundKind? background,
  }) {
    return TextNodeStyle(
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: clearFontSize || fontSize == defaultTextFontSize ? null : fontSize ?? this.fontSize,
      color: clearColor ? null : color ?? this.color,
      background: background ?? this.background,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TextNodeStyle &&
          (fontFamily, fontSize, color, background) ==
              (other.fontFamily, other.fontSize, other.color, other.background);

  @override
  int get hashCode => Object.hash(fontFamily, fontSize, color, background);

  // ---------- Serialization ----------

  Map<String, Object?> toJson() => _$TextNodeStyleToJson(this);
}

/// Stores editable text content, layout, rotation, and styling.
/// Used by text blocks and document serialization.
@_strictJson
final class TextElementData extends FrameMemberData {
  // ---------- Construction ----------

  TextElementData({
    required String id,
    required this.position,
    required double width,
    required double? height,
    required this.markdown,
    required this.style,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
    this.rotation = 0,
  }) : textSize = (width: width, height: height),
       super(id, 'text');

  TextElementData._json({
    required String id,
    required String type,
    required this.position,
    required this.textSize,
    required this.markdown,
    required this.style,
    required this.rotation,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : super(id, type);

  factory TextElementData.fromJson(Object? json) => _decode(json, 'text element', _$TextElementDataFromJson)
    ..validateType('text')
    ..validate();

  // ---------- State ----------

  @_OffsetConverter()
  final Offset position;
  @JsonKey(name: 'size', fromJson: _textSizeFromJson, toJson: _textSizeToJson)
  final ({double width, double? height}) textSize;
  final String markdown;
  final TextNodeStyle style;
  final double rotation;

  @JsonKey(includeFromJson: false, includeToJson: false)
  double get width => textSize.width;

  @JsonKey(includeFromJson: false, includeToJson: false)
  double? get height => textSize.height;

  // ---------- Serialization ----------

  @override
  Map<String, Object?> toJson() => _$TextElementDataToJson(this);

  // ---------- Copying ----------

  @override
  TextElementData copyWith({
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    Offset? position,
    double? width,
    double? height,
    bool clearHeight = false,
    String? markdown,
    TextNodeStyle? style,
    double? rotation,
  }) => TextElementData(
    autoArrange: autoArrange ?? this.autoArrange,
    locked: locked ?? this.locked,
    frameId: clearFrameId ? null : frameId ?? this.frameId,
    autoFrame: autoFrame ?? this.autoFrame,
    id: id ?? this.id,
    position: position ?? this.position,
    width: width ?? this.width,
    height: clearHeight ? null : height ?? this.height,
    markdown: markdown ?? this.markdown,
    style: style ?? this.style,
    rotation: rotation ?? this.rotation,
  );
}

/// Stores code content, presentation settings, position, size, and rotation.
/// Used by code block models and document serialization.
@_strictJson
final class CodeElementData extends FrameMemberData {
  // ---------- Construction ----------

  CodeElementData({
    required String id,
    required this.position,
    required this.size,
    required this.language,
    required this.source,
    required this.title,
    required this.showLineNumbers,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
    this.background = BlockBackgroundKind.card,
    this.rotation = 0,
  }) : super(id, 'code');

  CodeElementData._json({
    required String id,
    required String type,
    required this.position,
    required this.size,
    required this.language,
    required this.source,
    required this.title,
    required this.showLineNumbers,
    required this.background,
    required this.rotation,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : super(id, type);

  factory CodeElementData.fromJson(Object? json) => _decode(json, 'code element', _$CodeElementDataFromJson)
    ..validateType('code')
    ..validate();

  // ---------- State ----------

  @_OffsetConverter()
  final Offset position;
  @_SizeConverter()
  final Size size;
  final CodeLanguage language;
  final String source;
  final String title;
  final bool showLineNumbers;
  @JsonKey(defaultValue: BlockBackgroundKind.card)
  final BlockBackgroundKind background;
  @JsonKey(defaultValue: 0.0)
  final double rotation;

  // ---------- Serialization ----------

  @override
  Map<String, Object?> toJson() => _$CodeElementDataToJson(this);

  // ---------- Copying ----------

  @override
  CodeElementData copyWith({
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    Offset? position,
    Size? size,
    CodeLanguage? language,
    String? source,
    String? title,
    bool? showLineNumbers,
    BlockBackgroundKind? background,
    double? rotation,
  }) => CodeElementData(
    autoArrange: autoArrange ?? this.autoArrange,
    locked: locked ?? this.locked,
    frameId: clearFrameId ? null : frameId ?? this.frameId,
    autoFrame: autoFrame ?? this.autoFrame,
    id: id ?? this.id,
    position: position ?? this.position,
    size: size ?? this.size,
    language: language ?? this.language,
    source: source ?? this.source,
    title: title ?? this.title,
    showLineNumbers: showLineNumbers ?? this.showLineNumbers,
    background: background ?? this.background,
    rotation: rotation ?? this.rotation,
  );
}

/// Stores a sampled pen position and its input pressure.
/// Used by pen strokes during rendering and serialization.
@_strictJson
final class PenPointData {
  // ---------- Construction ----------

  const PenPointData(this.position, {required this.pressure});

  PenPointData._json({
    required double x,
    required double y,
    required this.pressure,
  }) : position = Offset(x, y);

  factory PenPointData.fromJson(Object? json) {
    final point = _decode(json, 'pen point', _$PenPointDataFromJson);
    _validateFinite(point.x, 'point.x');
    _validateFinite(point.y, 'point.y');
    _validateFinite(point.pressure, 'point.pressure');
    if (point.pressure < 0 || point.pressure > 1) {
      throw const FormatException('point.pressure must be between 0 and 1');
    }
    return point;
  }

  // ---------- State ----------

  @JsonKey(includeFromJson: false, includeToJson: false)
  final Offset position;
  final double pressure;

  double get x => position.dx;
  double get y => position.dy;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is PenPointData && (position, pressure) == (other.position, other.pressure);

  @override
  int get hashCode => Object.hash(position, pressure);

  // ---------- Serialization ----------

  Map<String, Object?> toJson() => _$PenPointDataToJson(this);
}

/// Stores the sampled path and appearance of a freehand pen stroke.
/// Used by pen stroke models and document serialization.
@_strictJson
final class PenElementData extends FrameMemberData {
  // ---------- Construction ----------

  PenElementData({
    required String id,
    required this.position,
    required this.size,
    required this.hitSlop,
    required List<PenPointData> points,
    required this.color,
    required this.width,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
    this.streamline = penStreamlineDefault,
  }) : points = List.unmodifiable(points),
       super(id, 'pen');

  PenElementData._json({
    required String id,
    required String type,
    required this.position,
    required this.size,
    required this.hitSlop,
    required List<PenPointData> points,
    required this.color,
    required this.width,
    required this.streamline,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : points = List.unmodifiable(points),
       super(id, type);

  PenElementData._copy(
    PenElementData original, {
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    Offset? position,
    Size? size,
    double? hitSlop,
    List<PenPointData>? points,
    Color? color,
    double? width,
    double? streamline,
  }) : position = position ?? original.position,
       size = size ?? original.size,
       hitSlop = hitSlop ?? original.hitSlop,
       points = points == null ? original.points : List.unmodifiable(points),
       color = color ?? original.color,
       width = width ?? original.width,
       streamline = streamline ?? original.streamline,
       super(
         id ?? original.id,
         original.type,
         autoArrange: autoArrange ?? original.autoArrange,
         locked: locked ?? original.locked,
         frameId: clearFrameId ? null : frameId ?? original.frameId,
         autoFrame: autoFrame ?? original.autoFrame,
       );

  factory PenElementData.fromJson(Object? json) => _decode(json, 'pen element', _$PenElementDataFromJson)
    ..validateType('pen')
    ..validate();

  // ---------- State ----------

  @_OffsetConverter()
  final Offset position;
  @_SizeConverter()
  final Size size;
  final double hitSlop;
  final List<PenPointData> points;
  @_ArgbColorConverter()
  final Color color;
  final double width;
  final double streamline;

  // ---------- Serialization ----------

  @override
  Map<String, Object?> toJson() => _$PenElementDataToJson(this);

  // ---------- Copying ----------

  @override
  PenElementData copyWith({
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    Offset? position,
    Size? size,
    double? hitSlop,
    List<PenPointData>? points,
    Color? color,
    double? width,
    double? streamline,
  }) => PenElementData._copy(
    this,
    id: id,
    autoArrange: autoArrange,
    locked: locked,
    frameId: frameId,
    clearFrameId: clearFrameId,
    autoFrame: autoFrame,
    position: position,
    size: size,
    hitSlop: hitSlop,
    points: points,
    color: color,
    width: width,
    streamline: streamline,
  );
}

@_strictJson
final class ArrowAttachment {
  const ArrowAttachment({required this.targetId, required this.side});

  const ArrowAttachment._json({required this.targetId, required this.side});

  factory ArrowAttachment.fromJson(Object? json) {
    final attachment = _decode(json, 'arrow attachment', _$ArrowAttachmentFromJson);
    if (attachment.targetId.isEmpty) {
      throw const FormatException('Arrow attachment targetId must not be empty');
    }
    return attachment;
  }

  final String targetId;
  final ArrowAnchorSide side;

  Map<String, Object?> toJson() => _$ArrowAttachmentToJson(this);

  @override
  bool operator ==(Object other) => other is ArrowAttachment && targetId == other.targetId && side == other.side;

  @override
  int get hashCode => Object.hash(targetId, side);
}

/// Stores the control points and attachments that define a curved arrow.
/// Used by arrow models and document serialization.
@_strictJson
final class ArrowElementData extends FrameMemberData {
  // ---------- Construction ----------

  ArrowElementData({
    required String id,
    required this.start,
    required List<Offset> controls,
    required this.end,
    required this.color,
    required this.strokeStyle,
    required this.strokeWidth,
    this.startAttachment,
    this.endAttachment,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : controls = List.unmodifiable(controls),
       super(id, 'arrow');

  ArrowElementData._json({
    required String id,
    required String type,
    required this.start,
    required List<Offset> controls,
    required this.end,
    required this.color,
    required this.strokeStyle,
    required this.strokeWidth,
    this.startAttachment,
    this.endAttachment,
    super.autoArrange,
    super.locked,
    super.frameId,
    super.autoFrame,
  }) : controls = List.unmodifiable(controls),
       super(id, type);

  ArrowElementData._copy(
    ArrowElementData original, {
    required bool clearStartAttachment,
    required bool clearEndAttachment,
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    Offset? start,
    List<Offset>? controls,
    Offset? end,
    Color? color,
    ArrowStrokeStyle? strokeStyle,
    double? strokeWidth,
    ArrowAttachment? startAttachment,
    ArrowAttachment? endAttachment,
  }) : start = start ?? original.start,
       controls = controls == null ? original.controls : List.unmodifiable(controls),
       end = end ?? original.end,
       color = color ?? original.color,
       strokeStyle = strokeStyle ?? original.strokeStyle,
       strokeWidth = strokeWidth ?? original.strokeWidth,
       startAttachment = clearStartAttachment ? null : startAttachment ?? original.startAttachment,
       endAttachment = clearEndAttachment ? null : endAttachment ?? original.endAttachment,
       super(
         id ?? original.id,
         original.type,
         autoArrange: autoArrange ?? original.autoArrange,
         locked: locked ?? original.locked,
         frameId: clearFrameId ? null : frameId ?? original.frameId,
         autoFrame: autoFrame ?? original.autoFrame,
       );

  factory ArrowElementData.fromJson(Object? json) => _decode(json, 'arrow element', _$ArrowElementDataFromJson)
    ..validateType('arrow')
    ..validate();

  // ---------- State ----------

  @_OffsetConverter()
  final Offset start;
  @_OffsetConverter()
  final List<Offset> controls;
  @_OffsetConverter()
  final Offset end;
  @_ArgbColorConverter()
  final Color color;
  final ArrowStrokeStyle strokeStyle;
  final double strokeWidth;
  @JsonKey(disallowNullValue: true)
  final ArrowAttachment? startAttachment;
  @JsonKey(disallowNullValue: true)
  final ArrowAttachment? endAttachment;

  // ---------- Serialization ----------

  @override
  Map<String, Object?> toJson() => _$ArrowElementDataToJson(this);

  // ---------- Copying ----------

  @override
  ArrowElementData copyWith({
    String? id,
    bool? autoArrange,
    bool? locked,
    String? frameId,
    bool clearFrameId = false,
    bool? autoFrame,
    Offset? start,
    List<Offset>? controls,
    Offset? end,
    Color? color,
    ArrowStrokeStyle? strokeStyle,
    double? strokeWidth,
    ArrowAttachment? startAttachment,
    ArrowAttachment? endAttachment,
    bool clearStartAttachment = false,
    bool clearEndAttachment = false,
  }) => ArrowElementData._copy(
    this,
    clearStartAttachment: clearStartAttachment,
    clearEndAttachment: clearEndAttachment,
    id: id,
    autoArrange: autoArrange,
    locked: locked,
    frameId: frameId,
    clearFrameId: clearFrameId,
    autoFrame: autoFrame,
    start: start,
    controls: controls,
    end: end,
    color: color,
    strokeStyle: strokeStyle,
    strokeWidth: strokeWidth,
    startAttachment: startAttachment,
    endAttachment: endAttachment,
  );
}

// ---------- Value comparison and edit validation ----------

bool _valuesEqual<T>(List<T> first, List<T> second) {
  if (identical(first, second)) return true;
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}

bool _sameElement(CanvasElementData first, CanvasElementData second) => switch ((first, second)) {
  (final FrameElementData a, final FrameElementData b) =>
    (a.position, a.size, a.name, a.color) == (b.position, b.size, b.name, b.color),
  (final ShapeElementData a, final ShapeElementData b) =>
    (
          a.kind,
          a.position,
          a.size,
          a.strokeColor,
          a.fillColor,
          a.strokeWidth,
          a.text,
          a.labelFontSize,
          a.labelFontFamily,
          a.labelColor,
        ) ==
        (
          b.kind,
          b.position,
          b.size,
          b.strokeColor,
          b.fillColor,
          b.strokeWidth,
          b.text,
          b.labelFontSize,
          b.labelFontFamily,
          b.labelColor,
        ),
  (final MediaElementData a, final MediaElementData b) =>
    (a.position, a.width, a.url, a.rotation, a.pdf, a.aspectRatio) ==
        (b.position, b.width, b.url, b.rotation, b.pdf, b.aspectRatio),
  (final TextElementData a, final TextElementData b) =>
    (a.position, a.textSize, a.markdown, a.style, a.rotation) ==
        (b.position, b.textSize, b.markdown, b.style, b.rotation),
  (final CodeElementData a, final CodeElementData b) =>
    (a.position, a.size, a.language, a.source, a.title, a.showLineNumbers, a.background, a.rotation) ==
        (b.position, b.size, b.language, b.source, b.title, b.showLineNumbers, b.background, b.rotation),
  (final PenElementData a, final PenElementData b) =>
    (a.position, a.size, a.hitSlop, a.color, a.width, a.streamline) ==
            (b.position, b.size, b.hitSlop, b.color, b.width, b.streamline) &&
        _valuesEqual(a.points, b.points),
  (final ArrowElementData a, final ArrowElementData b) =>
    (a.start, a.end, a.color, a.strokeStyle, a.strokeWidth, a.startAttachment, a.endAttachment) ==
            (b.start, b.end, b.color, b.strokeStyle, b.strokeWidth, b.startAttachment, b.endAttachment) &&
        _valuesEqual(a.controls, b.controls),
  _ => false,
};

int _elementHash(CanvasElementData value) => switch (value) {
  final FrameElementData a => Object.hash(a.position, a.size, a.name, a.color),
  final ShapeElementData a => Object.hash(
    a.kind,
    a.position,
    a.size,
    a.strokeColor,
    a.fillColor,
    a.strokeWidth,
    a.text,
    a.labelFontSize,
    a.labelFontFamily,
    a.labelColor,
  ),
  final MediaElementData a => Object.hash(a.position, a.width, a.url, a.rotation, a.pdf, a.aspectRatio),
  final TextElementData a => Object.hash(a.position, a.textSize, a.markdown, a.style, a.rotation),
  final CodeElementData a => Object.hash(
    a.position,
    a.size,
    a.language,
    a.source,
    a.title,
    a.showLineNumbers,
    a.background,
    a.rotation,
  ),
  final PenElementData a => Object.hash(
    a.position,
    a.size,
    a.hitSlop,
    a.color,
    a.width,
    a.streamline,
    Object.hashAll(a.points),
  ),
  final ArrowElementData a => Object.hash(
    a.start,
    a.end,
    a.color,
    a.strokeStyle,
    a.strokeWidth,
    Object.hashAll(a.controls),
    a.startAttachment,
    a.endAttachment,
  ),
};

void _validateElement(CanvasElementData value) {
  value.validateType(value.type);
  void position(Offset offset) {
    _validateFinite(offset.dx, 'position.x');
    _validateFinite(offset.dy, 'position.y');
  }

  void size(Size size, Size minimum) {
    _validateFinite(size.width, 'size.width');
    _validateFinite(size.height, 'size.height');
    if (size.width < minimum.width || size.height < minimum.height) {
      throw const FormatException('Element size is below the minimum');
    }
  }

  switch (value) {
    case final FrameElementData a:
      position(a.position);
      size(a.size, frameMinimumSize);
      if (a.autoArrange) throw const FormatException('Frames cannot auto arrange');
    case final ShapeElementData a:
      position(a.position);
      size(a.size, shapeMinimumSize);
      _validatePositive(a.strokeWidth, 'strokeWidth');
      _validateFontSize(a.labelFontSize, 'shape.labelFontSize');
      _validateFontFamily(a.labelFontFamily, 'shape.labelFontFamily');
    case final MediaElementData a:
      position(a.position);
      if (isPdfReference(a.url) != (a.pdf != null)) throw const FormatException('Invalid PDF source');
      if (a.aspectRatio case final ratio? when !(ratio > 0 && ratio.isFinite && (a.width / ratio).isFinite)) {
        throw const FormatException('Invalid media aspectRatio');
      }
      if (a.pdf case final pdf?) {
        size(Size(a.width, pdf.height), pdfMinimumSize);
        final view = pdf.position;
        if (view.page < 1 || !(view.offset >= 0 && view.offset < 1) || !(view.zoom >= 0.5 && view.zoom <= 4)) {
          throw const FormatException('Invalid PDF position');
        }
      } else {
        size(Size(a.width, 0), const Size(mediaNodeMinimumWidth, 0));
      }
      _validateFinite(a.rotation, 'rotation');
    case final TextElementData a:
      position(a.position);
      size(Size(a.width, a.height ?? textNodeMinimumHeight), const Size(textNodeMinimumWidth, textNodeMinimumHeight));
      _validateFinite(a.rotation, 'rotation');
      a.style._validate();
    case final CodeElementData a:
      position(a.position);
      size(a.size, codeBlockMinimumSize);
      _validateFinite(a.rotation, 'rotation');
    case final PenElementData a:
      position(a.position);
      size(a.size, Size.zero);
      _validateFinite(a.hitSlop, 'hitSlop');
      _validatePositive(a.width, 'width');
      _validateFinite(a.streamline, 'streamline');
      if (a.hitSlop < 0 ||
          a.streamline < penStreamlineMinimum ||
          a.streamline > penStreamlineMaximum ||
          a.points.isEmpty) {
        throw const FormatException('Invalid stroke geometry');
      }
      for (final point in a.points) {
        position(point.position);
        _validateFinite(point.pressure, 'pressure');
        if (point.pressure < 0 || point.pressure > 1) throw const FormatException('Invalid pressure');
      }
    case final ArrowElementData a:
      position(a.start);
      position(a.end);
      a.controls.forEach(position);
      _validateFinite(a.strokeWidth, 'strokeWidth');
      if (a.controls.isEmpty || a.strokeWidth < arrowStrokeWidthMinimum || a.strokeWidth > arrowStrokeWidthMaximum) {
        throw const FormatException('Invalid arrow geometry');
      }
  }
}
