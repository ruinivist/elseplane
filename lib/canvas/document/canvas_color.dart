// Defines the color value saved with canvas elements.
// Used by every element that has a color; the theme decides how presets look.

// Immutable values stay independent of Flutter metadata.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes

import 'dart:ui';

// ---------- Presets ----------

/// Names the colors that follow the viewer's theme. Saved by [id].
enum CanvasPreset {
  standard('default'),
  gray('gray'),
  red('red'),
  orange('orange'),
  yellow('yellow'),
  green('green'),
  blue('blue'),
  purple('purple'),
  pink('pink');

  CanvasPreset(this.id);

  final String id;
}

// ---------- Color value ----------

/// Two colors are equal only when both the kind and the color match,
/// because a custom color stays the same when the theme changes a preset.
sealed class CanvasColor {
  const CanvasColor();
}

final class PresetColor extends CanvasColor {
  const PresetColor(this.preset);

  final CanvasPreset preset;

  @override
  bool operator ==(Object other) => other is PresetColor && preset == other.preset;

  @override
  int get hashCode => Object.hash(PresetColor, preset);
}

final class ExactColor extends CanvasColor {
  const ExactColor(this.argb);

  ExactColor.of(Color color) : argb = color.toARGB32();

  /// Kept as saved, so reopening a canvas never rounds the color.
  final int argb;

  Color get color => Color(argb);

  @override
  bool operator ==(Object other) => other is ExactColor && argb == other.argb;

  @override
  int get hashCode => Object.hash(ExactColor, argb);
}

/// The color of everything newly drawn or written.
const defaultCanvasColor = PresetColor(CanvasPreset.standard);
