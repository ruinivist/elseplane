// Provides private strict JSON decoding and Flutter geometry converters.
// Included by the canvas document library; not a public helper API.

part of 'canvas_document.dart';

// ---------- Strict decoding ----------

const _strictJson = JsonSerializable(
  checked: true,
  disallowUnrecognizedKeys: true,
  explicitToJson: true,
  includeIfNull: false,
  constructor: '_json',
);

T _decode<T>(
  Object? json,
  String field,
  T Function(Map<String, dynamic>) decode,
) {
  try {
    return decode(_jsonMap(json, field));
  } on CheckedFromJsonException catch (error) {
    throw FormatException(error.toString());
  }
}

Map<String, dynamic> _jsonMap(Object? value, String field) {
  if (value is! Map) throw FormatException('$field must be an object');
  if (value.keys.any((key) => key is! String)) {
    throw FormatException('$field must have string keys');
  }
  return value.cast<String, dynamic>();
}

int _jsonInt(Object? value) {
  if (value is! int) throw const FormatException('value must be an integer');
  return value;
}

CanvasViewport _viewportFromJson(Object? value) {
  if (value == null) return defaultCanvasViewport;
  final json = _jsonMap(value, 'viewport');
  const keys = ['x', 'y', 'scale'];
  $checkKeys(json, allowedKeys: keys, requiredKeys: keys);
  return (
    offset: Offset((json['x'] as num).toDouble(), (json['y'] as num).toDouble()),
    scale: (json['scale'] as num).toDouble(),
  );
}

Map<String, double> _viewportToJson(CanvasViewport viewport) => {
  'x': viewport.offset.dx,
  'y': viewport.offset.dy,
  'scale': viewport.scale,
};

final class _OffsetConverter extends JsonConverter<Offset, Map<String, dynamic>> {
  const _OffsetConverter();

  @override
  Offset fromJson(Map<String, dynamic> json) {
    $checkKeys(
      json,
      allowedKeys: const ['x', 'y'],
      requiredKeys: const ['x', 'y'],
    );
    final offset = Offset(
      (json['x'] as num).toDouble(),
      (json['y'] as num).toDouble(),
    );
    _validateFinite(offset.dx, 'offset.x');
    _validateFinite(offset.dy, 'offset.y');
    return offset;
  }

  @override
  Map<String, Object> toJson(Offset value) => <String, Object>{
    'x': value.dx,
    'y': value.dy,
  };
}

final class _SizeConverter extends JsonConverter<Size, Map<String, dynamic>> {
  const _SizeConverter();

  @override
  Size fromJson(Map<String, dynamic> json) {
    $checkKeys(
      json,
      allowedKeys: const ['width', 'height'],
      requiredKeys: const ['width', 'height'],
    );
    final size = Size(
      (json['width'] as num).toDouble(),
      (json['height'] as num).toDouble(),
    );
    _validatePositive(size.width, 'size.width');
    _validatePositive(size.height, 'size.height');
    return size;
  }

  @override
  Map<String, Object> toJson(Size value) => <String, Object>{
    'width': value.width,
    'height': value.height,
  };
}

// ---------- Domain validation ----------

void _validateFontSize(double? value, String field) {
  if (value != null && !canvasFontSizes.contains(value)) {
    throw FormatException('$field must be a canvas font size preset');
  }
}

void _validateFontFamily(String? value, String field) {
  if (value != null && value.trim().isEmpty) {
    throw FormatException('$field must not be blank');
  }
}

void _validateFinite(double value, String field) {
  if (!value.isFinite) throw FormatException('$field must be finite');
}

void _validatePositive(double value, String field) {
  _validateFinite(value, field);
  if (value <= 0) throw FormatException('$field must be positive');
}

void _validateArgb(int value, String field) {
  if (value < 0 || value > 0xffffffff) {
    throw FormatException('$field must be an ARGB integer');
  }
}

// ---------- Color conversion ----------

/// Writes a preset as its name and an exact color as an ARGB integer.
final class _ColorConverter extends JsonConverter<CanvasColor, Object?> {
  const _ColorConverter();

  @override
  CanvasColor fromJson(Object? value) {
    if (value is String) {
      for (final preset in CanvasPreset.values) {
        if (preset.id == value) return PresetColor(preset);
      }
      throw const FormatException('color must be a known preset');
    }
    final argb = _jsonInt(value);
    _validateArgb(argb, 'color');
    return ExactColor(argb);
  }

  @override
  Object toJson(CanvasColor value) => switch (value) {
    PresetColor(:final preset) => preset.id,
    ExactColor(:final argb) => argb,
  };
}

CanvasColor? _nullableColorFromJson(Object? value) => value == null ? null : const _ColorConverter().fromJson(value);

Object? _nullableColorToJson(CanvasColor? value) => value == null ? null : const _ColorConverter().toJson(value);

bool? _writeTrue(bool value) => value ? true : null;
bool? _writeFalse(bool value) => value ? null : false;

PdfView? _pdfFromJson(Object? value) {
  if (value == null) return null;
  final json = _jsonMap(value, 'pdf');
  const keys = ['title', 'height', 'page', 'offset', 'zoom'];
  $checkKeys(json, allowedKeys: keys, requiredKeys: keys);
  return (
    title: json['title'] as String,
    height: (json['height'] as num).toDouble(),
    position: (
      page: _jsonInt(json['page']),
      offset: (json['offset'] as num).toDouble(),
      zoom: (json['zoom'] as num).toDouble(),
    ),
  );
}

Map<String, Object>? _pdfToJson(PdfView? pdf) => pdf == null
    ? null
    : {
        'title': pdf.title,
        'height': pdf.height,
        'page': pdf.position.page,
        'offset': pdf.position.offset,
        'zoom': pdf.position.zoom,
      };
