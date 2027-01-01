import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/session/code_fence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recognizes a single matching fence and retains source whitespace', () {
    expect(parseSingleFencedCodeBlock(' \n   ~~~ PY extra\r\n  a\r\n\r\n   ~~~~  \r\n'), (
      source: '  a\r\n',
      language: CodeLanguage.python,
    ));
    expect(parseSingleFencedCodeBlock('```py\n```'), (source: '', language: CodeLanguage.python));
    expect(parseSingleFencedCodeBlock('~~~\ra\rb\r~~~'), (source: 'a\rb', language: CodeLanguage.plainText));
    expect(parseSingleFencedCodeBlock('````md\n```\n~~~\n````'), (source: '```\n~~~', language: CodeLanguage.markdown));
  });

  test('rejects malformed fences, multiple blocks and surrounding prose', () {
    for (final text in [
      '``\nx\n``',
      '```a`b\nx\n```',
      '```\nx\n~~~',
      '~~~~\nx\n~~~',
      '    ~~~\nx\n~~~',
      '~~~\nx\n    ~~~',
      '~~~\nx\n~~~\t',
      'before\n~~~\nx\n~~~',
      '~~~\nx\n~~~\nafter',
      '```a\nx\n```\n\n```b\ny\n```',
    ]) {
      expect(parseSingleFencedCodeBlock(text), isNull, reason: text);
    }
  });

  test('maps aliases and defaults unknown info to plain text', () {
    for (final entry in {
      'py': CodeLanguage.python,
      'ts': CodeLanguage.typescript,
      'js mjs cjs': CodeLanguage.javascript,
      'cs c#': CodeLanguage.csharp,
      'c++ cc cxx': CodeLanguage.cpp,
      'sh shell zsh': CodeLanguage.bash,
      'kt kts': CodeLanguage.kotlin,
      'rb': CodeLanguage.ruby,
      'rs': CodeLanguage.rust,
      'yml': CodeLanguage.yaml,
      'md': CodeLanguage.markdown,
      'htm': CodeLanguage.html,
      'text txt plaintext unknown': CodeLanguage.plainText,
    }.entries) {
      for (final alias in entry.key.split(' ')) {
        expect(parseSingleFencedCodeBlock('~~~$alias extra\nx\n~~~')?.language, entry.value, reason: alias);
      }
    }
  });

  test('round trips all named languages and leaves plain text raw', () {
    for (final language in CodeLanguage.values) {
      for (final source in ['', 'x', ' x\n\n', 'a\r\nb\r\n', 'x\r', '```\n````\n']) {
        final code = CodeElementData(
          id: 'c',
          position: Offset.zero,
          size: codeBlockMinimumSize,
          language: language,
          source: source,
          title: '',
          showLineNumbers: true,
        );
        final markdown = formatCodeBlockAsMarkdown(code);
        if (language == CodeLanguage.plainText) {
          expect(markdown, source);
        } else {
          if (source.contains('````')) expect(markdown, startsWith('`````'));
          expect(parseSingleFencedCodeBlock(markdown), (source: source, language: language));
        }
      }
    }
  });
}
