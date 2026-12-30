import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/canvas_colors.dart';
import 'package:elseplane/canvas/editor/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_preview.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

TextEditorResources fontModel() {
  final model = testTextModel(
    TextElementData(
      id: 'text',
      position: Offset.zero,
      size: const Size(420, 108),
      markdown: 'original',
      style: const TextNodeStyle(fontFamily: defaultFontFamily, color: ExactColor(0xff201C1A)),
    ),
  )..setSelected(value: true);
  addTearDown(() {
    if (!model.disposed) model.dispose();
  });
  return model;
}

Future<void> pumpMarkdown(WidgetTester tester, String source, TextNodeStyle style, {ThemeData? theme}) =>
    tester.pumpWidget(
      provideEditor(
        child: MaterialApp(
          theme: theme ?? buildThemeData(starlessLight, SurfaceStyle.solid),
          home: Scaffold(body: fontPreview(source, style)),
        ),
      ),
    );

Widget fontPreview(String source, TextNodeStyle style) => Builder(
  builder: (context) => TextMarkdownPreview(
    source: source,
    images: testMarkdownImages(),
    fontFamily: style.fontFamily,
    fontSize: style.fontSize ?? defaultTextFontSize,
    color: style.color?.resolve(BTheme.of(context).colors),
    onActivate: () {},
  ),
);

Future<void> pumpFontSettings(
  WidgetTester tester,
  TextEditorResources model,
  Future<void> Function(String) loader,
) => tester.pumpWidget(
  provideEditor(
    session: model.session,
    child: MaterialApp(
      theme: buildThemeData(starlessLight, SurfaceStyle.solid),
      home: Scaffold(
        body: Stack(
          children: [
            testToolOptions(loadFont: loader),
            const Align(alignment: Alignment.topRight, child: NotificationHost()),
          ],
        ),
      ),
    ),
  ),
);

void chooseFont(WidgetTester tester, String family) =>
    tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged!(family);
