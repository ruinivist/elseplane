// Verifies that a row under a drag shows only whether it takes the drop.

import 'dart:ui';

import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/tree_drop_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('only a row that takes the drop is highlighted under a drag', (tester) async {
    final states = {
      for (final id in ['source', 'open', 'closed']) id: WidgetStatesController(),
    };
    for (final controller in states.values) {
      addTearDown(controller.dispose);
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessDark),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                for (final MapEntry(key: id, value: controller) in states.entries)
                  TreeDropRow(
                    id: id,
                    label: id,
                    depth: 0,
                    enabled: true,
                    acceptsChildren: true,
                    canMove: (_, _) => id == 'open',
                    onMove: (_, _) {},
                    child: TextButton(
                      style: TreeDropRow.style(BTheme.of(context), 0),
                      statesController: controller,
                      onPressed: () {},
                      child: Text(id),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final dropTarget = BTheme.of(tester.element(find.text('open'))).colors.dropTarget;
    bool highlighted(String id) => tester
        .widgetList<ColoredBox>(find.ancestor(of: find.text(id), matching: find.byType(ColoredBox)))
        .any((box) => box.color == dropTarget);
    bool hovered(String id) => states[id]!.value.contains(WidgetState.hovered);

    final mouse = await tester.startGesture(tester.getCenter(find.text('source')), kind: PointerDeviceKind.mouse);
    for (final id in ['open', 'closed']) {
      await mouse.moveTo(tester.getCenter(find.text(id)));
      await tester.pumpAndSettle();
      expect(highlighted(id), id == 'open', reason: id);
      // Hover would cover the drop color.
      expect(hovered(id), isFalse, reason: id);
    }
    await mouse.up();
    await tester.pumpAndSettle();
    expect(hovered('closed'), isTrue);
  });
}
