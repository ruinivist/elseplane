// Reports a theme color faded with a fixed opacity to get a new shade.
// Misses the Opacity widget, and a role that arrives through a parameter.
// Registered by the theme_lints plugin.

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:theme_lints/src/scope.dart';
import 'package:theme_lints/src/values.dart';

class FadedRole extends ThemeRule {
  FadedRole() : super(name: code.lowerCaseName, description: 'Do not fade a color role with a fixed opacity.');

  static const code = LintCode(
    'faded_role',
    'Color role faded with a fixed opacity.',
    correctionMessage: 'Use the role meant for this purpose, or add one in lib/theme.',
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addMethodInvocation(this, _Visitor(this, context));
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final FadedRole rule;
  final RuleContext context;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.realTarget;
    if (target == null || !const {'withValues', 'withAlpha', 'withOpacity'}.contains(node.methodName.name)) return;
    final type = node.methodName.element?.enclosingElement;
    if (type?.name != 'Color' || !isFromFlutter(type)) return;
    final opacity = node.argumentList.arguments.where(
      (each) => const {'a', 'alpha', 'opacity'}.contains(each.correspondingParameter?.name),
    );
    // A fade between two fixed strengths is still fixed. One that follows an animation is not.
    if (opacity.isEmpty || !branchesOf(opacity.single.argumentExpression).every(isFixed)) return;
    if (tracedBranchesOf(target, context).any((branch) => _isRole(elementOf(branch.value)))) rule.reportAtNode(node);
  }

  bool _isRole(Element? element) =>
      isFromTheme(element, context) || (element?.enclosingElement?.name == 'ColorScheme' && isFromFlutter(element));
}
