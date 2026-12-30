// Renders Markdown, LaTeX, images, and links for Text blocks and shape labels.
// Used while neither is open for typing.

import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/code_fence.dart';
import 'package:elseplane/canvas/editor/elements/code/code_language.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_images.dart';
import 'package:elseplane/canvas/editor/media_source.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------- Preview ----------

/// Renders styled Markdown in which only links react.
class TextMarkdownPreview extends StatefulWidget {
  const TextMarkdownPreview({
    required this.source,
    required this.images,
    required this.fontFamily,
    required this.fontSize,
    required this.onActivate,
    this.color,
    this.centered = false,
    super.key,
  });

  final String source;
  final TextMarkdownImages images;
  final String fontFamily;
  final double fontSize;

  /// Null means the theme's colors.
  final Color? color;
  final bool centered;
  final VoidCallback onActivate;

  @override
  State<TextMarkdownPreview> createState() => _TextMarkdownPreviewState();
}

class _TextMarkdownPreviewState extends State<TextMarkdownPreview> {
  @override
  void initState() {
    super.initState();
    unawaited(_loadFont());
  }

  @override
  void didUpdateWidget(covariant TextMarkdownPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fontFamily != widget.fontFamily) unawaited(_loadFont());
  }

  Future<void> _loadFont() async {
    final family = widget.fontFamily;
    try {
      await loadTextFont(family);
      if (mounted && widget.fontFamily == family) setState(() {});
    } on Object {
      // Keep the saved choice and render the bundled fallback after failure.
    }
  }

  Future<void> _openLink(String? href) async {
    final uri = href == null ? null : resolveMediaUri(href);
    try {
      if (uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // The same feedback covers unavailable and failed platform launchers.
    }
    if (mounted) context.read<NotificationController>().showError('Could not open link');
  }

  // ---------- Rendering ----------

  @override
  Widget build(BuildContext context) {
    final styleSheet = _styleSheet(context, widget);
    return MarkdownBody(
      key: const ValueKey('text-markdown-preview'),
      data: widget.source,
      // Short paragraphs only center in the label if they fill its width.
      fitContent: !widget.centered,
      inlineSyntaxes: [TextImageSyntax()],
      styleSheet: styleSheet,
      syntaxHighlighter: _MarkdownCodeHighlighter(styleSheet.code!, BTheme.of(context).syntaxTheme),
      checkboxBuilder: (checked) => _buildCheckbox(checked, styleSheet),
      imageBuilder: (uri, title, alt) => _buildImage(uri, alt, widget.images),
      onTapLink: (_, href, _) {
        widget.onActivate();
        unawaited(_openLink(href));
      },
    );
  }
}

// ---------- Code highlighting ----------

class _MarkdownCodeHighlighter extends SyntaxHighlighter {
  _MarkdownCodeHighlighter(this.style, this.theme);

  static final _highlight = Highlight()
    ..registerLanguages({
      for (final language in CodeLanguage.values) language.name: ?language.mode,
    });

  final TextStyle style;
  final Map<String, TextStyle> theme;

  @override
  TextSpan format(String source, {String? language}) {
    final name = codeLanguageOf(language ?? '').name;
    final mode = _highlight.getLanguage(name);
    final plain = TextSpan(text: source, style: style);
    if (mode == null) return plain;

    final limits = CodeHighlightThemeMode(mode: mode);
    if (source.length > limits.maxSize ||
        LineSplitter.split(source).any((line) => line.length > limits.maxLineLength)) {
      return plain;
    }

    final renderer = _MarkdownCodeRenderer(theme);
    _highlight.highlight(code: source, language: name).render(renderer);
    return TextSpan(style: style, children: renderer.spans);
  }
}

// re_highlight's TextSpanRenderer copies growing lists and misses dotted token scopes.
// Remove this renderer when those fixes are available upstream or in a maintained fork.
class _MarkdownCodeRenderer implements HighlightRenderer {
  _MarkdownCodeRenderer(this.theme);

  final Map<String, TextStyle> theme;
  final spans = <TextSpan>[];
  final _scopes = <String?>[];

  @override
  void addText(String text) {
    var scope = _scopes.last;
    TextStyle? style;
    while (scope != null) {
      style = theme[scope];
      if (style != null) break;
      final separator = scope.indexOf('-');
      if (separator < 0) break;
      scope = scope.substring(separator + 1);
    }
    spans.add(TextSpan(text: text, style: style));
  }

