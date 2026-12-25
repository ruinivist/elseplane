import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/editor/elements/text/text_tool_settings.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';

TextEditorResources fontModel() => testTextModel(
  TextElementData(
    id: 'text',
    position: Offset.zero,
    width: 420,
    height: 108,
    markdown: 'original',
    style: const TextNodeStyle(fontFamily: defaultFontFamily, color: Color(0xff201C1A)),
  ),
)..setActive(value: true);

Future<void> pumpFontSettings(
  WidgetTester tester,
  TextEditorResources model,
  Future<void> Function(String) loader, {
  VoidCallback? boundary,
  ValueChanged<String>? onError,
}) => tester.pumpWidget(
  MaterialApp(
    theme: starlessLightThemeData,
    home: Scaffold(
      body: SizedBox(
        width: 280,
        child: TextToolSettings(
          session: model.session,
          id: model.data.id,
          onChangeBoundary: boundary ?? () {},
          onError: onError,
          colorPickerExpanded: false,
          onColorPickerExpandedChanged: (_) {},
          loadFont: loader,
        ),
      ),
    ),
  ),
);

void chooseFont(WidgetTester tester, String family) =>
    tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged!(family);
