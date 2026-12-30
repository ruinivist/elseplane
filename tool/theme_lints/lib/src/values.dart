// Traces an expression to the values it can have, and tells fixed values from calculated ones.
// Used by the rules that look at what is passed to a widget.

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:theme_lints/src/scope.dart';

// ---------- Arguments ----------

/// A rule that checks each argument passed to a constructor, method or function.
abstract class ArgumentRule extends ThemeRule {
  ArgumentRule({required super.name, required super.description});

  /// Reports [value] if it breaks the rule for [parameter].
  void checkArgument(Expression value, FormalParameterElement parameter, RuleContext context);

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addArgumentList(this, _ArgumentVisitor(this, context));
}

class _ArgumentVisitor extends SimpleAstVisitor<void> {
  _ArgumentVisitor(this.rule, this.context);

  final ArgumentRule rule;
  final RuleContext context;

  @override
  void visitArgumentList(ArgumentList node) {
    for (final argument in node.arguments) {
      final parameter = argument.correspondingParameter?.baseElement;
      if (parameter is FormalParameterElement) {
        rule.checkArgument(argument.argumentExpression, parameter, context);
      }
    }
  }
}

/// The class whose constructor or method declares [parameter].
InterfaceElement? classOf(FormalParameterElement parameter) => switch (parameter.enclosingElement?.enclosingElement) {
  final InterfaceElement element => element,
  _ => null,
};

// ---------- Branches ----------

/// One value an expression can have. The `site` is where the checked code names it. `isConst` is
/// true for a value from a named constant, which the analyzer cannot evaluate again here.
typedef Branch = ({Expression site, Expression value, bool isConst});

/// Every value [expression] can have, looking through `?:`, `??`, `!`, casts and switches.
Iterable<Expression> branchesOf(Expression expression) => switch (expression) {
  ParenthesizedExpression(:final expression) => branchesOf(expression),
  AsExpression(:final expression) => branchesOf(expression),
  PostfixExpression(:final operand, operator: Token(type: TokenType.BANG)) => branchesOf(operand),
  ConditionalExpression(:final thenExpression, :final elseExpression) => [
    ...branchesOf(thenExpression),
    ...branchesOf(elseExpression),
  ],
  BinaryExpression(:final leftOperand, :final rightOperand, operator: Token(type: TokenType.QUESTION_QUESTION)) => [
    ...branchesOf(leftOperand),
    ...branchesOf(rightOperand),
  ],
  SwitchExpression(:final cases) => cases.expand((each) => branchesOf(each.expression)),
  _ => [expression],
};

/// Like [branchesOf], and also follows constants and local `final` variables to their value.
/// Stops at names from the theme and from Dart itself, such as `Duration.zero`.
List<Branch> tracedBranchesOf(Expression expression, RuleContext context) {
  final branches = <Branch>[];
  void trace(Expression value, {required Expression? site, required bool isConst, required Set<Element> seen}) {
    for (final branch in branchesOf(value)) {
      final element = elementOf(branch);
      final initializer = element == null || isFromTheme(element, context) || seen.contains(element)
          ? null
          : _initializerOf(element, branch);
      if (initializer == null) {
        branches.add((site: site ?? branch, value: branch, isConst: isConst));
      } else {
        trace(
          initializer,
          site: site ?? branch,
          isConst: isConst || (element! as VariableElement).isConst,
          seen: {...seen, element!},
        );
      }
    }
  }

  trace(expression, site: null, isConst: false, seen: const {});
  return branches;
}

/// The variable, property or method [expression] reads.
Element? elementOf(Expression expression) {
  final element = switch (expression) {
    Identifier(:final element) => element,
    PropertyAccess(:final propertyName) => propertyName.element,
    DotShorthandPropertyAccess(:final propertyName) => propertyName.element,
    MethodInvocation(:final methodName) => methodName.element,
    _ => null,
  };
  return switch (element) {
    PropertyAccessorElement(:final variable) => variable.baseElement,
    _ => element?.baseElement,
  };
}

Expression? _initializerOf(Element element, AstNode usage) {
  if (element is! VariableElement || (element.library?.isInSdk ?? false)) return null;
  if (element.isConst) return element.constantInitializer;
  if (element is! LocalVariableElement || !element.isFinal) return null;
  final finder = _DeclarationFinder(element);
  usage.root.accept(finder);
  return finder.initializer;
}

class _DeclarationFinder extends RecursiveAstVisitor<void> {
  _DeclarationFinder(this.element);

  final LocalVariableElement element;
  Expression? initializer;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.declaredFragment?.element == element) initializer = node.initializer;
    super.visitVariableDeclaration(node);
  }
}

// ---------- Fixed values ----------

/// Whether [expression] always has the same value, including `(0.4 * 255).round()`.
bool isFixed(Expression expression) => switch (expression) {
  ParenthesizedExpression(:final expression) => isFixed(expression),
  MethodInvocation(:final target?, :final argumentList) =>
    isFixed(target) && argumentList.arguments.every((argument) => isFixed(argument.argumentExpression)),
  _ => expression.computeConstantValue()?.value != null,
};

/// The number [expression] spells out, or null if it uses any name.
num? literalNumber(Expression expression) => switch (expression) {
  IntegerLiteral(:final value) => value,
  DoubleLiteral(:final value) => value,
  ParenthesizedExpression(:final expression) => literalNumber(expression),
  PrefixExpression(:final operand, operator: Token(type: TokenType.MINUS)) => switch (literalNumber(operand)) {
    final value? => -value,
    null => null,
  },
  BinaryExpression(:final leftOperand, :final rightOperand, :final operator) => switch ((
    literalNumber(leftOperand),
    literalNumber(rightOperand),
    operator.type,
  )) {
    (final left?, final right?, TokenType.PLUS) => left + right,
    (final left?, final right?, TokenType.MINUS) => left - right,
    (final left?, final right?, TokenType.STAR) => left * right,
    (final left?, final right?, TokenType.SLASH) => left / right,
    _ => null,
  },
  _ => null,
};
