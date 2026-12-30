// Decides which files the theme rules cover, and which libraries they treat as the theme.
// Used by every rule through ThemeRule.

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:path/path.dart' as p;

const _themeFolder = 'theme';
const _documentFolder = 'canvas/document';

/// A rule that only runs on the app's own widgets.
abstract class ThemeRule extends AnalysisRule {
  ThemeRule({required super.name, required super.description});

  void registerVisitor(RuleVisitorRegistry registry, RuleContext context);

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    if (_coversLibrary(context)) registerVisitor(registry, context);
  }
}

bool _coversLibrary(RuleContext context) {
  final package = context.package;
  if (package == null) return false;
  final file = context.definingUnit.file;
  final path = file.provider.pathContext;
  final segments = path.split(path.relative(file.path, from: package.root.path));
  if (segments.first != 'lib' || segments.last.endsWith('.g.dart')) return false;
  // Previews only show examples, with sample colors and captions that never reach the app.
  if (segments.contains('previews')) return false;
  final inLib = p.posix.joinAll(segments.skip(1));
  return !p.posix.isWithin(_themeFolder, inLib) && !p.posix.isWithin(_documentFolder, inLib);
}

/// Whether [element] is declared in the app's theme.
bool isFromTheme(Element? element, RuleContext context) => _isInAppFolder(element, context, _themeFolder);

/// Whether [element] is declared with the saved document values, which are not styling.
bool isFromDocument(Element? element, RuleContext context) => _isInAppFolder(element, context, _documentFolder);

/// Whether [element] is declared anywhere in the app.
bool isFromApp(Element? element, RuleContext context) {
  final uri = element?.library?.uri;
  final app = context.libraryElement?.uri;
  return uri != null &&
      app != null &&
      uri.isScheme('package') &&
      app.isScheme('package') &&
      uri.pathSegments.first == app.pathSegments.first;
}

bool _isInAppFolder(Element? element, RuleContext context, String folder) =>
    isFromApp(element, context) &&
    p.posix.isWithin(folder, p.posix.joinAll(element!.library!.uri.pathSegments.skip(1)));

/// Whether [element] is declared in Flutter or its Material and Cupertino packages.
bool isFromFlutter(Element? element) {
  final uri = element?.library?.uri;
  return switch (uri?.scheme) {
    'dart' => uri!.path == 'ui',
    'package' => const {'flutter', 'material_ui', 'cupertino_ui'}.contains(uri!.pathSegments.first),
    _ => false,
  };
}
