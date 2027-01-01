import 'dart:convert';

import 'package:elseplane/app/app.dart';
import 'package:elseplane/app/canvas_page.dart';
import 'package:elseplane/app/workspace.dart';
import 'package:elseplane/attachments/attachment_store.dart';
import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/attachments/media_files.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/elements/code/code_editor_resources.dart';
import 'package:elseplane/canvas/elements/code/code_element_view.dart';
import 'package:elseplane/canvas/elements/element_resources.dart';
import 'package:elseplane/canvas/elements/markdown/text_markdown_images.dart';
import 'package:elseplane/canvas/elements/media/media_element_view.dart';
import 'package:elseplane/canvas/elements/media/media_resources.dart';
import 'package:elseplane/canvas/elements/text/text_editor_resources.dart';
import 'package:elseplane/canvas/elements/text/text_element_view.dart';
import 'package:elseplane/canvas/geometry/arrow_geometry.dart';
import 'package:elseplane/canvas/geometry/element_geometry.dart';
import 'package:elseplane/canvas/geometry/title_geometry.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/canvas_input_viewport.dart';
import 'package:elseplane/canvas/input/gestures/canvas_gesture.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_tool_options.dart';
import 'package:elseplane/canvas/widgets/canvas_actions.dart';
import 'package:elseplane/canvas/widgets/canvas_press.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/library_store.dart';
import 'package:elseplane/project/canvas_project_files.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/starless.dart';
import 'package:elseplane/theme/theme_data.dart';
import 'package:elseplane/theme/theme_definition.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../support/library_fixtures.dart';

export '../support/library_fixtures.dart' show PausedCall, TestAttachmentStore, TestLibraryStore, TestProjectFiles;

final onePixelPngBytes = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8A'
    'AQUBAScY42YAAAAASUVORK5CYII=',
  ),
);

/// Lets browser work finish while advancing the widget test's fake microtasks and frames.
Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
  await tester.runAsync(() async {
    final elapsed = Stopwatch()..start();
    while (!done() && elapsed.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(Duration.zero);
      await tester.pump();
    }
  });
  await tester.pumpAndSettle();
  expect(done(), isTrue);
}

/// Runs [act] and one frame, and passes each rebuilt element to [onRebuild].
Future<void> observeRebuilds(
  WidgetTester tester,
  Future<void> Function() act,
  void Function(Element element) onRebuild,
) async {
  final previousHook = debugOnRebuildDirtyWidget;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    previousHook?.call(element, builtOnce);
    onRebuild(element);
  };
  try {
    await act();
    await tester.pump();
  } finally {
    debugOnRebuildDirtyWidget = previousHook;
  }
}

/// Supplies the objects that editor widgets look up, for tests that mount them without an app.
/// Pass [notifications] to inspect reported messages, or show them with a [NotificationHost].
Widget provideEditor({
  required Widget child,
  EditorSession? session,
  AttachmentStore? attachmentStore,
  Attachments? attachments,
  NotificationController? notifications,
}) => MultiProvider(
  providers: [
    if (notifications == null)
      ChangeNotifierProvider<NotificationController>(create: (_) => NotificationController())
    else
      ChangeNotifierProvider<NotificationController>.value(value: notifications),
    Provider<Attachments>.value(value: attachments ?? Attachments(attachmentStore ?? TestAttachmentStore())),
    ChangeNotifierProvider<EditorSession?>.value(value: session),
  ],
  child: child,
);

/// Mounts the options of the session's active element without a canvas, for use below [provideEditor].
Widget testToolOptions({Future<void> Function(String) loadFont = loadTextFont}) => MultiProvider(
  providers: [
    ChangeNotifierProvider<CanvasInput>(create: (_) => _IdleCanvasInput()),
    Provider<CanvasActions>.value(value: _IdleCanvasActions()),
  ],
  child: CanvasToolOptions(enabled: true, loadFont: loadFont),
);

class _IdleCanvasInput extends Fake with ChangeNotifier implements CanvasInput {
  @override
  bool get canRunCommand => true;
  @override
  void optionsPointerDown(PointerDownEvent event) {}
  @override
  void pointerUp(PointerUpEvent event) {}
  @override
  void pointerCancel(PointerCancelEvent event) {}
}

