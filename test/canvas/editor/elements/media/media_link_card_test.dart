// Verifies link card content and footprint, including provider fallbacks.

import 'package:elseplane/canvas/editor/elements/media/media_link_card.dart';
import 'package:elseplane/canvas/editor/elements/media/media_link_preview.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../test_helpers.dart';

void main() {
  const youtube = 'https://www.youtube.com/watch?v=M7lc1UVf-VE&tracking=ignored#details';

  testWidgets('thumbnail failure keeps provider title and rich footprint', (tester) async {
    const title = 'A long video title that wraps across two lines without changing the provider card footprint';
    await _pumpCard(tester, youtube, title: title, thumbnailFailed: true);

    expect(find.text(title), findsOneWidget);
    expect(find.text('www.youtube.com'), findsOneWidget);
    for (final omitted in ['Creator', 'tracking', '#details']) {
      expect(find.textContaining(omitted), findsNothing);
    }
    expect(find.byType(Image), findsNothing);
    expect(tester.getSize(find.byType(MediaLinkCard)), const Size(480, 360));
  });

  for (final (width, height) in [(200.0, 150.0), (120.0, 90.0)]) {
    testWidgets('rich card keeps its title and hostname inside a ${width.toInt()}px card', (tester) async {
      const title = 'A long title that is intentionally much wider than the narrow card';
      await _pumpCard(tester, youtube, width: width, title: title);

      final card = tester.getRect(find.byType(MediaLinkCard));
      expect(card.size, Size(width, height));
      for (final text in [title, 'www.youtube.com']) {
        expect(card.expandToInclude(tester.getRect(find.text(text))), card);
      }
    });

    testWidgets('generic card keeps its icon, host and path inside a ${width.toInt()}px card', (tester) async {
      await _pumpCard(tester, 'https://example.com/docs?tracking=ignored#details', width: width);

      final card = tester.getRect(find.byType(MediaLinkCard));
      expect(card.width, width);
      expect(card.height, closeTo(width / 6, 0.001));
      for (final content in [find.byIcon(LucideIcons.globe), find.text('example.com · /docs')]) {
        expect(card.expandToInclude(tester.getRect(content)), card);
      }
    });
  }

  testWidgets('generic card shows a resolved bare host and path without scheme or query', (tester) async {
    await _pumpCard(tester, '  example.com/articles/design?tracking=ignored#details  ');

    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('/articles/design'), findsOneWidget);
    for (final omitted in ['https://', 'tracking', '#details']) {
      expect(find.textContaining(omitted), findsNothing);
    }
  });

  testWidgets('rich card falls back to resolved host and path with a loaded thumbnail', (tester) async {
    await _pumpCard(tester, youtube);
    await tester.pumpAndSettle();

    expect(find.text('www.youtube.com\n/watch'), findsOneWidget);
    expect(find.text('www.youtube.com'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.getSize(find.byType(MediaLinkCard)), const Size(480, 360));
  });
}

/// Mounts one card. Provider links get a thumbnail, and metadata when [title] is set.
Future<void> _pumpCard(
  WidgetTester tester,
  String url, {
  double width = 480,
  String? title,
  bool thumbnailFailed = false,
}) {
  final target = recognizeMediaLink(url);
  return tester.pumpWidget(
    MaterialApp(
      theme: buildThemeData(starlessLight, SurfaceStyle.solid),
      home: Center(
        child: MediaLinkCard(
          url: url,
          width: width,
          target: target,
          metadata: title == null
              ? null
              : MediaLinkMetadata(title: title, providerName: 'YouTube', authorName: 'Creator'),
          thumbnail: target == null ? null : MemoryImage(onePixelPngBytes),
          thumbnailFailed: thumbnailFailed,
        ),
      ),
    ),
  );
}
