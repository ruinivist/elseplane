@TestOn('browser')
library;

import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/glass_surface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('large glass keeps its center undarkened while casting an exterior shadow', (tester) async {
    final disabledShadows = debugDisableShadows;
    debugDisableShadows = false;
    try {
      final boundaryKey = GlobalKey();
      for (final theme in [
        buildThemeData(starlessLight, SurfaceStyle.solid),
        buildThemeData(starlessDark, SurfaceStyle.solid),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: const Color(0xffb0b0b0),
                child: Stack(
                  children: [
                    const Positioned(
                      left: 50,
                      top: 50,
                      child: GlassSurface(child: SizedBox(width: 300, height: 300)),
                    ),
                    Positioned(
                      left: 450,
                      top: 50,
                      child: Material(
                        color: theme.extension<BTheme>()!.colors.glassTint,
                        child: const SizedBox(width: 300, height: 300),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
        final pixels = await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            return (await image.toByteData())!;
          } finally {
            image.dispose();
          }
        });
        final width = boundary.size.width.toInt();
        int channel(int x, int y, int c) => pixels!.getUint8((y * width + x) * 4 + c);
        for (var c = 0; c < 3; c++) {
          expect(channel(200, 200, c), closeTo(channel(600, 200, c), 1), reason: '${theme.brightness}: interior');
          expect(channel(42, 200, c), lessThan(channel(10, 200, c)), reason: '${theme.brightness}: exterior');
        }
      }
    } finally {
      debugDisableShadows = disabledShadows;
    }
  });
}
