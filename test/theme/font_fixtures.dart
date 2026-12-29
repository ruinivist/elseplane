import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_preview.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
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
      width: 420,
      height: 108,
      markdown: 'original',
      style: const TextNodeStyle(fontFamily: defaultFontFamily, color: Color(0xff201C1A)),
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
          theme: theme ?? starlessLightThemeData,
          home: Scaffold(body: fontPreview(source, style)),
        ),
      ),
    );

Widget fontPreview(String source, TextNodeStyle style) => TextMarkdownPreview(
  source: source,
  style: style,
  scrollController: null,
  onActivate: () {},
  onEdit: () {},
  onMove: (_) {},
  images: testMarkdownImages(),
);

Future<void> pumpFontSettings(
  WidgetTester tester,
  TextEditorResources model,
  Future<void> Function(String) loader,
) => tester.pumpWidget(
  provideEditor(
    session: model.session,
    child: MaterialApp(
      theme: starlessLightThemeData,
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

/// Counts the undo boundaries that [model]'s session sets from now on.
int Function() countBoundaries(TextEditorResources model) {
  var count = 0;
  model.session.operationFinished.addListener(() => count++);
  return () => count;
}

void chooseFont(WidgetTester tester, String family) =>
    tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged!(family);
