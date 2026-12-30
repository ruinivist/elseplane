// Reports animations timed with a fixed duration instead of the shared motion values.
// Registered by the theme_lints plugin.

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:theme_lints/src/values.dart';

class RawDuration extends ArgumentRule {
  RawDuration() : super(name: code.lowerCaseName, description: 'Read animation times from the theme.');

  static const code = LintCode(
    'raw_duration',
    'Fixed duration in an animation.',
    correctionMessage: 'Use a shared motion duration from lib/theme. Naming the value in this file is not enough.',
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) {
    super.registerVisitor(registry, context);
    registry.addMethodDeclaration(this, _GetterVisitor(this, context));
  }

  @override
  void checkArgument(Expression value, FormalParameterElement parameter, RuleContext context) {
    if (_isDuration(parameter.type) && _isAnimation(parameter)) _check(value, context);
  }

  void _check(Expression value, RuleContext context) {
    // Two fixed values behind one name are reported once.
    tracedBranchesOf(value, context).where(_isWrittenOut).map((branch) => branch.site).toSet().forEach(reportAtNode);
  }
}

/// Finds the route getters, such as `transitionDuration`, that a subclass overrides.
class _GetterVisitor extends SimpleAstVisitor<void> {
  _GetterVisitor(this.rule, this.context);

  final RawDuration rule;
  final RuleContext context;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    final body = node.body;
    if (!node.isGetter || body is! ExpressionFunctionBody) return;
    final type = node.returnType?.type;
    if (type != null && _isDuration(type) && _isMotionName(node.name.lexeme)) rule._check(body.expression, context);
  }
}

bool _isDuration(DartType type) => type.element?.name == 'Duration' && (type.element?.library?.isDartCore ?? false);

/// `Duration.zero` skips the animation, so only a written-out duration counts.
bool _isWrittenOut(Branch branch) {
  final arguments = switch (branch.value) {
    InstanceCreationExpression(:final argumentList) => argumentList,
    DotShorthandConstructorInvocation(:final argumentList) => argumentList,
    _ => null,
  };
  return arguments != null &&
      (branch.isConst || arguments.arguments.every((argument) => isFixed(argument.argumentExpression)));
}

/// Names that always time motion, such as `reverseDuration` and `transitionDuration`.
/// Tooltip delays and the time a message stays up are not motion.
bool _isMotionName(String name) => _motionName.hasMatch(name);

final _motionName = RegExp(
  r'(reverse|animation|transition|fade|fadeIn|fadeOut|resize|movement|hover)Duration$',
  caseSensitive: false,
);

bool _isAnimation(FormalParameterElement parameter) {
  final name = parameter.name ?? '';
  if (_isMotionName(name)) return true;
  if (name != 'duration') return false;
  final callee = parameter.enclosingElement;
  if (callee is ConstructorElement) {
    final type = callee.enclosingElement;
    return (type.name ?? '').contains('Animat') ||
        type.allSupertypes.any((each) => each.element.name == 'ImplicitlyAnimatedWidget');
  }
  final method = callee?.name ?? '';
  return method.startsWith('animate') || const {'ensureVisible', 'nextPage', 'previousPage'}.contains(method);
}
