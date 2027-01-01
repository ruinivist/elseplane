// Converts between Markdown fences and canvas code blocks.

import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:elseplane/canvas/document/canvas_document.dart';

final _opening = RegExp(r'^(?:[^\S\r\n]*[\r\n])* {0,3}(`{3,}|~{3,})([^\r\n]*)(?:\r\n|\r|\n)');
final _closing = RegExp(r'^ {0,3}(`{3,}|~{3,}) *$', multiLine: true);
final _backticks = RegExp('`+');

({String source, CodeLanguage language})? parseSingleFencedCodeBlock(String text) {
  final opening = _opening.firstMatch(text);
  if (opening == null) return null;
  final fence = opening[1]!;
  final info = opening[2]!;
  if (fence.startsWith('`') && info.contains('`')) return null;
  for (final closing in _closing.allMatches(text, opening.end)) {
    final run = closing[1]!;
    if (run[0] != fence[0] || run.length < fence.length) continue;
    if (text.substring(closing.end).trim().isNotEmpty) return null;
    final body = text.substring(opening.end, closing.start);
    final source = body.replaceFirst(RegExp(r'(?:\r\n|\r|\n)$'), '');
    return (source: source, language: codeLanguageOf(info));
  }
  return null;
}

CodeLanguage codeLanguageOf(String info) {
  final name = info.trim().split(RegExp(r'\s+')).first.toLowerCase();
  return switch (name) {
    'py' => CodeLanguage.python,
    'ts' => CodeLanguage.typescript,
    'js' || 'mjs' || 'cjs' => CodeLanguage.javascript,
    'cs' || 'c#' => CodeLanguage.csharp,
    'c++' || 'cc' || 'cxx' => CodeLanguage.cpp,
    'sh' || 'shell' || 'zsh' => CodeLanguage.bash,
    'kt' || 'kts' => CodeLanguage.kotlin,
    'rb' => CodeLanguage.ruby,
    'rs' => CodeLanguage.rust,
    'yml' => CodeLanguage.yaml,
    'md' => CodeLanguage.markdown,
    'htm' => CodeLanguage.html,
    'text' || 'txt' || 'plaintext' => CodeLanguage.plainText,
    _ => CodeLanguage.values.firstWhere(
      (value) => value.name.toLowerCase() == name,
      orElse: () => CodeLanguage.plainText,
    ),
  };
}

String formatCodeBlockAsMarkdown(CodeElementData code) {
  if (code.language == CodeLanguage.plainText) return code.source;
  var length = 3;
  for (final run in _backticks.allMatches(code.source)) {
    length = math.max(length, run.end - run.start + 1);
  }
  final fence = '`' * length;
  // Keep a final bare CR separate from the closing line break.
  final separator = code.source.endsWith('\r') ? '\r\n' : '\n';
  return '$fence${code.language.name}\n${code.source}$separator$fence';
}

CodeElementData codeFromText(TextElementData text) {
  final code = parseSingleFencedCodeBlock(text.markdown);
  return CodeElementData(
    id: text.id,
    position: text.position,
    rotation: text.rotation,
    autoArrange: text.autoArrange,
    frameId: text.frameId,
    autoFrame: text.autoFrame,
    locked: text.locked,
    background: text.style.background,
    size: Size(
      math.max(codeBlockMinimumSize.width, text.size.width),
      math.max(codeBlockMinimumSize.height, text.size.height),
    ),
    language: code?.language ?? CodeLanguage.plainText,
    source: code?.source ?? text.markdown,
    title: '',
    showLineNumbers: true,
  );
}

TextElementData textFromCode(CodeElementData code, {required String fontFamily}) => TextElementData(
  id: code.id,
  position: code.position,
  rotation: code.rotation,
  autoArrange: code.autoArrange,
  frameId: code.frameId,
  autoFrame: code.autoFrame,
  locked: code.locked,
  size: code.size,
  markdown: formatCodeBlockAsMarkdown(code),
  style: TextNodeStyle(fontFamily: fontFamily, color: defaultCanvasColor, background: code.background),
);
