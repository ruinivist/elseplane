// Reports icons from outside the app's icon set.
// Registered by the theme_lints plugin.

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:theme_lints/src/scope.dart';
import 'package:theme_lints/src/values.dart';

class UnapprovedIcon extends ThemeRule {
  UnapprovedIcon() : super(name: code.lowerCaseName, description: 'Use the approved icons.');

  static const code = LintCode(
    'unapproved_icon',
    'Icon from outside the approved set.',
    correctionMessage: 'Use LucideIcons, or Icons.delete_outline for Delete.',
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _Visitor(this, context);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addDotShorthandConstructorInvocation(this, visitor)
      ..addSimpleIdentifier(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final UnapprovedIcon rule;
  final RuleContext context;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) => _checkConstructor(node);

  @override
  void visitDotShorthandConstructorInvocation(DotShorthandConstructorInvocation node) => _checkConstructor(node);

  void _checkConstructor(Expression node) {
    if (_isIconType(node.staticType?.element)) rule.reportAtNode(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final icon = elementOf(node);
    // An icon constant of the app's own is checked where it is declared.
    if (icon is! PropertyInducingElement || !icon.isStatic || !_isIconType(icon.type.element)) return;
    if (isFromApp(icon, context) || _isApproved(icon)) return;
    final parent = node.parent;
    rule.reportAtNode(parent is PrefixedIdentifier || parent is PropertyAccess ? parent : node);
  }

  bool _isIconType(Element? type) => const {'IconData', 'AnimatedIconData'}.contains(type?.name) && isFromFlutter(type);

  bool _isApproved(PropertyInducingElement icon) {
    final set = icon.enclosingElement;
    if (set?.name == 'Icons' && isFromFlutter(set)) return icon.name == 'delete_outline';
    return set?.name == 'LucideIcons' && icon.library.uri.pathSegments.first == 'lucide_icons_flutter';
  }
}
