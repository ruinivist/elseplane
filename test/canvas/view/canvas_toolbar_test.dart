// Verifies the responsive placement of the canvas toolbar.

import 'package:elseplane/ui/common/canvas_title.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  testWidgets('toolbar and settings island avoid overlap', (tester) async {
    setViewSize(tester, const Size(550, 700));
    await tester.pumpWidget(testElseplaneApp());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('toolbar-draw')));
    await tester.pump();

    final toolbar = tester.getRect(
      find.byKey(const ValueKey('toolbar-surface')),
    );
    final settings = tester.getRect(
      find.byKey(const ValueKey('settings-button')),
    );
    final panel = tester.getRect(
      find.byKey(const ValueKey('draw-settings-panel')),
    );
    final title = tester.getRect(
      find.ancestor(of: find.byType(CanvasTitle), matching: find.byType(SingleChildScrollView)),
    );
    expect(title.left, lessThan(toolbar.left));
    expect(title.top, greaterThan(toolbar.bottom));
    expect(toolbar.overlaps(title), isFalse);
    expect(title.overlaps(settings), isFalse);
    expect(title.overlaps(panel), isFalse);
    expect(toolbar.center.dx, tester.view.physicalSize.width / 2);
    expect(settings.top, greaterThanOrEqualTo(toolbar.top));
    expect(panel.top, greaterThan(settings.bottom));
    expect(toolbar.overlaps(settings), isFalse);
    expect(settings.overlaps(panel), isFalse);
  });
}
