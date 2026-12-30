// Checks what each theme rule reports and what it leaves alone.
// Run by `make test-lints`.

import 'package:test_reflective_loader/test_reflective_loader.dart';
import 'package:theme_lints/src/rules/faded_role.dart';
import 'package:theme_lints/src/rules/raw_color.dart';
import 'package:theme_lints/src/rules/raw_duration.dart';
import 'package:theme_lints/src/rules/raw_sizes.dart';
import 'package:theme_lints/src/rules/unapproved_icon.dart';

import 'rule_test_base.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(ScopeTest);
    defineReflectiveTests(RawColorTest);
    defineReflectiveTests(FadedRoleTest);
    defineReflectiveTests(RawTextSizeTest);
    defineReflectiveTests(RawRadiusTest);
    defineReflectiveTests(RawIconSizeTest);
    defineReflectiveTests(RawDurationTest);
    defineReflectiveTests(UnapprovedIconTest);
  });
}

@reflectiveTest
class ScopeTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = RawColor();
    super.setUp();
  }

  Future<void> test_reports_a_feature_widget() => checkIn('settings/dialog.dart', 'const a = [!Color(1)!];');

  Future<void> test_skips_the_theme() => checkIn('theme/dark.dart', 'const a = Color(1);');

  Future<void> test_skips_saved_values() => checkIn('canvas/document/codec.dart', 'const a = Color(1);');

  Future<void> test_skips_previews() => checkIn('ui/previews/button.dart', 'const a = Color(1);');

  Future<void> test_skips_generated_code() => checkIn('settings/dialog.g.dart', 'const a = Color(1);');

  Future<void> test_skips_tests() => checkInTests('const a = Color(1);');
}

@reflectiveTest
class RawColorTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = RawColor();
    super.setUp();
  }

  Future<void> test_reports_fixed_colors() => check('''
const _hex = 0xff202020;
final all = [
  [!Color(0xff202020)!],
  [!Color(_hex)!],
  [!Color.fromARGB(255, 1, 2, 3)!],
  [!Color.fromRGBO(1, 2, 3, 1)!],
  [!Color.from(alpha: 1, red: 0, green: 0, blue: 0)!],
  [!Colors.red!],
];
const Color short = [!.fromARGB(255, 1, 2, 3)!];
Color shadow(double strength) => [!Color.fromRGBO(0, 0, 0, strength)!];
''');

  Future<void> test_reports_a_prefixed_palette() => check(
    'final a = [!m.Colors.red!];',
    imports: "import 'package:material_ui/material_ui.dart' as m;\n",
  );

  Future<void> test_allows_roles_transparent_and_calculated_colors() => check('''
Color role(BColors colors) => colors.accent;
const none = Colors.transparent;
Color typed(String hex) => Color(int.parse(hex, radix: 16));
''');

  Future<void> test_allows_an_unrelated_class_with_the_same_name() => check(
    'final a = [own.Color(1), own.Colors.red];',
    imports: "import 'package:test/own.dart' as own;\n",
  );
}

@reflectiveTest
class FadedRoleTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = FadedRole();
    super.setUp();
  }

  Future<void> test_reports_a_fixed_fade() => check('''
const _strength = 0.5;
void build(BColors colors, bool on) {
  final accent = colors.accent;
  [
    [!colors.accent.withValues(alpha: 0.5)!],
    [!colors.accent.withValues(alpha: _strength)!],
    [!colors.accent.withValues(alpha: on ? 0.5 : 0.2)!],
    [!colors.accent.withAlpha((0.4 * 255).round())!],
    [!colors.accent.withOpacity(0.5)!],
    [!accent.withAlpha(20)!],
  ];
}
''');

  Future<void> test_allows_animated_fades_and_picked_colors() => check('''
void build(BColors colors, Color picked, double progress) {
  [
    colors.accent.withValues(alpha: progress),
    colors.accent.withValues(alpha: 0.5 * progress),
    picked.withValues(alpha: 0),
  ];
}
''');
}

@reflectiveTest
class RawTextSizeTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = RawTextSize();
    super.setUp();
  }

  Future<void> test_reports_a_typed_number() => check('''
TextStyle style(bool tiny) => TextStyle(fontSize: tiny ? [!8!] : null);
const caption = TextStyle(fontSize: [!12.0!]);
''');

  Future<void> test_allows_named_scaled_and_saved_sizes() => check('''
const _cardTitleSize = 14.0;
const title = TextStyle(fontSize: _cardTitleSize);
TextStyle scaled(double size) => TextStyle(fontSize: size * 1.2);
const saved = TextElementStyle(fontSize: 16);
''');
}

