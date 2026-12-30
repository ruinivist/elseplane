// Verifies how shared controls react to the pointer and the keyboard.
// Exercises the keyboard outline, chosen options, confirmations and keyboard scrolling.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Tests ----------

void main() {
  testWidgets('the keyboard outline follows keys and not the pointer', (tester) async {
    final second = FocusNode();
    addTearDown(second.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('First')),
            TextButton(focusNode: second, onPressed: second.requestFocus, child: const Text('Second')),
          ],
        ),
      ),
    );
    expect(_outlined(tester), isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_outlined(tester), ['First']);

    await tester.tap(find.text('Second'));
    await tester.pump();
    expect(second.hasPrimaryFocus, isTrue);
    expect(_outlined(tester), isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_outlined(tester), ['First']);
  });

  testWidgets('dropdown options show the outline for arrows and not for hover', (tester) async {
    await tester.pumpWidget(_app(_select(count: 3)));
    await tester.tap(find.byType(Select<int>));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Option 1')));
    await tester.pumpAndSettle();
    expect(_outlined(tester), isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_outlined(tester), ['Option 2']);
  });

  testWidgets('the chosen option still reacts to hover and press', (tester) async {
    await tester.pumpWidget(_app(_select(count: 3), surfaces: SurfaceStyle.glass));
    await tester.tap(find.byType(Select<int>));
    await tester.pumpAndSettle();
    final option = find.byKey(const ValueKey('select-option-0'));
    Color fill() => tester.widget<Material>(find.descendant(of: option, matching: find.byType(Material)).first).color!;

    final rest = fill();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(option));
    await tester.pumpAndSettle();
    final hovered = fill();
    await mouse.down(tester.getCenter(option));
    await tester.pumpAndSettle();
    expect(hovered, isNot(rest));
    expect(fill(), isNot(rest));
    expect(fill(), isNot(hovered));
    await mouse.up();
  });

  testWidgets('Enter chooses nothing on a newly opened confirmation', (tester) async {
    var answers = 0;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showScaleDialog<void>(
              context: context,
              builder: (_) => SurfaceConfirmationDialog(
                title: const Text('Delete?'),
                content: const Text('It will be gone.'),
                actions: [
                  TextButton(onPressed: () {}, child: const Text('Cancel')),
                  FilledButton(onPressed: () => answers++, child: const Text('Delete')),
                ],
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    // Opening by key would leave focus on the button behind the dialog if the dialog did not take it.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.byElementPredicate((element) => element == FocusManager.instance.primaryFocus!.context),
        matching: find.byType(SurfaceConfirmationDialog),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Delete?'), findsOneWidget);
    expect(answers, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, 1);
  });

  testWidgets('arrows keep the highlighted option in view with large text', (tester) async {
    await tester.pumpWidget(
      _app(
        SearchableSelect<int>(value: 0, options: _options(40), searchHint: 'Search', onChanged: (_) {}),
        textScale: 3,
      ),
    );
    await tester.tap(find.byType(SearchableSelect<int>));
    await tester.pumpAndSettle();
    for (var i = 0; i < 25; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final option = tester.getRect(find.byKey(const ValueKey('searchable-select-option-25')));
    final list = tester.getRect(find.byType(ListView));
    expect(option.top, greaterThanOrEqualTo(list.top - 0.01));
    expect(option.bottom, lessThanOrEqualTo(list.bottom + 0.01));
  });

  testWidgets('the first arrow after narrowing a long list keeps its option in view', (tester) async {
    await tester.pumpWidget(
      _app(SearchableSelect<int>(value: 0, options: _options(1000), searchHint: 'Search', onChanged: (_) {})),
    );
    await tester.tap(find.byType(SearchableSelect<int>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Option 9');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Option 90').hitTestable(), findsOneWidget);
    expect(_outlined(tester), ['Option 900']);
  });

  testWidgets('Tab stays safe and the first Down chooses the second result', (tester) async {
    int? selected;
    await tester.pumpWidget(
      _app(
        SearchableSelect<int>(value: 0, options: _options(40), searchHint: 'Search', onChanged: (v) => selected = v),
      ),
    );
    await tester.tap(find.byType(SearchableSelect<int>));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SearchableSelect<int>));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selected, 1);
  });
}

// ---------- Helpers ----------

Widget _app(Widget child, {double textScale = 1, SurfaceStyle surfaces = SurfaceStyle.solid}) => MaterialApp(
  theme: buildThemeData(starlessDark, surfaces),
  builder: (context, app) => MediaQuery.withClampedTextScaling(
    minScaleFactor: textScale,
    maxScaleFactor: textScale,
    child: app!,
  ),
  home: Scaffold(
    body: Align(alignment: Alignment.topLeft, child: child),
  ),
);

List<SelectOption<int>> _options(int count) => [
  for (var i = 0; i < count; i++) SelectOption(value: i, label: 'Option ${'$i'.padLeft(count > 9 ? 2 : 1, '0')}'),
];

Widget _select({required int count}) => Select<int>(value: 0, options: _options(count), onChanged: (_) {});

/// Labels of the buttons that draw the keyboard outline.
List<String> _outlined(WidgetTester tester) => [
  for (final element in find.byType(CustomPaint).evaluate())
    if ((element.widget as CustomPaint).foregroundPainter case final ControlPainter painter when painter.outlineVisible)
      tester
          .widget<Text>(
            find.descendant(of: find.byElementPredicate((e) => e == element), matching: find.byType(Text)).first,
          )
          .data!,
];
