// Verifies that canvas controls stay apart and usable at every width.
// Exercises title anchoring, wrapping, and pointer access in canvas chrome.

import 'dart:math' as math;

import 'package:elseplane/canvas/editor/widgets/canvas_chrome.dart';
import 'package:elseplane/canvas/editor/widgets/canvas_toolbar.dart';
import 'package:elseplane/canvas/editor/widgets/tool_options.dart';
import 'package:elseplane/canvas/editor/widgets/toolbar_button.dart';
import 'package:elseplane/library/widgets/canvas_title.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/ui/common/surface_icon_button.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_helpers.dart';

// ---------- Tests ----------

void main() {
  for (final (width, titleBelow, actionBelow) in [
    (1000.0, false, false),
    (500.0, false, true),
    (200.0, true, true),
  ]) {
    testWidgets('the title stays fixed when Commit appears at width $width', (tester) async {
      setViewSize(tester, Size(width, 520));
      final semantics = tester.ensureSemantics();
      var explorerOpens = 0;
      var commitOpens = 0;
      var touchOnly = false;
      late StateSetter update;
      final name = titleBelow ? 'A very long canvas name within a narrow editor' : 'Physics';
      const toolbarKey = ValueKey('toolbar');
      const settingsKey = ValueKey('settings');
      const optionsKey = ValueKey('options');
      final action = find.widgetWithText(TextButton, 'Commit');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildThemeData(starlessLight, SurfaceStyle.solid),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return CanvasChrome(
                  title: CanvasTitle(
                    path: ['Folder', name],
                    indicator: '*',
                    indicatorLabel: 'Uncommitted changes',
                    actionLabel: 'Commit',
                    showActionWithoutHover: touchOnly,
                    onAction: () => commitOpens++,
                    onPressed: () => explorerOpens++,
                  ),
                  toolbar: const SizedBox(key: toolbarKey, width: 170, height: 40),
                  settingsButton: const IconButton(key: settingsKey, onPressed: null, icon: Icon(Icons.settings)),
                  toolOptions: const ToolOptions(child: SizedBox(key: optionsKey, height: 60)),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final marker = find.text('*');
      final title = find.ancestor(of: marker, matching: find.byType(InkWell));
      final initialTitle = tester.getRect(title);
      final toolbar = tester.getRect(find.byKey(toolbarKey));
      expect(tester.renderObject<RenderParagraph>(find.text(name)).didExceedMaxLines, titleBelow);
      expect(initialTitle.top, titleBelow ? greaterThan(toolbar.bottom) : toolbar.top);
      expect(action, findsNothing);
      expect(marker.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Uncommitted changes'), findsNothing);
      expect(find.bySemanticsLabel('Folder / $name, Uncommitted changes'), findsOneWidget);
      semantics.dispose();

      final gap = Offset(tester.getRect(marker).right + 4, initialTitle.center.dy);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: gap);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
      expect(tester.getRect(title), initialTitle);
      final actionBounds = tester.getRect(action);
      final path = find.text('Folder / $name');
      if (titleBelow) {
        final tooltip = find.ancestor(of: path, matching: find.byType(FadeTransition)).first;
        expect(tester.getRect(tooltip).top, greaterThan(actionBounds.bottom));
      } else {
        expect(path, findsNothing);
      }
      if (actionBelow) {
        expect(actionBounds.top, initialTitle.bottom);
        expect(actionBounds.left, initialTitle.left);
      } else {
        expect(actionBounds.left, initialTitle.right);
        expect(actionBounds.center.dy, initialTitle.center.dy);
      }
      for (final key in [toolbarKey, settingsKey, optionsKey]) {
        expect(actionBounds.overlaps(tester.getRect(find.byKey(key))), isFalse);
      }
      await tester.tapAt(gap, kind: PointerDeviceKind.mouse);
      expect(explorerOpens, 1);
      expect(commitOpens, 0);

      await mouse.moveTo(actionBounds.center);
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
      await tester.tap(action, kind: PointerDeviceKind.mouse);
      expect(explorerOpens, 1);
      expect(commitOpens, 1);
      await mouse.moveTo(const Offset(1, 500));
      await tester.pumpAndSettle();
      expect(action, findsNothing);
      expect(tester.getRect(title), initialTitle);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(explorerOpens, 2);
      expect(commitOpens, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(commitOpens, 2);
      expect(explorerOpens, 2);

      FocusManager.instance.primaryFocus?.unfocus();
      update(() => touchOnly = true);
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
      expect(tester.getRect(title), initialTitle);
      await tester.tap(marker);
      expect(explorerOpens, 3);
      expect(commitOpens, 2);
      await tester.tap(action);
      expect(commitOpens, 3);
      expect(explorerOpens, 3);
      expect(tester.takeException(), isNull);
    });
  }

  for (final density in [VisualDensity.compact, VisualDensity.standard]) {
    for (final (width, titleBeside, rows) in [
      (1200.0, true, [7]),
      (640.0, false, [7]),
      (488.0, false, [7]),
      (320.0, false, [4, 3]),
      (220.0, false, [3, 2, 2]),
    ]) {
      testWidgets('controls stay apart and usable at width $width with ${density.horizontal} density', (tester) async {
        setViewSize(tester, Size(width, 700));
        final chrome = _Chrome();
        await tester.pumpWidget(chrome.build(density: density));
        await tester.pumpAndSettle();

        final toolbar = tester.getRect(chrome.toolbar);
        final title = tester.getRect(chrome.titleViewport);
        final settings = tester.getRect(chrome.settings);
        final options = tester.getRect(chrome.options);
        final controls = [toolbar, title, settings, options];
        for (final (index, bounds) in controls.indexed) {
          expect(bounds.left, greaterThanOrEqualTo(0));
          expect(bounds.right, lessThanOrEqualTo(width));
          expect(bounds.bottom, lessThanOrEqualTo(700));
          for (final other in controls.skip(index + 1)) {
            expect(bounds.overlaps(other), isFalse, reason: '$bounds and $other');
          }
        }
        expect(title.top, titleBeside ? toolbar.top : greaterThan(toolbar.bottom));

        final tops = [for (var tool = 0; tool < 7; tool++) tester.getRect(chrome.tool(tool)).top];
        expect([for (final top in tops.toSet()) tops.where((value) => value == top).length], rows);
        for (var tool = 0; tool < 7; tool++) {
          await tester.tap(chrome.tool(tool));
          await tester.pump();
          expect(tester.widget<ToolbarButton>(chrome.tool(tool)).selected, isTrue);
        }
        await tester.tap(find.text('Untitled'));
        await tester.tap(chrome.settings);
        await tester.tapAt(Offset(width - 2, 680));
        expect((chrome.titleClicks, chrome.settingsClicks, chrome.canvasClicks), (1, 1, 1));
      });
    }
  }

  testWidgets('hovering the title reveals a scrollable path without moving the controls', (tester) async {
    setViewSize(tester, const Size(1000, 700));
    final chrome = _Chrome();
    await tester.pumpWidget(chrome.build());
    await tester.pumpAndSettle();
    final toolbar = tester.getRect(chrome.toolbar);
    final title = tester.getRect(chrome.titleViewport);
    expect(title.top, toolbar.top);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(chrome.titleViewport));
    await tester.pumpAndSettle();
    expect(tester.getRect(chrome.toolbar), toolbar);
    expect(tester.getRect(chrome.titleViewport).top, title.top);
    expect(tester.getRect(chrome.titleViewport).overlaps(toolbar), isFalse);
    final position = tester
        .state<ScrollableState>(find.descendant(of: chrome.titleViewport, matching: find.byType(Scrollable)))
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(chrome.titleViewport, const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    await tester.tap(find.text('Untitled'));
    expect(chrome.titleClicks, 1);

    await mouse.moveTo(const Offset(500, 600));
    await tester.pumpAndSettle();
    expect(tester.getRect(chrome.titleViewport), title);
  });

  testWidgets('a longer name or larger text moves the title below the toolbar', (tester) async {
    setViewSize(tester, const Size(1000, 700));
    final chrome = _Chrome();

    Future<bool> titleBelow({MediaQueryData media = const MediaQueryData()}) async {
      await tester.pumpWidget(chrome.build(media: media));
      await tester.pumpAndSettle();
      return tester.getRect(chrome.titleViewport).top > tester.getRect(chrome.toolbar).bottom;
    }

    expect(await titleBelow(), isFalse);
    const largeText = MediaQueryData(
      textScaler: TextScaler.linear(1.5),
      boldText: true,
      letterSpacingOverride: 1,
      wordSpacingOverride: 2,
    );
    expect(await titleBelow(media: largeText), isTrue);
    chrome.name = 'A very long canvas title that needs horizontal scrolling';
    expect(await titleBelow(), isTrue);
    await titleBelow(media: largeText);
    expect(
      tester.widget<CanvasTitle>(find.byType(CanvasTitle)).collapsedWidthOf(tester.element(find.byType(CanvasChrome))),
      closeTo(tester.getSize(find.byType(CanvasTitle)).width, 0.001),
    );
  });

  testWidgets('tool options close and reopen without moving the title', (tester) async {
    setViewSize(tester, const Size(1000, 700));
    final chrome = _Chrome();
    await tester.pumpWidget(chrome.build());
    await tester.pumpAndSettle();
    final title = tester.getRect(chrome.titleViewport);
    chrome.showOptions = false;
    await tester.pumpWidget(chrome.build());
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getRect(chrome.titleViewport), title);
    await tester.pumpAndSettle();
    expect(find.text('Options'), findsNothing);
    chrome.showOptions = true;
    await tester.pumpWidget(chrome.build());
    await tester.pumpAndSettle();
    expect(find.text('Options'), findsOneWidget);
    expect(tester.getRect(chrome.titleViewport), title);
  });

  testWidgets('controls stay inside the safe area', (tester) async {
    setViewSize(tester, const Size(320, 400));
    final chrome = _Chrome();
    await tester.pumpWidget(
      chrome.build(media: const MediaQueryData(padding: EdgeInsets.fromLTRB(10, 24, 18, 20))),
    );
    await tester.pumpAndSettle();
    for (final control in [chrome.toolbar, chrome.titleViewport, chrome.settings, chrome.options]) {
      final bounds = tester.getRect(control);
      expect(bounds.left, greaterThanOrEqualTo(10));
      expect(bounds.top, greaterThanOrEqualTo(24));
      expect(bounds.right, lessThanOrEqualTo(302));
      expect(bounds.bottom, lessThanOrEqualTo(380));
    }
  });

  testWidgets('anchors notifications below top controls without covering options', (tester) async {
    setViewSize(tester, const Size(1200, 700));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(starlessLight, SurfaceStyle.solid),
        home: const Scaffold(
          body: CanvasChrome(
            title: CanvasTitle(path: ['Physics']),
            toolbar: SizedBox(key: ValueKey('toolbar'), width: 700, height: 64),
            settingsButton: SizedBox(key: ValueKey('settings'), width: 40, height: 40),
            toolOptions: ToolOptions(child: SizedBox(key: ValueKey('notification-options'), height: 300)),
            notification: SizedBox(key: ValueKey('notification-slot'), width: 380, height: 56),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final slot = tester.getRect(find.byKey(const ValueKey('notification-slot')));
    final title = tester.getRect(find.byType(CanvasTitle));
    final toolbar = tester.getRect(find.byKey(const ValueKey('toolbar')));
    final settings = tester.getRect(find.byKey(const ValueKey('settings')));
    final options = tester.getRect(
      find.ancestor(
        of: find.byKey(const ValueKey('notification-options')),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    expect(slot.left, 12);
    expect(slot.top, math.max(title.bottom, math.max(toolbar.bottom, settings.bottom)) + 12);
    expect(slot.right, lessThan(options.left));
    expect(options.top, greaterThanOrEqualTo(toolbar.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('wrapped title positions tray and options restore when empty', (tester) async {
    setViewSize(tester, const Size(220, 420));
    var showNotification = false;
    late StateSetter update;

    Widget app() => MaterialApp(
      theme: buildThemeData(starlessLight, SurfaceStyle.solid),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return CanvasChrome(
              title: CanvasTitle(
                path: const ['Physics'],
                indicator: '*',
                indicatorLabel: 'Uncommitted changes',
                actionLabel: 'Commit',
                showActionWithoutHover: true,
                onAction: () {},
              ),
              toolbar: const SizedBox(key: ValueKey('wrapped-toolbar'), width: 160, height: 48),
              settingsButton: const SizedBox(key: ValueKey('wrapped-settings'), width: 40, height: 40),
              toolOptions: const ToolOptions(child: SizedBox(key: ValueKey('wrapped-options'), height: 800)),
              notification: showNotification
                  ? const SizedBox(key: ValueKey('wrapped-notification'), width: 196, height: 56)
                  : null,
            );
          },
        ),
      ),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final options = find.ancestor(
      of: find.byKey(const ValueKey('wrapped-options')),
      matching: find.byType(SingleChildScrollView),
    );
    final originalOptionsTop = tester.getRect(options).top;
    final toolbar = tester.getRect(find.byKey(const ValueKey('wrapped-toolbar')));
    final title = tester.getRect(find.byType(CanvasTitle));
    expect(title.top, greaterThan(toolbar.bottom));
    expect(title.height, greaterThan(40));

    update(() => showNotification = true);
    await tester.pumpAndSettle();
    final slot = tester.getRect(find.byKey(const ValueKey('wrapped-notification')));
    expect(slot.left, 12);
    expect(slot.top, title.bottom + 12);
    expect(tester.getRect(options).top, greaterThanOrEqualTo(slot.bottom + 12));

    update(() => showNotification = false);
    await tester.pumpAndSettle();
    expect(tester.getRect(options).top, originalOptionsTop);
    expect(tester.takeException(), isNull);
  });
}

// ---------- Fixture ----------

/// Builds the real toolbar, title, settings button and options over a clickable canvas.
/// Change a field and pump [build] again to update the controls.
class _Chrome {
  String name = 'Untitled';
  bool showOptions = true;
  int titleClicks = 0;
  int settingsClicks = 0;
  int canvasClicks = 0;
  final ValueNotifier<int> _selected = ValueNotifier(-1);

  final Finder toolbar = find.byKey(const ValueKey('toolbar-surface'));
  final Finder settings = find.byKey(const ValueKey('settings'));
  final Finder titleViewport = find.ancestor(
    of: find.byType(CanvasTitle),
    matching: find.byType(SingleChildScrollView),
  );
  final Finder options = find.ancestor(of: find.text('Options'), matching: find.byType(SingleChildScrollView));
  Finder tool(int index) => find.byKey(ValueKey('tool-$index'));

  Widget build({
    VisualDensity density = VisualDensity.standard,
    MediaQueryData media = const MediaQueryData(),
  }) => MaterialApp(
    theme: buildThemeData(starlessLight, SurfaceStyle.solid).copyWith(visualDensity: density),
    home: MediaQuery(
      data: media,
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => canvasClicks++),
            ),
            Positioned.fill(
              child: ValueListenableBuilder(
                valueListenable: _selected,
                builder: (context, selected, _) => CanvasChrome(
                  title: CanvasTitle(path: ['Folder', name], onPressed: () => titleClicks++),
                  toolbar: CanvasToolbar(
                    buttonsBuilder: ({required compact}) => [
                      for (var index = 0; index < 7; index++)
                        ToolbarButton(
                          key: ValueKey('tool-$index'),
                          compact: compact,
                          selected: selected == index,
                          onPressed: () => _selected.value = index,
                          child: const Icon(Icons.edit),
                        ),
                    ],
                  ),
                  settingsButton: SurfaceIconButton(
                    key: const ValueKey('settings'),
                    tooltip: 'Settings',
                    onPressed: () => settingsClicks++,
                    icon: const Icon(Icons.settings),
                  ),
                  toolOptions: ToolOptions(
                    child: showOptions ? const SizedBox(height: 1000, child: Text('Options')) : null,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
