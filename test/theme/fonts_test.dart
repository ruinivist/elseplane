// Verifies font defaults, catalog browsing, and asynchronous block choices.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/canvas/editor/elements/text/text_markdown_preview.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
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
    for (final theme in [starlessLightThemeData, starlessDarkThemeData]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: TextMarkdownPreview(
              source: '# Heading\n**bold** *italic* `code`\n\n\$x^2\$',
              style: const TextNodeStyle(fontFamily: defaultFontFamily, color: Color(0xff201C1A)),
              scrollController: null,
              onEdit: () {},
              onMove: (_) {},
              images: testMarkdownImages(),
            ),
          ),
        ),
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
    await tester.pumpWidget(
      MaterialApp(
        theme: starlessLightThemeData,
        home: Scaffold(
          body: TextMarkdownPreview(
            source: 'Saved text',
            style: style,
            scrollController: null,
            onEdit: () {},
            onMove: (_) {},
            images: testMarkdownImages(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<MarkdownBody>(find.byType(MarkdownBody)).styleSheet!.p!.fontFamily, defaultFontFamily);
    final model = fontModel()..setStyle(style);
    await pumpFontSettings(tester, model, loadTextFont);
    expect(find.text(family), findsOneWidget);
    expect(model.style.fontFamily, family);
    expect(TextNodeStyle.fromJson(model.style.toJson()).fontFamily, family);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });

  testWidgets('catalog is searchable and builds only visible options without fetching', (tester) async {
    final model = fontModel();
    var loads = 0;
    await pumpFontSettings(tester, model, (_) async {
      loads++;
    });
    final picker = tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>));
    expect(picker.options.length, GoogleFontsLite.fontsMap.length);
    expect(picker.preferredValues.first, model.style.fontFamily);
    await tester.tap(find.byKey(const ValueKey('searchable-select-trigger')));
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton).evaluate().length, lessThan(40));
    await tester.enterText(find.byKey(const ValueKey('searchable-select-search')), 'ABeeZee');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'ABeeZee'), findsOneWidget);
    expect(loads, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });

  testWidgets('font choice closes editing, but loading preserves reopened editing', (tester) async {
    final model = fontModel();
    final editing = (id: model.data.id, field: EditorField.markdown);
    model.session.editField(editing);
    final load = Completer<void>();
    var boundaries = 0;
    await pumpFontSettings(tester, model, (_) => load.future, boundary: () => boundaries++);
    chooseFont(tester, 'ABeeZee');
    await tester.pump();
    expect(model.editing, isFalse);
    expect(tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged, isNull);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(model.style.fontFamily, defaultFontFamily);
    model.session.editField(editing);
    model.controller.text = 'changed while loading';
    model.setStyle(model.style.copyWith(color: const Color(0xffABCDEF), background: BlockBackgroundKind.glass));
    load.complete();
    await tester.pumpAndSettle();
    expect(model.editing, isTrue);
    expect(model.style.fontFamily, 'ABeeZee');
    expect(model.style.color, const Color(0xffABCDEF));
    expect(model.style.background, BlockBackgroundKind.glass);
    expect(model.controller.text, 'changed while loading');
    expect(boundaries, 2);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });

  testWidgets('failed load retains the choice and shows an error', (tester) async {
    final model = fontModel();
    final errors = <String>[];
    await pumpFontSettings(tester, model, (_) async => throw StateError('offline'), onError: errors.add);
    chooseFont(tester, 'ABeeZee');
    await tester.pumpAndSettle();
    expect(model.style.fontFamily, defaultFontFamily);
    expect(errors, ['Could not load font']);
    expect(tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged, isNotNull);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });

  testWidgets('deactivation permanently cancels a choice while the outgoing panel remains', (tester) async {
    final model = fontModel();
    final oldLoad = Completer<void>();
    final newLoad = Completer<void>();
    var boundaries = 0;
    await pumpFontSettings(
      tester,
      model,
      (family) => family == 'ABeeZee' ? oldLoad.future : newLoad.future,
      boundary: () => boundaries++,
    );
    chooseFont(tester, 'ABeeZee');
    await tester.pump();
    model
      ..setActive(value: false)
      ..setActive(value: true);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.widget<SearchableSelect<String>>(find.byType(SearchableSelect<String>)).onChanged, isNotNull);
    chooseFont(tester, 'Abel');
    await tester.pump();
    oldLoad.complete();
    await tester.pump();
    expect(model.style.fontFamily, defaultFontFamily);
    expect(boundaries, 0);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    newLoad.complete();
    await tester.pumpAndSettle();
    expect(model.style.fontFamily, 'Abel');
    expect(boundaries, 2);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });

  for (final stale in ['deleted', 'replaced', 'changed choice', 'inactive']) {
    testWidgets('ignores completion after block is $stale', (tester) async {
      final model = fontModel();
      final replacement = fontModel();
      final load = Completer<void>();
      var boundaries = 0;
      await pumpFontSettings(tester, model, (_) => load.future, boundary: () => boundaries++);
      chooseFont(tester, 'ABeeZee');
      await tester.pump();
      if (stale == 'deleted') {
        model.session.remove([model.data.id]);
      } else if (stale == 'replaced') {
        await pumpFontSettings(tester, replacement, (_) async {});
      } else if (stale == 'inactive') {
        model.setActive(value: false);
      } else {
        model.setStyle(model.style.copyWith(fontFamily: 'Inter'));
      }
      load.complete();
      await tester.pumpAndSettle();
      expect(model.style.fontFamily, stale == 'changed choice' ? 'Inter' : defaultFontFamily);
      expect(boundaries, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      if (!model.disposed) model.dispose();
      replacement.dispose();
    });
  }

  test('catalog choices round-trip without changing the schema', () {
    for (final family in ['ABeeZee', 'Inter', defaultFontFamily]) {
      final style = TextNodeStyle(fontFamily: family, color: const Color(0xff201C1A));
      expect(TextNodeStyle.fromJson(style.toJson()).fontFamily, family);
    }
    expect(
      () => TextNodeStyle.fromJson({'fontFamily': '   ', 'color': '#201C1A', 'background': 'card'}),
      throwsFormatException,
    );
  });
}
