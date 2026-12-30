// Reports colors written out in a widget instead of read from the theme.
// Registered by the theme_lints plugin.

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:theme_lints/src/scope.dart';
import 'package:theme_lints/src/values.dart';

class RawColor extends ThemeRule {
  RawColor() : super(name: code.lowerCaseName, description: 'Read colors from the theme.');

  static const code = LintCode(
    'raw_color',
    'Raw color in a widget.',
    correctionMessage: 'Use a color role from BTheme.of(context).colors.',
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _Visitor(this);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addDotShorthandConstructorInvocation(this, visitor)
      ..addSimpleIdentifier(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final RawColor rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) =>
      _checkConstructor(node, node.constructorName.element, node.argumentList);

  @override
  void visitDotShorthandConstructorInvocation(DotShorthandConstructorInvocation node) =>
      _checkConstructor(node, node.element, node.argumentList);

  void _checkConstructor(Expression node, ConstructorElement? constructor, ArgumentList arguments) {
    final type = constructor?.enclosingElement;
    if (type?.name != 'Color' || !isFromFlutter(type)) return;
    // A color built from calculated channels, such as a typed hex code, is data. Its opacity alone does not count.
    final channels = arguments.arguments.where(
      (each) => !const {'a', 'alpha', 'opacity', 'colorSpace'}.contains(each.correspondingParameter?.name),
    );
    if (channels.every((each) => isFixed(each.argumentExpression))) rule.reportAtNode(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final color = elementOf(node);
    if (color is! FieldElement || !color.isStatic || color.name == 'transparent') return;
    final palette = color.enclosingElement;
    if (!const {'Colors', 'CupertinoColors'}.contains(palette.name) || !isFromFlutter(palette)) return;
    final parent = node.parent;
    rule.reportAtNode(parent is PrefixedIdentifier || parent is PropertyAccess ? parent : node);
  }
}
