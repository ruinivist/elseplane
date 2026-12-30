// Sets up a small app with just enough of Flutter, the theme and Lucide to check a rule.
// Used by every rule test.

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';

abstract class ThemeRuleTest extends AnalysisRuleTest {
  @override
  bool get addFlutterPackageDep => true;

  @override
  void setUp() {
    newPackage('material_ui').addFile('lib/material_ui.dart', _materialStub);
    newPackage('cupertino_ui').addFile('lib/corners.dart', _cornersStub);
    newPackage('lucide_icons_flutter').addFile('lib/lucide_icons.dart', _lucideStub);
    super.setUp();
    newFile('$testPackageLibPath/theme/theme.dart', _themeStub);
    newFile('$testPackageLibPath/own.dart', _ownStub);
    newFile('$testPackageLibPath/canvas/document/canvas_element.dart', _documentStub);
  }

  /// Checks [body] as a widget file. Each `[!marked!]` part must be reported, and nothing else.
  Future<void> check(String body, {String imports = ''}) => _check('$testPackageLibPath/test.dart', body, imports);

  /// Checks [body] in the file at [path] under `lib`.
  Future<void> checkIn(String path, String body) => _check('$testPackageLibPath/$path', body, '');

  /// Checks [body] in the app's own tests.
  Future<void> checkInTests(String body) => _check('$testPackageRootPath/test/widget_test.dart', body, '');

  Future<void> _check(String path, String body, String imports) async {
    final source = StringBuffer('$_imports$imports');
    final expected = <_Range>[];
    var end = 0;
    for (final mark in RegExp(r'\[!(.*?)!\]', dotAll: true).allMatches(body)) {
      source.write(body.substring(end, mark.start));
      expected.add((source.length, mark[1]!.length));
      source.write(mark[1]);
      end = mark.end;
    }
    source.write(body.substring(end));
    final file = newFile(path, '$source');
    await assertDiagnosticsInFile(file.path, [for (final (offset, length) in expected) lint(offset, length)]);
  }
}

typedef _Range = (int offset, int length);

const _imports = '''
// ignore_for_file: unused_import, unnecessary_import, unused_element, deprecated_member_use
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:test/canvas/document/canvas_element.dart';
import 'package:test/theme/theme.dart';
''';

const _materialStub = '''
import 'dart:ui';
import 'package:flutter/widgets.dart';
export 'dart:ui' show Color, Radius;
export 'package:flutter/painting.dart';

abstract final class Colors {
  static const Color transparent = Color(0x00000000);
  static const Color red = Color(0xffff0000);
}

abstract final class Icons {
  static const IconData close = IconData(1);
  static const IconData delete_outline = IconData(2);
}

class CustomPaint extends Widget {
  const CustomPaint();
}

/// The test SDK's Duration has no operators.
extension DurationOperators on Duration {
  Duration operator *(num factor) => throw 0;
  Duration operator +(Duration other) => throw 0;
}

enum WidgetState { hovered }

abstract class WidgetStateProperty<T> {
  static WidgetStateProperty<T> all<T>(T value) => throw 0;
  static WidgetStateProperty<T> resolveWith<T>(T Function(Set<WidgetState>) callback) => throw 0;
}

class WidgetStatePropertyAll<T> implements WidgetStateProperty<T> {
  const WidgetStatePropertyAll(T value);
}

class ButtonStyle {
  const ButtonStyle({WidgetStateProperty<double?>? iconSize});
}

class IconButton {
  const IconButton({double? iconSize, Widget? icon});
}

class AnimatedOpacity {
  const AnimatedOpacity({required double opacity, required Duration duration, Duration? reverseDuration});
}

class AnimatedListState {
  void insertItem(int index, {Duration duration = Duration.zero}) {}
  void removeItem(int index, {Duration duration = Duration.zero}) {}
}

class SnackBar {
  const SnackBar({required Duration duration});
}

class ScrollController {
  void animateTo(double offset, {required Duration duration}) {}
}

abstract class PageRoute {
  Duration get transitionDuration;
}
''';

/// The corner type that shorthands resolve to, which the test support's own Flutter leaves out.
const _cornersStub = '''
import 'dart:ui';

abstract class BorderRadiusGeometry {
  factory BorderRadiusGeometry.circular(double radius) => throw 0;
  const factory BorderRadiusGeometry.all(Radius radius) = _Corners;
}

class _Corners implements BorderRadiusGeometry {
  const _Corners(Radius radius);
}
''';

const _lucideStub = '''
import 'package:flutter/widgets.dart';

class LucideIcons {
  static const IconData x = IconData(3);
}
''';

const _themeStub = '''
import 'package:material_ui/material_ui.dart';

class BColors {
  const BColors(this.accent);
  final Color accent;
}

abstract final class BMotion {
  static const quick = Duration(milliseconds: 150);
}

abstract final class BIcons {
  static const IconData delete = Icons.delete_outline;
}

const defaultIconSize = 18.0;
''';

const _documentStub = '''
class TextElementStyle {
  const TextElementStyle({this.fontSize});
  final double? fontSize;
}
''';

const _ownStub = '''
class Color {
  const Color(int value);
}

abstract final class Colors {
  static const red = Color(1);
}
''';
