// Checks that the analyzer really loads the plugin, the way the app does.
// `flutter analyze` ignores a plugin that fails to load and reports no issues, so only this test
// notices when a Flutter upgrade breaks it. Run by `make test-lints`.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('flutter analyze loads the plugin and fails on a raw color without an ignore', () async {
    final app = await Directory.systemTemp.createTemp('theme_lints_');
    addTearDown(() => app.delete(recursive: true));
    void write(String path, String content) => File(p.join(app.path, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    write('pubspec.yaml', '''
name: sample
publish_to: none
environment:
  sdk: ^3.13.0
dependencies:
  flutter:
    sdk: flutter
''');
    write('analysis_options.yaml', '''
plugins:
  theme_lints:
    path: ${Directory.current.path}
    diagnostics:
      raw_color: true
''');
    write('lib/colors.dart', '''
import 'dart:ui';

const reported = Color(0xff202020);
// ignore: theme_lints/raw_color, the hue bar shows pure red.
const allowed = Color(0xffff0000);
''');

    final result = await Process.run('flutter', ['analyze'], workingDirectory: app.path);
    final output = '${result.stdout}${result.stderr}';

    expect(result.exitCode, isNot(0), reason: output);
    expect('raw_color'.allMatches(output), hasLength(1), reason: output);
    expect(output, contains('colors.dart:3:'));
  });
}
