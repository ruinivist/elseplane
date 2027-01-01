# Theme guide

Status: rules approved by the owner on 30 December 2026. The
[completed plan](../archive/themes.md) records the change.

This guide says which color, text style, size, icon and shared widget to use.
[UI architecture](ui.md) says where the code lives, and the
[interaction model](../specs/interaction-model.md) says how things behave.

## The rules

1. Use a [shared widget](#which-widget-to-use) if one fits. It brings the right look.
2. Pick a color by its purpose, never by how it looks.
3. Never write a raw color, text size, corner, icon size or animation time in a widget, or
   fade a color with opacity to get a new shade. A real exception needs an ignore comment
   that says why, such as `// ignore: theme_lints/raw_color, no theme exists when startup fails`.
4. Never check whether the theme is dark or light. If you seem to need to, a role is
   missing.
5. Follow the [state rules](#states) for anything clickable, and make every action work
   from the keyboard.
6. Give every icon-only button a tooltip. It also names the button for screen readers.
7. Check every theme, plus large text and a narrow window. The widget previews show them side by
   side.
8. Give a widget in `lib/ui/common` a preview.

## Colors

Read them from `BTheme.of(context).colors`. Their values live only in `lib/theme`. A theme sets
six main colors, and `BColors` calculates every other role that the theme does not set itself.
Drawings and text on the canvas use [canvas colors](#canvas-colors) instead.

| Role | Use it for |
| --- | --- |
| `canvas` | The canvas |
| `grid` | Canvas dots and lines |
| `surface` | The base of the Glass fill, and image placeholders. For blocks on the canvas use `Surface` |
| `raised` | The thumb of a switch that is on, color picker handles, the button that opens the custom color picker, the value bubble of a slider and drag previews. For panels use `Surface` |
| `inset` | Quotes, code fences and disabled filled buttons |
| `backdrop` | The dimming behind a dialog |
| `shadow` | The shadow of PDF pages, drag previews and color picker handles. The shadow of `Surface` is the same in every theme |
| `text` | Body text and menu rows |
| `strong` | Headings, titles and labels |
| `secondary` | Ordinary icons, hints, shortcuts and supporting text |
| `disabled` | Text, icons, arrows and thumbs of a disabled control |
| `divider` | Quiet lines, the edges of panels and fields, and the empty part of a slider |
| `control` | The see-through fill of outlined buttons and dropdowns |
| `controlHover` | That same fill while hovered, and the track of a switch that is off |
| `controlPressed` | That same fill while pressed |
| `field` | The inside of a text field |
| `accent` | Switches, sliders, progress bars, checkboxes, the text cursor, quote bars, the ring around selected canvas objects, arrow handles and guides, the pen and eraser cursors, and the lines and edges that show where a drag or drop lands |
| `indicator` | Current-item markers, the keyboard outline, the edge of a field being edited, and links |
| `action`, `onAction` | The filled main button and its label |
| `danger` | Errors, Delete in menus, and buttons that lead to a loss |
| `dangerFill`, `onDanger` | The filled button that confirms a loss, and its label |
| `hover` | The control under the mouse, unless it has a fill of its own |
| `pressed` | The control being pressed, unless it has a fill of its own |
| `current` | The open file, active tool, open section or chosen option |
| `currentHover` | That same item while hovered |
| `selection` | Selected text |
| `dropTarget` | Where a dragged item will land, and the selection box you drag |

- Use the four state colors for states only, even if another part happens to match.
- State colors and control fills can be see-through. Paint one once, straight over the background.
- The three `control` fills and `field` are always calculated. A theme cannot set them.
- There are no success, warning or info colors. Say it in words, with a `secondary` icon.
- `Surface` draws the Glass fill, blur, edge and shadow of panels and blocks. Do not read those colors yourself.
  The fill is `surface`, made see-through by the `glassOpacity` that every theme sets.
- **Card is solid Glass.** Text and code blocks set to Card, and PDFs, use `Surface` with
  `blurEnabled: false`. On an empty canvas they look the same as Glass. Over other content they hide it.
  Never give them their own fill, edge or shadow.
- Some colors never come from the theme: ones the user picks, images, PDF pages, logos, and
  pictures of color itself, such as the hue bar. Rule 3 says how to mark one.

## Canvas colors

The colors people draw and write with are saved in the canvas, not picked by a widget.

- A saved `CanvasColor` is a **preset** or an **exact** color. A preset saves only its name, and an
  exact color never changes. They are never equal, even if they look the same.
- **Default** always shows as `strong`. The other eight presets come from `canvasPalette` in
  `BColors`. A theme can set its own `CanvasPalette`. Without one it gets the shared dark or light
  one. Every preset must reach a contrast of 4.5 on `canvas`, because people write text with them.
- Get the color to paint with `color.resolve(colors)` from `canvas_colors.dart`, while building or
  painting. Never keep the result in a document, a setting or a gesture, or it stays behind when
  the theme changes. A painter that resolves colors compares `colors` in `shouldRepaint`.
- A shape label always goes through `shapeLabelColor`. It follows the outline, and turns black or
  white if the outline color is hard to read on the fill.
- For a new color setting on an object, use `CanvasColorControl`. It reports presets and exact
  colors apart.

## States

`lib/theme/control_style.dart` draws all of them. Material's buttons, icon buttons and menu rows
already use it through the app theme, so most code needs nothing. Never paint a state by hand.

| Function | Use it for |
| --- | --- |
| `controlStyle` | Anything with its own size. It takes `current` with a `marker`, `focused`, `danger`, `quiet` for supporting text, and `filled` for a control with a background at rest |
| `rowStyle` | A `TextButton` that is a row in a list, with the same options except `quiet` and `filled` |
| `filledStyle` with `danger: true` | The `FilledButton` that confirms a loss |

Change its sizes with `copyWith`. Never set a color there that a state should decide. The few exceptions
use the text color of another shared style, or mark the active tool's icon.

| State | Look |
| --- | --- |
| Rest | Outlined buttons and dropdowns have a `control` fill and no edge. Rows, icon buttons and text buttons have no background |
| Hover | `hover` background and `strong` text |
| Press | `pressed` background and `strong` text. No ripple, flash or change in size |
| Current | `current` background, `strong` text and a marker |
| Current and hovered | `currentHover`. The marker stays |
| Current and pressed | `pressed`. The marker stays |
| Keyboard focus | A 2 px `indicator` outline, 1 px inside the edge. The background does not change |
| Disabled | `disabled` for text, icons and arrows. Outlined buttons and dropdowns keep their fill. No hover or press |

- **Exceptions.** `danger` text stays `danger` in every state. Icons keep their color. Outlined
  buttons and dropdowns use `controlHover` and `controlPressed`. Filled buttons mix in 6% of their
  label color on hover and 12% on press, and use the label color for the keyboard outline. An active
  tool's icon uses `indicator`. Shortcuts in a menu stay `secondary`. The keyboard outline of a slider
  goes around its thumb.
- **The marker** is a 3 px bar at the front for lists you move through, a check at the end
  for lists you choose from, an 8 × 2 px line under a tool, and a ring around a color. The ring
  replaces the `current` background.
- **Hover, current and keyboard focus are separate.** They can be on three rows at once, so
  never use one to show another.
- **The keyboard outline is only for the keyboard and assistive tools.** A mouse click never
  shows it. It also marks the option that Enter will choose while you type in a searchable
  dropdown. In Find, that result is the current item instead. `lib/theme/keyboard_focus.dart`
  decides when it shows, because Flutter reports the same focus after a click or a hover. A widget
  that draws its own outline must ask it too.

## Text

Use a style from `BTheme.of(context).typo`. Change only its color, or underline a link.

| Style | Size | Use it for |
| --- | --- | --- |
| `caption` | 12, line 16 | Tooltips and short notes under a control |
| `body` | 13, line 18 | Messages, errors, menu rows, options and field text |
| `label` | 13, line 18, semibold | Dialog and panel titles, field labels, setting names and buttons |
| `heading` | 20, line 26, semibold | A page-sized heading. Rare |
| `code` | 14, line height 1.4 | Code |

Text written on the canvas uses the font and size the user chose instead. Code colors come from
`BTheme.of(context).syntaxTheme`. A theme names eight of them, and other code uses `text`. Each one
must reach a contrast of 4.5 on `inset`, `canvas` and Glass over the canvas.

## Sizes

In logical pixels. Heights are minimums, so controls can grow with large text.

| Kind | Values |
| --- | --- |
| Spacing, `BSpacing` | `tight` 4 inside a group, `related` 8 between related items, `panel` 12 for panel padding, `group` 16 between groups |
| Dialogs | `BSpacing.dialog` 24 at the top and sides, `BSpacing.group` 16 above and below the buttons |
| Corners, `BGeo` | `radiusSmall` 4 for list rows and tooltips, `radiusMedium` 8 for controls, menus and the roomier rows of Settings and Find, `radiusLarge` 10 for panels and dialogs |
| Heights, `BSizes` | `controlSmall` 32 for tree rows, small icon buttons, swatches, the color code field and the language dropdown of a code block. `controlLarge` 40 for the main toolbar and buttons that float on the canvas. `controlMedium` 36 for everything else |
| Icons, `BSizes` | `iconSmall` 16 in menus, fields, checks and arrows. `iconMedium` 18 for actions |
| Lines | 1 for edges, 2 for focus and selection |
| Motion, `BMotion` | `quick` 150 ms for small controls. `reveal` 260 ms in and `dismiss` 180 ms out for larger reveals |

- These are constants, the same in every theme, and `theme.dart` exports them all.
- A size that belongs to one component stays there as a named constant. Two equal numbers do
  not have to share a name.
- Clip what is inside a rounded edge, never the edge itself. Smoothing the same curve twice
  fades its corners.
- Themes switch instantly. Skip other motion when `MediaQuery.disableAnimationsOf(context)` is
  true. [Surface animations](../specs/surface-animations.md) says how dialogs and the
  floating media URL editor move.

## Icons

Use `LucideIcons`, except for Delete, which is always `BIcons.delete`. `flutter analyze` reports any
other icon. Logos and drawings are not icons.

## Which widget to use

The four buttons come from Material and get their look from the app theme, so do not pass
them colors, corners or text styles. The rest live in `lib/ui/common`.

| You need | Use |
| --- | --- |
| The background of a panel or menu, or of a Glass, Card or PDF block | `Surface` |
| A dialog | `showScaleDialog` with `SurfaceDialog`. Never Flutter's `showDialog` |
| A yes or no question | `showConfirmation`. Pass `danger: true` if yes loses something |
| A form or other content with buttons below it | `showScaleDialog` with `SurfaceConfirmationDialog` |
| The title of a panel, with its buttons | `PanelHeader` |
| The main action in a group | `FilledButton`. One per group |
| Another action of equal weight | `OutlinedButton` |
| Cancel or a small utility action | `TextButton` |
| An icon action | `IconButton`, or `SurfaceIconButton` if it needs its own background |
| An on/off setting | `LabeledSwitch` |
| One choice from a list | `Select`, or `SearchableSelect` if the list is long |
| A number in steps | `DiscreteSlider` |
| The color of a canvas object | `CanvasColorControl`, with a key of its own so the page remembers whether its picker is open |
| Any other color | `ColorControl` |
| A right-click or command menu | `ContextMenu` |
| Rows in a tree, with dragging | `TreeDropRow`. Its `style` and `indentOf` set the look and the 16 px indent |
| Arrow keys in a list whose search field keeps focus | `revealRow` |
| An error or note inside a panel | `InlineStatus` |
| News or a problem from the workspace or canvas | `NotificationController` |

These are for the canvas. They live in `lib/canvas/widgets`, and the last one in `lib/canvas/view`:

| You need | Use |
| --- | --- |
| A named option in a tool panel | `ToolSetting` |
| The background of a text or code block | `BackgroundSetting` |
| The width of a line | `StrokeWidthControl` |
| Arrange or Lock beside one object or a group | `ArrangeButton` and `LockButton` |

If nothing fits, build the widget with its feature. Move it to `lib/ui/common` once a second
place needs it.

**Buttons.** Order them from quiet to strong, at the trailing edge, 8 px apart. Name each one
after what it does: **Delete**, not **OK**. Delete beside a canvas object is an ordinary icon
button, because undo brings the object back.

**Dialogs.** `showScaleDialog` dims the canvas with `backdrop`. Explorer and Find pass
`dimmed: false`. A confirmation opens with focus on the dialog itself, so Enter does nothing
until the user picks a button. A form opens in its first field, so pass `focusesContent: true`.

**Fields.** Form and search fields get their box from the app theme: `field` inside, a 1 px
`divider` edge, `radiusMedium` corners and 12 px at the sides. The edge becomes `secondary` on hover,
2 px `indicator` while editing and `danger` on an error. A form field has its label 4 px above. A
search field has a hint, which names it for screen readers only while it is empty, so add a
`Semantics` label for when it has text. Fields typed directly on the canvas, including titles, and
renames in a list have no box: set `border: InputBorder.none` and `filled: false`.

**Errors.** Show an error in the panel it belongs to with `InlineStatus`, right below what caused it. Use a notification for anything that happens on the canvas itself.

## Contrast

Aim for at least 4.5 for text, and 3 for icons, markers, switch thumbs, sliders, the edge
of a field being edited and the keyboard outline. The fill of a button and the edge of a field at
rest are faint on purpose, so the label or hint must be easy to read.
Measure against what is really behind them, including a state color. This applies to the
canvas, cards, and Glass over the plain canvas. Glass over a bright or dark image can fall below
it, which the owner accepts.

## Adding a role

Add one only if no existing role means the same thing and it could need to look different
from the others. Name it by purpose: `dropTarget`, not `lightBlue`. Add the role to `BColors`,
calculated from the theme's main colors, so existing themes keep working. Give it an optional
override in `ThemeDefinition` only if themes should be able to set it. Then show it in the theme
preview and add it here.

## Adding a theme

People see one flat list of named themes. A light and a dark version are two themes.

1. Define a `ThemeDefinition` in `lib/theme`, in the file of its family or a new one. Set the
   `brightness`, the six main colors, `glassOpacity`, `syntax` and (if it differs from the default
   dark mark) `logoAsset`. `glassOpacity` goes from 0 to 1.
   Lower lets more show through, but makes icons harder to see over pictures. At 1 panels are solid
   and skip the blur. The `id` is saved on people's devices, so it never changes. The `name` is what
   Settings shows, and it can.
2. Add it to `themes` in `lib/theme/themes.dart`. Settings, the previews and the contrast test read
   that list. Name it under Appearance in the
   [interaction model](../specs/interaction-model.md#appearance) too.
3. Add its brightness, `canvas`, `secondary`, `--logo-tile` and `--logo-stroke` (matching its
   `logoAsset`) to the styles at the top of `web/index.html`, in a rule like the one for
   `starless-light`. The page needs them before Dart loads.
4. Run `flutter test test/theme`. It names each color pair that is hard to read, and fails if step 3
   is missing or differs.
5. Run `make preview` and look at **Theme** and **Controls** in your theme. Add an override only
   where a calculated color looks wrong. `action` defaults to `accent`. Override it only if the
   accent does not work as a button, and keep it easy to tell apart from `dangerFill`.
6. Choose it in the app and look at a canvas with text, code, shapes and an image, an open dialog and
   a menu. Reload to see the loading page.

If a widget looks wrong, fix its role or the shared widget, never the widget for one theme. To make
another theme the default, change `defaultTheme`, the plain `:root` rule in `web/index.html`, both
colors in `web/manifest.json` and the window color in `linux/runner/my_application.cc`. The same
tests check them. Give the old default its own rule in `web/index.html`, and update the tests that
name the default.
