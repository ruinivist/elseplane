// Verifies font defaults, catalog browsing, and asynchronous block choices.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts_lite.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/test_helpers.dart';
import 'font_fixtures.dart';

// ---------- Tests ----------

void main() {
  setUp(() => GoogleFontsLite.config.allowRuntimeFetching = false);
  tearDown(() => GoogleFontsLite.config.allowRuntimeFetching = true);

  testWidgets('both themes and default Markdown render with fetching disabled', (tester) async {
    await loadTextFont(defaultFontFamily);
    for (final theme in [
      buildThemeData(starlessLight, SurfaceStyle.solid),
      buildThemeData(starlessDark, SurfaceStyle.solid),
    ]) {
      await pumpMarkdown(
        tester,
        '# Heading\n**bold** *italic* `code`\n\n\$x^2\$',
        const TextNodeStyle(fontFamily: defaultFontFamily, color: ExactColor(0xff201C1A)),
        theme: theme,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final styles = tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!;
      expect(styles.p!.fontFamily, defaultFontFamily);
      expect(styles.code!.fontFamily, defaultFontFamily);
      expect(styles.strong!.fontWeight, FontWeight.w600);
      expect(styles.em!.fontStyle, FontStyle.italic);
    }
  });

  testWidgets('unavailable saved fonts keep their name and render the bundled fallback', (tester) async {
    const family = 'Unavailable saved family';
    const style = TextNodeStyle(fontFamily: family);
    await pumpMarkdown(tester, 'Saved text', style);
    await tester.pumpAndSettle();
    expect(tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!.p!.fontFamily, defaultFontFamily);
    final model = fontModel()..setStyle(style);
    await pumpFontSettings(tester, model, loadTextFont);
    expect(find.text(family), findsOneWidget);
    expect(model.data.style.fontFamily, family);
  });

  testWidgets('catalog is searchable and builds only visible options without fetching', (tester) async {
    final model = fontModel();
    var loads = 0;
    await pumpFontSettings(tester, model, (_) async {
      loads++;
    });
    final picker = tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>));
    expect(picker.options.length, GoogleFontsLite.fontsMap.length);
    expect(picker.preferredValues.first, model.data.style.fontFamily);
    await tester.tap(find.byKey(const ValueKey('searchable-select-trigger')));
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton).evaluate().length, lessThan(40));
    await tester.enterText(find.byKey(const ValueKey('searchable-select-search')), 'ABeeZee');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'ABeeZee'), findsOneWidget);
    expect(loads, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a font choice keeps the field open while the font loads', (tester) async {
    final model = fontModel();
    final editing = (id: model.data.id, field: EditorField.markdown);
    model.session.editField(editing);
    final load = Completer<void>();
    await pumpFontSettings(tester, model, (_) => load.future);
    chooseFont(tester, 'ABeeZee');
    await tester.pump();
    expect(tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(model.data.style.fontFamily, defaultFontFamily);
    model.field.controller.text = 'changed while loading';
    model.setStyle(
      model.data.style.copyWith(color: const ExactColor(0xffABCDEF), background: BlockBackgroundKind.glass),
    );
    load.complete();
    await tester.pumpAndSettle();
    expect(model.editing, isTrue);
    expect(model.data.style.fontFamily, 'ABeeZee');
    expect(model.data.style.color, const ExactColor(0xffABCDEF));
    expect(model.data.style.background, BlockBackgroundKind.glass);
    expect(model.field.controller.text, 'changed while loading');
    // The font is its own step beneath the typing.
    model.session.undo();
    expect(model.field.controller.text, 'original');
    expect(model.data.style.fontFamily, 'ABeeZee');
    model.session.undo();
    expect(model.data.style.fontFamily, defaultFontFamily);
  });

  testWidgets('failed load retains the choice and shows an error', (tester) async {
    final model = fontModel();
    await pumpFontSettings(tester, model, (_) async => throw StateError('offline'));
    chooseFont(tester, 'ABeeZee');
    await tester.pumpAndSettle();
    expect(model.data.style.fontFamily, defaultFontFamily);
    expect(find.text('Could not load font'), findsOneWidget);
    expect(tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged, isNotNull);
  });

  testWidgets('deactivation permanently cancels a choice while the outgoing panel remains', (tester) async {
    final model = fontModel();
    final oldLoad = Completer<void>();
    final newLoad = Completer<void>();
    await pumpFontSettings(tester, model, (family) => family == 'ABeeZee' ? oldLoad.future : newLoad.future);
    chooseFont(tester, 'ABeeZee');
    await tester.pump();
    model
      ..setSelected(value: false)
      ..setSelected(value: true);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged, isNotNull);
    chooseFont(tester, 'Abel');
    await tester.pump();
    oldLoad.complete();
    await tester.pump();
    expect(model.data.style.fontFamily, defaultFontFamily);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    newLoad.complete();
    await tester.pumpAndSettle();
    expect(model.data.style.fontFamily, 'Abel');
    model.session.undo();
    expect(model.data.style.fontFamily, defaultFontFamily);
  });

  for (final stale in ['deleted', 'replaced', 'changed choice', 'inactive']) {
    testWidgets('ignores completion after block is $stale', (tester) async {
      final model = fontModel();
      final replacement = fontModel();
      final load = Completer<void>();
      await pumpFontSettings(tester, model, (_) => load.future);
      chooseFont(tester, 'ABeeZee');
      await tester.pump();
      if (stale == 'deleted') {
        model.session.remove([model.data.id]);
      } else if (stale == 'replaced') {
        await pumpFontSettings(tester, replacement, (_) async {});
      } else if (stale == 'inactive') {
        model.setSelected(value: false);
      } else {
        model.setStyle(model.data.style.copyWith(fontFamily: 'Inter'));
      }
      load.complete();
      await tester.pumpAndSettle();
      expect(model.data.style.fontFamily, stale == 'changed choice' ? 'Inter' : defaultFontFamily);
      expect(tester.takeException(), isNull);
    });
  }
}
