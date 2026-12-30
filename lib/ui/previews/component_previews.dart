// Gives each app-wide UI component an independently discovered preview.
// Interactive wrappers keep each preview responsible for only its own state.

import 'package:elseplane/theme/control_style.dart';
import 'package:elseplane/theme/theme.dart';
import 'package:elseplane/ui/common/color_picker.dart';
import 'package:elseplane/ui/common/context_menu.dart';
import 'package:elseplane/ui/common/discrete_slider.dart';
import 'package:elseplane/ui/common/icon_drag.dart';
import 'package:elseplane/ui/common/inline_status.dart';
import 'package:elseplane/ui/common/labeled_switch.dart';
import 'package:elseplane/ui/common/panel_header.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:elseplane/ui/common/surface.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:elseplane/ui/common/surface_icon_button.dart';
import 'package:elseplane/ui/previews/theme_preview.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// ---------- Every state ----------

/// Shows each kind of control at rest, current and disabled. Hover, press and Tab through them for the other states.
@PreviewInEveryTheme('Controls', size: Size(760, 620))
Widget controlsPreview() => Builder(
  builder: (context) {
    final theme = BTheme.of(context);
    return _surface(
      Surface(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BSpacing.panel),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: BSpacing.dialog,
            children: [
              for (final enabled in [true, false]) _controls(theme, enabled ? () {} : null),
            ],
          ),
        ),
      ),
    );
  },
);

Widget _controls(BTheme theme, VoidCallback? onPressed) {
  final enabled = onPressed != null;
  return SizedBox(
    width: 320,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: BSpacing.related,
      children: [
        Text(enabled ? 'Enabled' : 'Disabled', style: theme.typo.label),
        Wrap(
          spacing: BSpacing.related,
          runSpacing: BSpacing.related,
          children: [
            TextButton(onPressed: onPressed, child: const Text('Quiet')),
            OutlinedButton(onPressed: onPressed, child: const Text('Outlined')),
            FilledButton(onPressed: onPressed, child: const Text('Filled')),
            TextButton(
              onPressed: onPressed,
              style: controlStyle(theme, danger: true),
              child: const Text('Danger'),
            ),
            FilledButton(
              onPressed: onPressed,
              style: filledStyle(theme, danger: true),
              child: const Text('Delete'),
            ),
            IconButton(onPressed: onPressed, tooltip: 'Icon', icon: const Icon(LucideIcons.settings)),
          ],
        ),
        Row(
          children: [
            for (final (marker, icon) in [
              (ControlMarker.line, LucideIcons.pencil),
              (ControlMarker.ring, LucideIcons.ban),
            ])
              for (final current in [false, true])
                IconButton(
                  onPressed: onPressed,
                  style: controlStyle(theme, current: current, marker: marker),
                  icon: Icon(icon),
                ),
          ],
        ),
        for (final current in [false, true])
          TextButton(
            onPressed: onPressed,
            style: rowStyle(theme, current: current, marker: ControlMarker.bar),
            child: Text(current ? 'Current row' : 'Row'),
          ),
        Select<String>(value: 'Dart', options: _selectOptions, onChanged: enabled ? (_) {} : null),
        SearchableSelect<String>(
          value: 'Dart',
          options: _selectOptions,
          searchHint: 'Search formats',
          onChanged: enabled ? (_) {} : null,
        ),
        for (final value in [false, true])
          LabeledSwitch(label: 'Switch', value: value, onChanged: enabled ? (_) {} : null),
        DiscreteSlider(value: 3, min: 1, max: 5, stepSize: 1, onChanged: enabled ? (_) {} : null),
        TextField(
          enabled: enabled,
          decoration: const InputDecoration(hintText: 'Hint'),
        ),
        TextField(
          enabled: enabled,
          decoration: const InputDecoration(hintText: 'Hint', errorText: 'Error'),
        ),
      ],
    ),
  );
}

// ---------- Components ----------

@Preview(name: 'Confirmation', size: Size(480, 280), theme: previewTheme, brightness: Brightness.dark)
Widget confirmationPreview() => Builder(
  builder: (context) => SurfaceConfirmationDialog(
    title: const Text('Delete “Notes”?'),
    content: const Text('This cannot be undone.'),
    actions: [
      TextButton(onPressed: () {}, child: const Text('Cancel')),
      FilledButton(
        style: filledStyle(BTheme.of(context), danger: true),
        onPressed: () {},
        child: const Text('Delete'),
      ),
    ],
  ),
);

