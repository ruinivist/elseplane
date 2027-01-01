// Opens and builds the menu for the selected objects, the empty canvas and Arrange.
// CanvasView owns and provides the controller. Input, buttons and shortcuts open it or ask whether it is open.

import 'dart:async';

import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/geometry/canvas_layout.dart';
import 'package:elseplane/canvas/input/canvas_input.dart';
import 'package:elseplane/canvas/input/canvas_keys.dart';
import 'package:elseplane/canvas/session/editor_session.dart';
import 'package:elseplane/canvas/view/canvas_clipboard.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/context_menu.dart';
import 'package:infinite_lazy_grid/infinite_lazy_grid.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// ---------- Opening and closing ----------

/// Where the menu was opened, and the state it closes with.
@immutable
class OpenObjectMenu {
  const OpenObjectMenu({
    required this.interaction,
    required this.position,
    required this.viewport,
    required this.arrangeOnly,
  });

  final CanvasInteraction interaction;

  /// On the canvas, for Paste.
  final Offset position;
  final CanvasViewport viewport;
  final bool arrangeOnly;
}

/// Holds the open menu, or null. It serves every canvas the view shows, one after the other.
class ObjectMenuController extends ValueNotifier<OpenObjectMenu?> {
  ObjectMenuController(this._grid) : super(null);

  final LazyCanvasController _grid;
  final _menu = MenuController();
  final GlobalKey _anchor = GlobalKey();
  final _focus = FocusNode(debugLabel: 'Canvas context menu');

  bool get isOpen => value != null;
  CanvasViewport get _viewport => (offset: _grid.offset, scale: _grid.scale);

  /// Opens the menu of the element [id], or of the empty canvas.
  void open(CanvasInput input, String? id, Offset globalPosition) {
    final session = input.session;
    if (session.tool != CanvasTool.select) return;
    final pressed = session.element(id)?.id;
    if (pressed == null || !session.isSelected(pressed)) session.setSelection([?pressed]);
    if (pressed != null) session.promoteAuto([pressed]);
    _show(session, globalPosition);
  }

  /// Opens Arrange for the selection beside a button.
  void openArrange(CanvasInput input, Rect buttonBounds) {
    final session = input.session;
    if (input.blocked || session.tool != CanvasTool.select) return;
    session.endTyping();
    if (session.selectedIds.isEmpty) return;
    final context = _anchor.currentContext!;
    final left = buttonBounds.left - ContextMenu.widthOf(context, _arrangeActions(context, input)) - 4;
    _show(
      session,
      Offset(
        left >= MediaQuery.paddingOf(context).left ? left : buttonBounds.right + 4,
        buttonBounds.top,
      ),
      arrangeOnly: true,
    );
  }

  void _show(EditorSession session, Offset globalPosition, {bool arrangeOnly = false}) {
    session.finishOperation();
    // Reopening would otherwise close the old menu after the new menu is stored.
    if (_menu.isOpen) close();
    Offset localPosition() => (_anchor.currentContext!.findRenderObject()! as RenderBox).globalToLocal(globalPosition);
    final menu = value = OpenObjectMenu(
      interaction: session.interaction,
      position: _grid.offset + localPosition() / _grid.scale,
      viewport: _viewport,
      arrangeOnly: arrangeOnly,
    );
    // Build the menu items before opening; editor release callbacks finish first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!identical(menu, value)) return;
      _menu.open(position: localPosition());
      _focus.requestFocus();
    });
  }

  void _closed() {
    value = null;
    _focus.unfocus();
  }

  void close() {
    _menu.close();
    _closed();
  }

  /// Call after the session or the viewport changed.
  void closeIfStale(EditorSession session) {
    final menu = value;
    if (menu == null) return;
    if (!identical(menu.interaction, session.interaction) || menu.viewport != _viewport) close();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }
}

// ---------- Widget ----------

/// Mounts the menu of the provided [ObjectMenuController]. Place it at the corner of the canvas.
class ObjectMenu extends StatelessWidget {
  const ObjectMenu({required this.clipboard, super.key});

