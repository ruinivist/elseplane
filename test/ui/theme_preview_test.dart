// Verifies that previews use the app theme for their brightness.

import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/previews/theme_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Tests ----------

void main() {
  testWidgets('preview theme follows preview brightness and supplies app semantics', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(platformBrightness: brightness),
          child: Builder(
            builder: (context) => previewTheme().apply(context, const SizedBox(key: ValueKey('preview-child'))),
          ),
        ),
      );
      final theme = Theme.of(tester.element(find.byKey(const ValueKey('preview-child'))));
      expect(theme.brightness, brightness);
      expect(theme.extension<BTheme>(), isNotNull);
    }
  });
}
