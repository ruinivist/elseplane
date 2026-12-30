// Defines the colors of Starless Dark and Starless Light.
// Offered to people through themes.dart.

import 'package:elseplane/theme/theme_definition.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Dark ----------

const starlessDark = ThemeDefinition(
  id: 'starless-dark',
  name: 'Starless Dark',
  brightness: Brightness.dark,
  canvas: Color(0xff16191e),
  surface: Color(0xff252930),
  text: Color(0xffb8b8b8),
  secondary: Color(0xffa3a3a3),
  controlBorder: Color(0xff85898e),
  accent: Color(0xff879db8),
  action: Color(0xff879db8),
  danger: Color(0xfff0b5b5),
  grid: Color(0xff262b32),
  raised: Color(0xff2b3038),
  inset: Color(0xff1e2229),
  strong: Color(0xffd0d0d0),
  divider: Color(0xff393e46),
  indicator: Color(0xffa3b5c9),
  onAction: Color(0xff16191e),
  dangerFill: Color(0xffd09a9a),
  onDanger: Color(0xff16191e),
  hover: Color(0xff30363f),
  pressed: Color(0xff38414c),
  current: Color(0xff252f3b),
  currentHover: Color(0xff303d4d),
  syntax: SyntaxColors(
    comment: Color(0xff97999f),
    keyword: Color(0xffb2a5be),
    tag: Color(0xffbc9ea5),
    literal: Color(0xff9fbfc2),
    string: Color(0xffa5b8a3),
    number: Color(0xffb7adb8),
    title: Color(0xffa3b5c9),
    type: Color(0xffc2b594),
  ),
);

// ---------- Light ----------

const starlessLight = ThemeDefinition(
  id: 'starless-light',
  name: 'Starless Light',
  brightness: Brightness.light,
  canvas: Color(0xfffbf9f7),
  surface: Color(0xffffffff),
  text: Color(0xff201c1a),
  secondary: Color(0xff655a53),
  controlBorder: Color(0xff827974),
  accent: Color(0xff914534),
  action: Color(0xff914534),
  danger: Color(0xff91163b),
  grid: Color(0xffded7d2),
  raised: Color(0xfffffefd),
  inset: Color(0xfff7f3f0),
  divider: Color(0xffeae3de),
  shadow: Color(0x1f302a27),
  syntax: SyntaxColors(
    comment: Color(0xff6b6c74),
    keyword: Color(0xffa626a4),
    tag: Color(0xffce2d1f),
    literal: Color(0xff0174a5),
    string: Color(0xff3d7a3c),
    number: Color(0xff9d5800),
    title: Color(0xff2061f0),
    type: Color(0xff7f6a00),
  ),
);