  final CanvasClipboard clipboard;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<ObjectMenuController>();
    final menu = context.select<ObjectMenuController, OpenObjectMenu?>((controller) => controller.value);
    // Edits can change the targets, their order or the frames they can move to while the menu is open.
    context.select<EditorSession, List<CanvasElementData>?>(
      (session) => menu == null ? null : session.document.elements,
    );
    final input = context.read<CanvasInput>();
    return ContextMenu(
      key: controller._anchor,
      controller: controller._menu,
      // A replaced menu reports closing after the new targets are captured.
      onClose: () {
        if (identical(menu, controller.value)) controller._closed();
      },
      consumeOutsideTap: false,
      title: menu != null && menu.arrangeOnly ? 'Arrange' : null,
      groups: switch (menu) {
        null => const [],
        OpenObjectMenu(arrangeOnly: true) => _arrangeActions(context, input, focus: controller._focus),
        OpenObjectMenu(:final position) => _objectActions(
          context,
          input,
          clipboard,
          position: position,
          focus: controller._focus,
        ),
      },
      child: const SizedBox.shrink(),
    );
  }
}

// ---------- Actions ----------

CanvasKeys _keysOf(BuildContext context) => CanvasKeys(Theme.of(context).platform);

List<CanvasElementData> _targets(EditorSession session) =>
    session.document.elements.where((value) => session.isSelected(value.id)).toList();

/// What Arrange offers. As a menu of its own, its first usable action takes [focus].
List<List<ContextMenuAction>> _arrangeActions(BuildContext context, CanvasInput input, {FocusNode? focus}) {
  final session = input.session;
  final keys = _keysOf(context);
  Iterable<CanvasElementData> liveMembers() => _targets(session).where((value) => value is! FrameElementData);
  final members = liveMembers();
  var needsFocus = focus != null && members.isEmpty;
  ContextMenuAction arrange(ArrangeAction action, String label, IconData icon) {
    final enabled = session.layout.arrangedOrder(session.selectedIds, action) != null;
    final focused = needsFocus && enabled;
    if (focused) needsFocus = false;
    return ContextMenuAction(
      label: label,
      focusNode: focused ? focus : null,
      icon: icon,
      onPressed: enabled
          ? () {
              if (input.canRunCommand) session.arrange(session.selectedIds, action);
            }
          : null,
      closeOnActivate: false,
      shortcut: keys.arrange(action).first,
    );
  }

  return [
    if (members.isNotEmpty)
      [
        ContextMenuAction.toggle(
          label: 'Auto',
          value: members.every((value) => value.autoArrange),
          focusNode: focus,
          onPressed: () {
            final live = liveMembers();
            if (live.isEmpty || !input.canRunCommand) return;
            session.setAutoArrange(session.selectedIds, value: !live.every((value) => value.autoArrange));
          },
          closeOnActivate: false,
        ),
      ],
    [
      arrange(ArrangeAction.forward, 'Bring Forward', LucideIcons.arrowUp),
      arrange(ArrangeAction.backward, 'Send Backward', LucideIcons.arrowDown),
    ],
    [
      arrange(ArrangeAction.front, 'Bring to Front', LucideIcons.bringToFront),
      arrange(ArrangeAction.back, 'Send to Back', LucideIcons.sendToBack),
    ],
  ];
}

