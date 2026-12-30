// Reports text sizes, corner radii and icon sizes typed as numbers where they are used.
// Registered by the theme_lints plugin.

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:theme_lints/src/scope.dart';
import 'package:theme_lints/src/values.dart';

// ---------- Text ----------

class RawTextSize extends ArgumentRule {
  RawTextSize() : super(name: code.lowerCaseName, description: 'Read text sizes from the theme.');

  static const code = LintCode(
    'raw_text_size',
    'Fixed text size in a widget.',
    correctionMessage:
        'Use a style from BTheme.of(context).typo. A size that belongs to this component alone can be a named '
        'constant in this file.',
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void checkArgument(Expression value, FormalParameterElement parameter, RuleContext context) {
    if (parameter.name != 'fontSize' || isFromDocument(parameter, context)) return;
    branchesOf(value).where((branch) => literalNumber(branch) != null).forEach(reportAtNode);
  }
}

// ---------- Corners ----------

class RawRadius extends ArgumentRule {
  RawRadius() : super(name: code.lowerCaseName, description: 'Read corner radii from the theme.');

  static const code = LintCode(
    'raw_radius',
    'Fixed corner radius in a widget.',
    correctionMessage:
        'Use a corner from BTheme.of(context).geo. A corner that belongs to this component alone can be a named '
        'constant in this file.',
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void checkArgument(Expression value, FormalParameterElement parameter, RuleContext context) {
    final type = classOf(parameter);
    if (parameter.enclosingElement is! ConstructorElement || !isFromFlutter(type)) return;
    final isRadius = switch (type!.name) {
      'RRect' || 'RSuperellipse' => const {'radiusX', 'radiusY'}.contains(parameter.name),
      final name => _cornerTypes.contains(name),
    };
    if (!isRadius || _isNamedCorner(value)) return;
    // Zero means a square corner, not a size.
    branchesOf(value).where((branch) => (literalNumber(branch) ?? 0) != 0).forEach(reportAtNode);
  }

  /// Whether [value] is part of a constant that is itself a corner, such as `const _corner = Radius.circular(3)`.
  bool _isNamedCorner(Expression value) {
    final declaration = value.thisOrAncestorOfType<VariableDeclaration>();
    final initializer = declaration?.initializer;
    if (initializer == null || !declaration!.isConst) return false;
    return _cornerTypes.contains(initializer.staticType?.element?.name);
  }
}

const _cornerTypes = {'Radius', 'BorderRadius', 'BorderRadiusDirectional', 'BorderRadiusGeometry'};

// ---------- Icons ----------

class RawIconSize extends ArgumentRule {
  RawIconSize() : super(name: code.lowerCaseName, description: 'Read icon sizes from the theme.');

  static const code = LintCode(
    'raw_icon_size',
    'Fixed icon size in a widget.',
    correctionMessage:
        'Use an icon size from BSizes, or leave it out where the theme sets it. A size that belongs to this component '
        'alone can be a named constant in this file.',
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void checkArgument(Expression value, FormalParameterElement parameter, RuleContext context) {
    if (!_isIconSize(parameter)) return;
    _sizesIn(value).where((size) => literalNumber(size) != null).forEach(reportAtNode);
  }

  bool _isIconSize(FormalParameterElement parameter) {
    if (parameter.name == 'iconSize') return true;
    final type = classOf(parameter);
    return parameter.name == 'size' &&
        const {'Icon', 'ImageIcon', 'IconThemeData'}.contains(type?.name) &&
        isFromFlutter(type);
  }

  /// Every size [value] can have, looking inside the `WidgetStateProperty` a button style wraps it in.
  Iterable<Expression> _sizesIn(Expression value) => branchesOf(value).expand(
    (branch) => switch (branch) {
      InstanceCreationExpression(
        staticType: InterfaceType(element: InterfaceElement(name: 'WidgetStatePropertyAll')),
        argumentList: ArgumentList(arguments: [final size]),
      ) =>
        _sizesIn(size.argumentExpression),
      InvocationExpression(argumentList: ArgumentList(arguments: [final argument]))
          when elementOf(branch)?.enclosingElement?.name == 'WidgetStateProperty' =>
        switch (argument.argumentExpression) {
          FunctionExpression(:final body) => returnsOf(body).expand(_sizesIn),
          final size => _sizesIn(size),
        },
      _ => [branch],
    },
  );
}