@reflectiveTest
class RawRadiusTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = RawRadius();
    super.setUp();
  }

  Future<void> test_reports_a_typed_number() => check('''
final a = BorderRadius.circular([!24!]);
const b = BoxDecoration(borderRadius: BorderRadius.all(Radius.circular([!7!])));
const c = <Radius>[.elliptical([!3!], [!4!])];
''');

  Future<void> test_reports_a_shorthand_corner() => check(
    'final a = <g.BorderRadiusGeometry>[.circular([!3!]), .all(.circular([!4!]))];',
    imports: "import 'package:cupertino_ui/corners.dart' as g;\n",
  );

  Future<void> test_allows_named_calculated_and_square_corners() => check('''
const _trackCorner = BorderRadius.all(Radius.circular(5));
const _size = Size(34, 20);
final pill = BorderRadius.circular(_size.height / 2);
final square = BorderRadius.circular(0);
''');
}

@reflectiveTest
class RawIconSizeTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = RawIconSize();
    super.setUp();
  }

  Future<void> test_reports_a_typed_number() => check('''
const a = Icon(LucideIcons.x, size: [!16!]);
const b = IconButton(iconSize: [!20!]);
const c = ButtonStyle(iconSize: WidgetStatePropertyAll([!20!]));
final d = ButtonStyle(iconSize: WidgetStateProperty.all([!20!]));
final e = ButtonStyle(iconSize: .all([!20!]));
final f = ButtonStyle(iconSize: .resolveWith((states) {
  if (states.isEmpty) return [!16!];
  return defaultIconSize;
}));
''');

  Future<void> test_allows_named_sizes_and_other_sizes() => check('''
const _arrowSize = 14.0;
const a = Icon(LucideIcons.x, size: _arrowSize);
const b = Icon(LucideIcons.x, size: defaultIconSize);
const c = SizedBox(width: 16);
final d = ButtonStyle(iconSize: WidgetStateProperty.all(_arrowSize));
''');
}

@reflectiveTest
class RawDurationTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = RawDuration();
    super.setUp();
  }

  Future<void> test_reports_a_fixed_animation_time() => check('''
class Widgets {
  static const _time = Duration(milliseconds: 150);
  void build(ScrollController scroll, bool still) {
    const AnimatedOpacity(
      opacity: 1,
      duration: [!Duration(milliseconds: 260)!],
      reverseDuration: [!Duration(milliseconds: 180)!],
    );
    const AnimatedOpacity(opacity: 1, duration: [!_time!]);
    final time = still ? Duration.zero : const Duration(milliseconds: 160);
    AnimatedOpacity(opacity: 1, duration: [!time!]);
    scroll.animateTo(0, duration: [!const Duration(milliseconds: 200)!]);
  }
}
abstract class Route extends PageRoute {
  @override
  Duration get transitionDuration => [!const Duration(milliseconds: 200)!];
}
''');

  Future<void> test_reports_routes_lists_sums_and_members() => check('''
class Route extends PageRoute {
  @override
  get transitionDuration {
    return [!const Duration(milliseconds: 200)!];
  }
}
class Panel {
  final _time = const Duration(milliseconds: 150);
  Duration get _slow => _time * 2;
  void build(AnimatedListState list) {
    list.insertItem(0, duration: [!const Duration(milliseconds: 200)!]);
    list.removeItem(0, duration: [!const Duration(milliseconds: 100) * 2!]);
    AnimatedOpacity(opacity: 1, duration: [!BMotion.quick + const Duration(milliseconds: 50)!]);
    AnimatedOpacity(opacity: 1, duration: [!_time!], reverseDuration: [!_slow!]);
  }
}
''');

  Future<void> test_allows_shared_motion_and_other_waits() => check('''
const _local = BMotion.quick;
void build(ScrollController scroll, bool still, Duration given) {
  AnimatedOpacity(opacity: 1, duration: still ? Duration.zero : BMotion.quick);
  AnimatedOpacity(opacity: 1, duration: _local, reverseDuration: given);
  Timer(const Duration(milliseconds: 300), () {});
  Future<void>.delayed(const Duration(seconds: 5));
  const SnackBar(duration: Duration(seconds: 4));
  AnimatedOpacity(opacity: 1, duration: BMotion.quick * 2);
  AnimatedOpacity(opacity: 1, duration: const Duration(milliseconds: 30) * scroll.hashCode);
}
''');
}

@reflectiveTest
class UnapprovedIconTest extends ThemeRuleTest {
  @override
  void setUp() {
    rule = UnapprovedIcon();
    super.setUp();
  }

  Future<void> test_reports_other_icons() => check('''
const a = Icon([!Icons.close!]);
const b = [!IconData(0xe000)!];
''');

  Future<void> test_allows_lucide_delete_and_passed_icons() => check('''
const deleteIcon = Icons.delete_outline;
const all = [LucideIcons.x, Icons.delete_outline, deleteIcon];
Widget show(IconData icon) => Icon(icon);
Widget draw() => const CustomPaint();
''');
}
