// Defines the colors of Starless Dark and Starless Light.
// Used by the app shell and previews through buildThemeData.

import 'package:elseplane/theme/theme_definition.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Dark ----------

const starlessDark = ThemeDefinition(
  brightness: Brightness.dark,
  canvas: Color(0xff16191e),
  surface: Color(0xff252930),
  text: Color(0xffb8b8b8),
  secondary: Color(0xffa3a3a3),
  controlBorder: Color(0xff393e46),
  accent: Color(0xff879db8),
  action: Color(0xff879db8),
  danger: Color(0xffd09a9a),
  grid: Color(0xff262b32),
  raised: Color(0xff2b3038),
  inset: Color(0xff1e2229),
  strong: Color(0xffd0d0d0),
  disabled: Color(0xff989898),
  divider: Color(0xff393e46),
  indicator: Color(0xffa3b5c9),
  onAction: Color(0xff16191e),
  onDanger: Color(0xff16191e),
  selection: Color(0xff303d4d),
  dropTarget: Color(0xff252f3b),
  hover: Color(0xff30363f),
  pressed: Color(0xff38414c),
  current: Color(0xff252f3b),
  currentHover: Color(0xff303d4d),
  syntax: SyntaxColors(
    comment: Color(0xff97999f),
    keyword: Color(0xffb2a5be),
    tag: Color(0xffbc9ea5),
    literal: Color(0xffa3b5c9),
    string: Color(0xffa5b8a3),
    number: Color(0xffb7adb8),
    title: Color(0xffa3b5c9),
    type: Color(0xffb7adb8),
  ),
);

// ---------- Light ----------

const starlessLight = ThemeDefinition(
  brightness: Brightness.light,
  canvas: Color(0xfffbf9f7),
  surface: Color(0xffffffff),
  text: Color(0xff201c1a),
  secondary: Color(0xff655a53),
  controlBorder: Color(0xff827974),
  accent: Color(0xff914534),
  action: Color(0xff385875),
  danger: Color(0xff91163b),
  grid: Color(0xffded7d2),
  raised: Color(0xfffffefd),
  inset: Color(0xfff7f3f0),
  divider: Color(0xffeae3de),
  shadow: Color(0x1f302a27),
  syntax: SyntaxColors(
    comment: Color(0xffa0a1a7),
    keyword: Color(0xffa626a4),
    tag: Color(0xffe45649),
    literal: Color(0xff0184bb),
    string: Color(0xff50a14f),
    number: Color(0xff986801),
    title: Color(0xff4078f2),
    type: Color(0xffc18401),
  ),
);
