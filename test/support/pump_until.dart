import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Waits for [done] while real work and a running progress indicator continue.
/// Unlike `pumpUntil`, it never settles, because a busy indicator would never finish.
Future<void> pumpUntilBusySafe(WidgetTester tester, bool Function() done, String description) async {
  await tester.runAsync(() async {
    final elapsed = Stopwatch()..start();
    while (!done() && elapsed.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(Duration.zero);
      await tester.pump(const Duration(milliseconds: 50));
    }
  });
  if (!done()) {
    final visibleText = tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).nonNulls.join(' | ');
    fail('Did not reach $description. Text: $visibleText');
  }
}