@Preview(name: 'PanelHeader and InlineStatus', size: Size(400, 240), theme: previewTheme, brightness: Brightness.dark)
Widget panelPreview() => _surface(
  Surface(
    child: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeader(
            title: 'Panel',
            actions: [
              IconButton(
                style: BSizes.compactIconButtonStyle,
                tooltip: 'Close',
                onPressed: () {},
                icon: const Icon(LucideIcons.x),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [InlineStatus('Saved.', error: false), InlineStatus('Could not save.')],
            ),
          ),
        ],
      ),
    ),
  ),
);

@Preview(
  name: 'Surface',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget surfacePreview() => _surface(
  const Surface(
    child: Padding(padding: EdgeInsets.all(16), child: Text('Default')),
  ),
);

@Preview(
  name: 'SurfaceIconButton',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget surfaceIconButtonPreview() => _surface(
  Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SurfaceIconButton(icon: const Icon(LucideIcons.plus), tooltip: 'Add', onPressed: () {}),
      const SizedBox(width: 12),
      const SurfaceIconButton(
        icon: Icon(LucideIcons.check),
        tooltip: 'Done',
        onPressed: null,
      ),
    ],
  ),
);

@Preview(
  name: 'LabeledSwitch',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget labeledSwitchPreview() => const _LabeledSwitchPreview();

@Preview(
  name: 'IconDrag',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget iconDragPreview() => _surface(
  IconDrag(
    icon: const Icon(LucideIcons.move),
    semanticLabel: 'Drag',
    onDragStart: (_) => null,
  ),
);

@Preview(
  name: 'ColorControl',
  size: Size(320, 420),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget colorPickerPreview() => const _ColorPickerPreview();

@Preview(
  name: 'ContextMenu',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget contextMenuPreview() => Builder(
  builder: (context) {
    final theme = BTheme.of(context);
    final macOS = Theme.of(context).platform == TargetPlatform.macOS;
    SingleActivator shortcut(LogicalKeyboardKey key) => SingleActivator(key, meta: macOS, control: !macOS);
    return _surface(
      ContextMenu(
        semanticLabel: 'Context menu preview',
        groups: [
          [
            ContextMenuAction(
              label: 'Cut',
              icon: LucideIcons.scissors,
              shortcut: shortcut(LogicalKeyboardKey.keyX),
              onPressed: () {},
            ),
            ContextMenuAction(
              label: 'Copy',
              icon: LucideIcons.copy,
              shortcut: shortcut(LogicalKeyboardKey.keyC),
              onPressed: () {},
            ),
            ContextMenuAction(
              label: 'Paste',
              icon: LucideIcons.clipboardPaste,
              shortcut: shortcut(LogicalKeyboardKey.keyV),
              onPressed: () {},
            ),
          ],
          [
            ContextMenuAction(
              label: 'Arrange',
              icon: LucideIcons.layers,
              groups: [
                [
                  ContextMenuAction(
                    label: 'Bring Forward',
                    icon: LucideIcons.arrowUp,
                    onPressed: () {},
                    closeOnActivate: false,
                  ),
                ],
                [
                  ContextMenuAction(
                    label: 'Bring to Front',
                    icon: LucideIcons.bringToFront,
                    onPressed: () {},
                    closeOnActivate: false,
                  ),
                ],
              ],
            ),
          ],
          [
            ContextMenuAction(
              label: 'Delete',
              icon: BIcons.delete,
              destructive: true,
              onPressed: () {},
            ),
          ],
        ],
        child: Container(
          width: 240,
          height: 80,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colors.surface,
            borderRadius: BGeo.radiusMedium,
            border: Border.all(color: theme.colors.divider),
          ),
          child: Text('Click or right-click', style: theme.typo.body),
        ),
      ),
    );
  },
);

@Preview(
  name: 'ContextMenu with title',
  size: Size(400, 320),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget titledContextMenuPreview() {
  var auto = true;
  return StatefulBuilder(
    builder: (context, setState) {
      final macOS = Theme.of(context).platform == TargetPlatform.macOS;
      ContextMenuAction arrange(String label, IconData icon, {bool backward = false, bool shift = false}) =>
          ContextMenuAction(
            label: label,
            icon: icon,
            shortcut: SingleActivator(
              backward ? LogicalKeyboardKey.bracketLeft : LogicalKeyboardKey.bracketRight,
              meta: macOS,
              control: !macOS,
              shift: shift,
            ),
            onPressed: () {},
            closeOnActivate: false,
          );
      return _surface(
        ContextMenu(
          title: 'Arrange',
          semanticLabel: 'Arrange preview',
          groups: [
            [
              ContextMenuAction.toggle(
                label: 'Auto',
                value: auto,
                onPressed: () => setState(() => auto = !auto),
                closeOnActivate: false,
              ),
            ],
            [
              arrange('Bring Forward', LucideIcons.arrowUp),
              arrange('Send Backward', LucideIcons.arrowDown, backward: true),
            ],
            [
              arrange('Bring to Front', LucideIcons.bringToFront, shift: true),
              arrange('Send to Back', LucideIcons.sendToBack, backward: true, shift: true),
            ],
          ],
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Open Arrange'),
          ),
        ),
      );
    },
  );
}

@Preview(
  name: 'DiscreteSlider',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget discreteSliderPreview() => const _DiscreteSliderPreview();

@Preview(
  name: 'Select',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget selectPreview() => const _SelectPreview();

@Preview(
  name: 'SearchableSelect',
  size: Size(400, 240),
  theme: previewTheme,
  brightness: Brightness.light,
)
Widget searchableSelectPreview() => const _SearchableSelectPreview();

Widget _surface(Widget child) => Builder(
  builder: (context) => ColoredBox(
    color: BTheme.of(context).colors.canvas,
    child: Center(child: child),
  ),
);

class _LabeledSwitchPreview extends StatefulWidget {
  const _LabeledSwitchPreview();

  @override
  State<_LabeledSwitchPreview> createState() => _LabeledSwitchPreviewState();
}

class _LabeledSwitchPreviewState extends State<_LabeledSwitchPreview> {
  var _value = true;

  @override
  Widget build(BuildContext context) {
    final theme = BTheme.of(context);
    return _surface(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Icon(
            LucideIcons.settings,
            color: theme.colors.secondary,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 200,
            height: 46,
            child: Surface(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: LabeledSwitch(
                  label: 'Show line numbers',
                  value: _value,
                  onChanged: (value) => setState(() => _value = value),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorPickerPreview extends StatefulWidget {
  const _ColorPickerPreview();

  @override
  State<_ColorPickerPreview> createState() => _ColorPickerPreviewState();
}

class _ColorPickerPreviewState extends State<_ColorPickerPreview> {
  String? _preset = 'Text';
  Color _custom = const Color(0x803b82f6);

  @override
  Widget build(BuildContext context) {
    final BColors(:text, :accent, :danger) = BTheme.of(context).colors;
    final presets = {'Text': text, 'Accent': accent, 'Danger': danger};
    return _surface(
      ColorControl<String>(
        id: 'preview',
        presets: [for (final MapEntry(:key, :value) in presets.entries) (value: key, label: key, color: value)],
        selected: _preset,
        color: presets[_preset] ?? _custom,
        onPresetChanged: (value) => setState(() => _preset = value),
        onCustomChanged: (value) => setState(() {
          _preset = null;
          _custom = value;
        }),
      ),
    );
  }
}

class _DiscreteSliderPreview extends StatefulWidget {
  const _DiscreteSliderPreview();

  @override
  State<_DiscreteSliderPreview> createState() => _DiscreteSliderPreviewState();
}

class _DiscreteSliderPreviewState extends State<_DiscreteSliderPreview> {
  double _value = 3;

  @override
  Widget build(BuildContext context) => _surface(
    SizedBox(
      width: 320,
      child: DiscreteSlider(
        value: _value,
        min: 1,
        max: 5,
        stepSize: 1,
        onChanged: (next) => setState(() => _value = next),
      ),
    ),
  );
}

const List<SelectOption<String>> _selectOptions = [
  SelectOption(value: 'Canvas', label: 'Canvas'),
  SelectOption(value: 'Dart', label: 'Dart'),
  SelectOption(value: 'Markdown', label: 'Markdown'),
];

class _SelectPreview extends StatefulWidget {
  const _SelectPreview();

  @override
  State<_SelectPreview> createState() => _SelectPreviewState();
}

class _SelectPreviewState extends State<_SelectPreview> {
  String _value = 'Canvas';

  @override
  Widget build(BuildContext context) => _surface(
    Select<String>(
      value: _value,
      options: _selectOptions,
      onChanged: (next) => setState(() => _value = next),
    ),
  );
}

class _SearchableSelectPreview extends StatefulWidget {
  const _SearchableSelectPreview();

  @override
  State<_SearchableSelectPreview> createState() => _SearchableSelectPreviewState();
}

class _SearchableSelectPreviewState extends State<_SearchableSelectPreview> {
  String _value = 'Dart';

  @override
  Widget build(BuildContext context) => _surface(
    SearchableSelect<String>(
      value: _value,
      options: _selectOptions,
      preferredValues: const ['Dart'],
      searchHint: 'Search formats',
      onChanged: (next) => setState(() => _value = next),
    ),
  );
}