class _IdleCanvasActions extends Fake implements CanvasActions {
  @override
  void resumeEditorFocus() {}
}

Future<void> pumpCanvas(
  WidgetTester tester,
  LibraryStore libraryStore, {
  AttachmentStore? attachmentStore,
  Future<CanvasClipboardSnapshot> Function()? readClipboard,
  Future<void> Function(String text)? writeClipboardText,
  TargetPlatform? platform,
  ThemeDefinition theme = starlessLight,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildThemeData(theme).copyWith(platform: platform),
      home: Workspace(
        libraryStore: libraryStore,
        attachmentStore: attachmentStore ?? TestAttachmentStore(),
        projectFiles: TestProjectFiles(),
        readClipboard: readClipboard,
        writeClipboardText: writeClipboardText,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> pumpElseplaneApp(
  WidgetTester tester, {
  AttachmentStore? attachmentStore,
  LibraryStore? libraryStore,
  CanvasProjectFiles? projectFiles,
}) async {
  await tester.pumpWidget(
    ElseplaneApp(
      attachmentStore: attachmentStore ?? TestAttachmentStore(),
      libraryStore: libraryStore ?? TestLibraryStore(),
      projectFiles: projectFiles,
    ),
  );
  await tester.pump();
  await tester.pump();
}

ElseplaneApp testElseplaneApp([LibraryStore? store]) =>
    ElseplaneApp(libraryStore: store ?? TestLibraryStore(), attachmentStore: TestAttachmentStore());

Future<void> placeCodeBlock(WidgetTester tester, Offset position) async {
  await tester.tap(find.byKey(const ValueKey('toolbar-code')));
  await tester.pump();
  await tester.tapAt(position, kind: PointerDeviceKind.mouse);
  await tester.pump();
}

Future<void> placeTextBlock(WidgetTester tester, Offset position) async {
  await tester.tap(find.byKey(const ValueKey('toolbar-text')));
  await tester.pump();
  await tester.tapAt(position, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await tester.pump();
}

Future<void> pumpPastSave(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 320));
  await tester.pump();
}

// ---------- Canvas access and input ----------

/// Reads an object that Workspace, SharedCanvas or [provideEditor] supplies to the open canvas page.
T canvasProvided<T>(WidgetTester tester) => tester.element(find.byType(CanvasPage)).read<T>();

EditorSession canvasSession(WidgetTester tester) => canvasProvided<EditorSession>(tester);

LazyCanvasController canvasController(WidgetTester tester) =>
    tester.widget<LazyCanvas>(find.byType(LazyCanvas)).controller;

TextEditorResources textBlock(WidgetTester tester) =>
    tester.widget<TextElementView>(find.byType(TextElementView)).resources;

CodeEditorResources codeBlock(WidgetTester tester) =>
    tester.widget<CodeElementView>(find.byType(CodeElementView)).resources;

MediaResources mediaBlock(WidgetTester tester) =>
    tester.widget<MediaElementView>(find.byType(MediaElementView)).resources;

Future<void> clickAt(WidgetTester tester, Offset position) async {
  await tester.tapAt(position, kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
}

Future<void> doubleClickAt(WidgetTester tester, Offset position) async {
  for (final start in [1000, 1100]) {
    final click = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await click.down(position, timeStamp: Duration(milliseconds: start));
    await click.up(timeStamp: Duration(milliseconds: start + 20));
    await tester.pump(const Duration(milliseconds: 80));
  }
  await tester.pumpAndSettle();
}

Future<void> controlClickAt(WidgetTester tester, Offset position) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.tapAt(position, kind: PointerDeviceKind.mouse);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

/// Presses [key] with Cmd on macOS or Ctrl elsewhere.
Future<void> pressCommand(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  TargetPlatform platform = TargetPlatform.linux,
  bool shift = false,
  bool repeat = false,
}) async {
  final modifier = platform == TargetPlatform.macOS ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  final physicalKey = switch (key) {
    LogicalKeyboardKey.braceLeft => PhysicalKeyboardKey.bracketLeft,
    LogicalKeyboardKey.braceRight => PhysicalKeyboardKey.bracketRight,
    _ => null,
  };
  // Flutter's default Android key map has no logical braces.
  await tester.sendKeyDownEvent(key, physicalKey: physicalKey, platform: 'web');
  if (repeat) await tester.sendKeyRepeatEvent(key, physicalKey: physicalKey, platform: 'web');
  await tester.sendKeyUpEvent(key, physicalKey: physicalKey, platform: 'web');
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

/// Sets the test window size in logical pixels until the test ends.
void setViewSize(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

// ---------- Link launching ----------

/// Replaces the platform URL launcher until the test ends.
FakeUrlLauncher installUrlLauncher() {
  final original = UrlLauncherPlatform.instance;
  final launcher = FakeUrlLauncher();
  UrlLauncherPlatform.instance = launcher;
  addTearDown(() => UrlLauncherPlatform.instance = original);
  return launcher;
}

/// Records opened links. Set [successful] or [error] to make later launches fail.
class FakeUrlLauncher extends UrlLauncherPlatform {
  final launched = <String>[];
  final options = <LaunchOptions>[];
  bool successful = true;
  Exception? error;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    this.options.add(options);
    if (error case final value?) throw value;
    return successful;
  }
}

// ---------- Document fixtures ----------

/// Builds a new fixture from a private editable list.
/// Published documents remain immutable throughout test setup.
extension CanvasDocumentFixture on CanvasDocument {
  CanvasDocument withElements(void Function(List<CanvasElementData>) update) {
    final elements = this.elements.toList();
    update(elements);
    return copyWith(elements: elements);
  }
}

// ---------- Editor fixtures ----------

EditorSession testSession(CanvasDocument document) {
  final session = EditorSession(document);
  addTearDown(session.dispose);
  return session;
}

EditorSession _elementSession(CanvasElementData data) =>
    testSession(CanvasDocument(background: CanvasBackgroundKind.plain, elements: [data]));

TextEditorResources testTextModel(TextElementData data, {AttachmentStore? attachmentStore}) =>
    TextEditorResources(_elementSession(data), data, Attachments(attachmentStore ?? TestAttachmentStore()));

TextMarkdownImages testMarkdownImages([String source = '']) {
  final images = TextMarkdownImages(source, Attachments(TestAttachmentStore()));
  addTearDown(images.dispose);
  return images;
}

MediaResources testMediaModel(MediaElementData data, AttachmentStore store, {http.Client? previewClient}) =>
    MediaResources(_elementSession(data), data, Attachments(store), previewClient: previewClient);
ElementFixture<ArrowElementData> testArrowFixture(ArrowElementData data) =>
    ElementFixture(_elementSession(data), data.id);

extension SessionFixture on EditorSession {
  /// Resizes from the current size, as a whole drag does.
  void resizeBy(String id, Offset delta) => resize(id, layout.body(element(id)!), delta);
}

/// Sets up editor fixtures through the same operations used by presentation.
/// Keeps tests from writing presentation snapshots directly.
extension CanvasModelFixture on ElementResources {
  void setSelected({required bool value}) =>
      session.setSelection(value ? {...session.selectedIds, data.id} : ({...session.selectedIds}..remove(data.id)));
  void moveBy(Offset delta) {
    if (session.element(data.id) != null) session.move([data.id], delta);
  }

  void rotate(double angle) => session.rotate(data.id, angle);
  void setTitle(String title) => session.setCodeTitle(data.id, title);
  void setStyle(TextNodeStyle style) =>
      session.editOption<TextElementData>(data.id, (text) => text.copyWith(style: style), starts: false, ends: false);
  void setSize(Size size) {
    final current = (data as CodeElementData).size;
    session.resizeBy(data.id, Offset(size.width - current.width, size.height - current.height));
  }
}

Future<void> replaceTestEditor(WidgetTester tester, CanvasDocument document) async {
  final page = tester.widget<CanvasPage>(find.byType(CanvasPage));
  canvasSession(tester).endLifetime();
  await tester.pumpWidget(
    MaterialApp(
      theme: buildThemeData(starlessLight),
      home: provideEditor(
        session: testSession(document),
        attachments: canvasProvided<Attachments>(tester),
        child: CanvasPage(
          libraryPath: page.libraryPath,
          onOpenLibrary: page.onOpenLibrary,
          onImport: page.onImport,
          onExportCanvas: page.onExportCanvas,
          onExportLibrary: page.onExportLibrary,
          readClipboard: page.readClipboard,
          writeClipboardText: page.writeClipboardText,
        ),
      ),
    ),
  );
}

/// The drawing options of a new session.
DrawingDefaults testDrawingDefaults() => testSession(CanvasLibrary.emptyDocument).defaults;

/// A raw event for driving a gesture directly, on a canvas that is neither panned nor zoomed unless [canvas] differs.
PointerSample testSample(PointerEvent event, [Offset? canvas]) => PointerSample(event, canvas ?? event.localPosition);

/// A canvas without a mounted grid, which can be panned and zoomed.
class TestInputViewport implements CanvasInputViewport {
  final deltas = <Offset>[];
  Iterable<String> Function(Offset) hits = (_) => const [];
  int ends = 0;
  double zoom = 1;
  Offset offset = Offset.zero;
  @override
  double get scale => zoom;
  @override
  Offset screenToCanvas(Offset position) => offset + position / zoom;
  @override
  Offset globalToScreen(Offset position) => position;
  @override
  Iterable<String> overlapping(Rect rect) => ['b'];
  @override
  Iterable<String> hitTest(Offset position) => hits(position);
  @override
  void startPan(Offset position) {}
  @override
  void stopAnimation() {}
  @override
  void updatePan(Offset position, Offset delta) => deltas.add(delta);
  @override
  void endPan(Velocity velocity) => ends++;
}

/// Lets [child], the widget of element [id], be clicked and dragged without a mounted canvas.
Widget testPress(EditorSession session, String id, {required Widget child}) {
  final input = CanvasInput(
    session: session,
    viewport: TestInputViewport(),
    enabled: () => true,
    panSlop: (kind) => computePanSlop(kind, null),
    onCloseMenu: () {},
    onOpenMenu: (_, _) {},
    onPlace: (_) {},
    onAddText: (_) {},
    isOpenFieldAt: (_) => false,
    onStroke: (_) {},
    onArrow: (_) {},
    onShape: (_) {},
    onFrame: (_) {},
    onMarquee: () {},
    onArrowEnd: () {},
  );
  addTearDown(input.dispose);
  final entry = input.elementEntry(id);
  return Listener(
    onPointerDown: entry.pointerDown,
    onPointerUp: input.pointerUp,
    onPointerCancel: input.pointerCancel,
    child: CanvasPressScope(entry: entry, child: child),
  );
}

// ---------- Value-only element fixtures ----------

ElementFixture<T> canvasElement<T extends CanvasElementData>(WidgetTester tester, T value) =>
    ElementFixture(canvasSession(tester), value.id);

@immutable
class ElementFixture<T extends CanvasElementData> {
  const ElementFixture(this.session, this.id);
  final EditorSession session;
  final String id;
  T get data => session.element(id)! as T;
  bool get selected => session.isSelected(id);
  bool get showControls => session.controlsId == id;
  bool get autoArrange => data.autoArrange;
  Offset get canvasPosition => elementBounds(data, codeTitleHeight: elementTitleHeight, mediaSize: Size.zero).topLeft;
  Size get canvasSize => elementBounds(data, codeTitleHeight: elementTitleHeight, mediaSize: Size.zero).size;
  void setSelected({required bool value}) =>
      session.setSelection(value ? {...session.selectedIds, id} : session.selectedIds.difference({id}));
  @override
  bool operator ==(Object other) => other is ElementFixture && identical(session, other.session) && id == other.id;
  @override
  int get hashCode => Object.hash(session, id);
  void setAutoArrange({required bool value}) => session.setAutoArrange([id], value: value);
  void moveBy(Offset delta) => session.move([id], delta);
}

extension ArrowFixtureGeometry on ElementFixture<ArrowElementData> {
  ArrowGeometry get geometry => data.geometry;
  ArrowGeometry get localGeometry => data.localGeometry;
  Rect get bounds => data.bounds;
  Offset get start => data.start;
  Offset get end => data.end;
  List<Offset> get controls => data.controls;
  int get pointCount => data.pointCount;
  bool setPoint(int index, Offset point) {
    final previous = data;
    session.setArrowPoint(id, index, point);
    return previous != data;
  }
}
