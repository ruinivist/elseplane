// Registers the theme rules with the Dart analysis server.
// Loaded by the `plugins` section of the app's analysis_options.yaml, which turns each rule on.

import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:theme_lints/src/rules/faded_role.dart';
import 'package:theme_lints/src/rules/raw_color.dart';
import 'package:theme_lints/src/rules/raw_duration.dart';
import 'package:theme_lints/src/rules/raw_sizes.dart';
import 'package:theme_lints/src/rules/unapproved_icon.dart';

final plugin = ThemeLints();

class ThemeLints extends Plugin {
  @override
  String get name => 'theme_lints';

  /// Lint rules stay off until analysis_options.yaml turns them on.
  @override
  void register(PluginRegistry registry) {
    registry
      ..registerLintRule(RawColor())
      ..registerLintRule(FadedRole())
      ..registerLintRule(RawTextSize())
      ..registerLintRule(RawRadius())
      ..registerLintRule(RawIconSize())
      ..registerLintRule(RawDuration())
      ..registerLintRule(UnapprovedIcon());
  }
}