List<List<ContextMenuAction>> _objectActions(
  BuildContext context,
  CanvasInput input,
  CanvasClipboard clipboard, {
  required Offset position,
  required FocusNode focus,
}) {
  final session = input.session;
  final targets = _targets(session);
  final keys = _keysOf(context);
  final CanvasClipboard(:canCopyDirectly, :canPasteDirectly) = clipboard;
  final ids = targets.map((v) => v.id).toSet();
  final frame = targets.length == 1 && targets.first is FrameElementData ? targets.first as FrameElementData : null;
  final members = targets.whereType<FrameMemberData>().toList();
  final frames = session.document.elements.whereType<FrameElementData>();
  final transfer = session.canTransfer(ids);
  final names = <String, int>{};
  if (members.isNotEmpty) {
    for (final f in frames) {
      names.update(f.displayName, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  final auto = members.every((v) => v.autoFrame);
  final lock = session.lockChange(ids);
  VoidCallback run(VoidCallback command) =>
      () => input.runCommand(command);
  return [
    [
      if (targets.isNotEmpty) ...[
        if (frame != null)
          ContextMenuAction(
            label: 'Rename',
            icon: LucideIcons.pencil,
            focusNode: focus,
            onPressed: run(() => input.target(frame.id).activate(edit: EditorField.frameName)),
          ),
        ContextMenuAction(
          label: 'Cut',
          icon: LucideIcons.scissors,
          shortcut: keys.cut,
          focusNode: frame == null && canCopyDirectly ? focus : null,
          onPressed: canCopyDirectly ? run(() => unawaited(clipboard.copy(null, cut: true))) : null,
        ),
        ContextMenuAction(
          label: 'Copy',
          icon: LucideIcons.copy,
          shortcut: keys.copy,
          onPressed: canCopyDirectly ? run(() => unawaited(clipboard.copy(null))) : null,
        ),
      ],
      ContextMenuAction(
        label: 'Paste',
        icon: LucideIcons.clipboardPaste,
        shortcut: keys.paste,
        focusNode: frame == null && (targets.isEmpty || !canCopyDirectly) && canPasteDirectly ? focus : null,
        onPressed: canPasteDirectly ? run(() => unawaited(clipboard.paste(null, position: position))) : null,
      ),
    ],
    if (targets.isNotEmpty) ...[
      [
        ContextMenuAction(
          label: 'Arrange',
          icon: LucideIcons.layers,
          focusNode: frame == null && !canCopyDirectly && !canPasteDirectly ? focus : null,
          groups: _arrangeActions(context, input),
        ),
        if (frame != null)
          ContextMenuAction(
            label: 'Fit to contents',
            icon: LucideIcons.scan,
            onPressed: frame.locked || !session.hasMembers(frame.id) ? null : run(() => session.fitFrame(frame.id)),
          ),
        if (members.length == targets.length) ...[
          ContextMenuAction(
            label: 'Frame selection',
            icon: LucideIcons.frame,
            shortcut: keys.wrapInFrame,
            onPressed: transfer ? run(() => session.wrapInFrame(ids)) : null,
          ),
          ContextMenuAction(
            label: 'Frame',
            icon: LucideIcons.frame,
            groups: [
              [
                ContextMenuAction.toggle(
                  label: 'Auto',
                  value: auto,
                  onPressed: transfer ? run(() => session.setAutoFrame(ids, enabled: !auto)) : null,
                ),
                if (members.any((m) => m.frameId != null))
                  ContextMenuAction(
                    label: 'Remove from frame',
                    icon: LucideIcons.circleMinus,
                    onPressed: transfer ? run(() => session.transfer(ids, null)) : null,
                  ),
                ContextMenuAction(
                  label: 'Move to',
                  icon: LucideIcons.folderInput,
                  groups: frames.isEmpty
                      ? const []
                      : [
                          [
                            for (final (index, f) in frames.indexed)
                              ContextMenuAction(
                                label: names[f.displayName] == 1 ? f.displayName : '${f.displayName} (${index + 1})',
                                icon: LucideIcons.frame,
                                onPressed: !transfer || f.locked ? null : run(() => session.transfer(ids, f.id)),
                              ),
                          ],
                        ],
                ),
              ],
            ],
          ),
        ],
        ContextMenuAction(
          label: lock.lock ? 'Lock' : 'Unlock',
          icon: lock.lock ? LucideIcons.lock : LucideIcons.lockOpen,
          shortcut: keys.lock,
          onPressed: lock.ids.isEmpty ? null : run(() => session.toggleLock(ids)),
        ),
        if (targets.every((value) => value is TextElementData))
          ContextMenuAction(
            label: 'Convert to code',
            icon: LucideIcons.codeXml,
            onPressed: run(() => session.convert(ids, fontFamily: defaultFontFamily)),
          ),
        if (targets.every((value) => value is CodeElementData))
          ContextMenuAction(
            label: 'Convert to text',
            icon: LucideIcons.type,
            onPressed: run(() => session.convert(ids, fontFamily: defaultFontFamily)),
          ),
      ],
      [
        if (targets.any((v) => v is FrameElementData))
          ContextMenuAction(
            label: 'Ungroup',
            icon: LucideIcons.ungroup,
            shortcut: keys.ungroup,
            onPressed: run(() => session.ungroup(ids)),
          ),
        ContextMenuAction(
          label: 'Delete',
          icon: BIcons.delete,
          destructive: true,
          shortcut: keys.delete.first,
          onPressed: run(() => session.delete(ids)),
        ),
      ],
    ],
  ];
}