  @override
  void openNode(DataNode node) {
    final parent = _scopes.isEmpty ? null : _scopes.last;
    final scope = parent == null || node.scope == null ? node.scope : '$parent-${node.scope}';
    _scopes.add(scope?.split('.').first);
  }

  @override
  void closeNode(DataNode node) => _scopes.removeLast();
}

// ---------- Markdown styling ----------

MarkdownStyleSheet _styleSheet(BuildContext context, TextMarkdownPreview preview) {
  final theme = BTheme.of(context);
  final colors = theme.colors;
  final fontSize = preview.fontSize;
  final fontFamily = preview.fontFamily;
  final align = preview.centered ? WrapAlignment.center : WrapAlignment.start;
  final font = textFontStyle(
    fontFamily,
    TextStyle(fontSize: fontSize, color: preview.color ?? colors.text),
  );
  final base = font.copyWith(height: 1.5);
  final scale = fontSize / defaultTextFontSize;
  double scaledSize(double size) => size * scale;
  final semibold = textFontStyle(fontFamily, base.copyWith(fontWeight: FontWeight.w600));
  final heading = semibold.copyWith(color: preview.color == null ? colors.strong : base.color);
  final italic = textFontStyle(fontFamily, base.copyWith(fontStyle: FontStyle.italic));
  final code = theme.typo.code.copyWith(
    color: colors.text,
    fontSize: scaledSize(13),
    backgroundColor: colors.inset,
  );
  final table = base.copyWith(fontSize: scaledSize(13), height: 1.45);

  return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
    textAlign: align,
    h1Align: align,
    h2Align: align,
    h3Align: align,
    h4Align: align,
    h5Align: align,
    h6Align: align,
    a: base.copyWith(color: colors.indicator),
    p: base,
    latex: font.copyWith(fontSize: fontSize * 1.2),
    code: code,
    h1: heading.copyWith(fontSize: scaledSize(24), fontWeight: FontWeight.w600, height: 1.2),
    h2: heading.copyWith(fontSize: scaledSize(22), fontWeight: FontWeight.w600, height: 1.25),
    h3: heading.copyWith(fontSize: scaledSize(20), fontWeight: FontWeight.w600, height: 1.3),
    h4: heading.copyWith(fontSize: scaledSize(18), fontWeight: FontWeight.w600, height: 1.35),
    h5: heading.copyWith(fontSize: scaledSize(16), fontWeight: FontWeight.w600, height: 1.35),
    h6: heading.copyWith(fontWeight: FontWeight.w600, height: 1.4),
    em: italic,
    strong: semibold,
    del: base.copyWith(decoration: TextDecoration.lineThrough),
    blockquote: base,
    blockquoteDecoration: BoxDecoration(
      color: colors.inset,
      border: Border(left: BorderSide(color: colors.accent, width: 3)),
    ),
    img: base.copyWith(fontSize: defaultTextFontSize),
    checkbox: base.copyWith(color: colors.accent, fontSize: BSizes.iconMedium),
    listBullet: base,
    tableHead: heading.copyWith(fontSize: table.fontSize, height: table.height),
    tableBody: table,
    codeblockDecoration: BoxDecoration(color: colors.inset),
  );
}

Widget _buildCheckbox(bool checked, MarkdownStyleSheet styleSheet) => Padding(
  padding: styleSheet.listBulletPadding!,
  child: Text.rich(
    TextSpan(
      style: styleSheet.p,
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(
            checked ? LucideIcons.squareCheck : LucideIcons.square,
            size: styleSheet.checkbox!.fontSize,
            color: styleSheet.checkbox!.color,
          ),
        ),
      ],
    ),
    textAlign: TextAlign.center,
  ),
);

// ---------- Images ----------

const _imagePadding = EdgeInsets.symmetric(horizontal: 12);

Widget _buildImage(Uri uri, String? alt, TextMarkdownImages images) => ListenableBuilder(
  listenable: images,
  builder: (context, _) {
    final image = images.resolve(uri);
    if (image.failed) return _TextImageError(alt: alt);
    final provider = image.provider;
    if (provider == null) return const SizedBox.shrink();
    return Padding(
      padding: _imagePadding,
      child: Image(
        image: provider,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        errorBuilder: (_, _, _) => _TextImageError(alt: alt),
      ),
    );
  },
);

class _TextImageError extends StatelessWidget {
  const _TextImageError({this.alt});
  final String? alt;

  @override
  Widget build(BuildContext context) => Semantics(
    label: alt,
    child: const Icon(LucideIcons.imageOff),
  );
}
