# Theme guide

Status: rules approved by the owner on 30 December 2026. The code is catching up
through the [themes plan](../plans/themes.md).

This guide says which color, text style, size, icon and shared widget to use.
[UI architecture](ui.md) says where the code lives, and the
[interaction model](../specs/interaction-model.md) says how things behave.

## The rules

1. Use a [shared widget](#which-widget-to-use) if one fits. It brings the right look.
2. Pick a color by its purpose, never by how it looks.
3. Never write a raw color, text size, corner, icon size or animation time in a widget, or
   fade a color with opacity to get a new shade.
4. Never check whether the theme is dark or light. If you seem to need to, a role is
   missing.
5. Follow the [state rules](#states) for anything clickable, and make every action work
   from the keyboard.
6. Give every icon-only button a tooltip. It also names the button for screen readers.
7. Check Dark and Light, with Glass and Solid, plus large text and a narrow window. Use the
   widget previews, because the app only offers Dark with Glass for now.
8. Give a widget in `lib/ui/common` a preview.

**While the plan is in progress**, the first column of each table is the lasting name and
**Code today** is what to type now. A dash means there is nothing to use yet, so leave it to
the plan. Do not add the new name yourself or restyle old controls next to your change.
Each stage updates this guide.

## Colors

Read them from `BTheme.of(context).colors`. Their values live only in `lib/theme`.

| Role | Use it for | Code today |
| --- | --- | --- |
| `canvas` | The canvas | `canvasBackground` |
| `grid` | Canvas dots and lines | `canvasGrid` |
| `surface` | Blocks, fields and dropdown buttons | `surface` |
| `raised` | Slider and switch thumbs, and drag previews. For panels use `Surface` | `surfaceRaised` |
| `inset` | Quotes, code fences and idle tracks | `surfaceSubtle`, or `surfacePressed` for tracks |
| `backdrop` | The dimming behind a dialog | `scrim` |
| `text` | Body text and menu rows | `textPrimary` |
| `strong` | Headings, titles and labels | `textHeading` |
| `secondary` | Ordinary icons, hints, shortcuts and supporting text | `textSecondary`, or `textMuted` for hints |
| `disabled` | Text, icons and arrows of a disabled control | `textMuted` |
| `divider` | Quiet lines and panel edges. Never the only edge of a control | `borderSubtle` |
| `controlBorder` | Edges of fields, dropdowns and outlined buttons | `borderSubtle` |
| `accent` | Switches, sliders, the text cursor and the ring around selected canvas objects | `accent` |
| `indicator` | Current-item markers, the keyboard outline, the edge of a field being edited, and links | `focusRing`, or `accent` for links and row markers |
| `action`, `onAction` | The filled main button and its label | `FilledButton` sets it |
| `danger` | Errors, Delete in menus, and buttons that lead to a loss | `destructive` |
| `dangerFill`, `onDanger` | The filled button that confirms a loss, and its label | — |
| `hover` | The control under the mouse | `surfaceHover` |
| `pressed` | The control being pressed | `surfacePressed` |
| `current` | The open file, active tool, open section or chosen option | `accentSoft` |
| `currentHover` | That same item while hovered | `accentSubtle` |
| `selection` | Selected text | `accentSubtle` |
| `dropTarget` | Where a dragged item will land, and the selection box you drag | `accentSoft` |

- Use the four state colors for states only, even if another part happens to match.
- There are no success, warning or info colors. Say it in words, with a `secondary` icon.
- `Surface` handles Glass, panel edges and shadows. Do not read those colors yourself.
- Some colors never come from the theme: ones the user picks, images, PDF pages, logos, and
  pictures of color itself, such as the hue bar. Add a comment that says why.

## States

This is the target, and stage 3 builds it into the shared widgets. Until then, use those
widgets as they are and do not build these states by hand.

| State | Look |
| --- | --- |
| Rest | No background, unless the control has its own, such as a field or filled button |
| Hover | `hover` background and `strong` text |
| Press | `pressed` background and `strong` text. No ripple, flash or change in size |
| Current | `current` background, `strong` text and a marker |
| Current and hovered | `currentHover`. The marker stays |
| Current and pressed | `pressed`. The marker stays |
| Keyboard focus | A 2 px `indicator` outline inside the edge. The background does not change |
| Disabled | `disabled` for text, icons and arrows. No hover or press |

- **Exceptions.** `danger` text stays `danger` in every state. Icons keep their color. Filled
  buttons mix in 6% of their label color on hover and 12% on press, and use the label color
  for the keyboard outline.
- **The marker** is a 3 px bar at the front for lists you move through, a check at the end
  for lists you choose from, an 8 × 2 px line under a tool, and a ring around a color.
- **Hover, current and keyboard focus are separate.** They can be on three rows at once, so
  never use one to show another.
- **The keyboard outline is only for the keyboard and assistive tools.** A mouse click never
  shows it. It also marks the option that Enter will choose while you type in a searchable
  dropdown. In Find, that result is the current item instead.

## Text

Use a style from `BTheme.of(context).typo`. Change only its color, or underline a link.

| Style | Size | Use it for | Code today |
| --- | --- | --- | --- |
| `caption` | 12, line 16 | Tooltips and short notes under a control | `Theme.of(context).textTheme.bodySmall` |
| `body` | 13, line 18 | Messages, errors, menu rows, options and field text | `body` |
| `label` | 13, line 18, semibold | Dialog and panel titles, field labels, setting names and buttons | `label`, or `title` for titles. Buttons set their own |
| `heading` | 20, line 26, semibold | A page-sized heading. Rare | `heading` |
| `code` | 14, line height 1.4 | Code | `code` |

Text written on the canvas uses the font and size the user chose instead.

## Sizes

In logical pixels. Heights are minimums, so controls can grow with large text.

| Kind | Values |
| --- | --- |
| Spacing | 4 inside a group, 8 between related items, 12 for panel padding, 16 between groups |
| Dialogs | 24 at the top and sides, 16 above and below the buttons |
| Corners | `radiusSmall` 4 for list highlights and tooltips, `radiusMedium` 8 for controls and menus, `radiusLarge` 10 for panels and dialogs |
| Heights | 32 for tree rows, small icon buttons, swatches and the color code field. 40 for the main toolbar and buttons that float on the canvas. 36 for everything else |
| Icons | 16 in menus, fields, checks and arrows. 18 for actions |
| Lines | 1 for edges, 2 for focus and selection |
| Motion | 150 ms for small controls. 260 ms in and 180 ms out for larger reveals |

- Corners come from `BTheme.of(context).geo`. `BSizes` has the 18 px icon and the 32 and
  40 px buttons. The other values have no name yet, so write them as named constants in your
  widget for now.
- A size that belongs to one component stays there as a named constant. Two equal numbers do
  not have to share a name.
- Themes switch instantly. Skip other motion when `MediaQuery.disableAnimationsOf(context)` is
  true. Glass and Solid move the same way, as
  [surface animations](../specs/surface-animations.md) requires.

## Icons

Use Lucide, except for Delete, which is always `Icons.delete_outline`. Some older code still
uses other icons. Leave it to stage 4 and do not copy it. Logos and drawings are not icons.

## Which widget to use

The four buttons come from Material and get their look from the app theme, so do not pass
them colors, corners or text styles. The rest live in `lib/ui/common`.

| You need | Use |
| --- | --- |
| A panel or menu background | `Surface` |
| A dialog | `showScaleDialog` with `SurfaceDialog`. Never Flutter's `showDialog` |
| A yes or no question | `showScaleDialog` with `SurfaceConfirmationDialog` |
| The main action in a group | `FilledButton`. One per group |
| Another action of equal weight | `OutlinedButton` |
| Cancel or a small utility action | `TextButton` |
| An icon action | `IconButton`, or `SurfaceIconButton` if it needs its own background |
| An on/off setting | `LabeledSwitch` |
| One choice from a list | `Select`, or `SearchableSelect` if the list is long |
| A number in steps | `DiscreteSlider` |
| A color | `ColorControl` |
| A right-click or command menu | `ContextMenu` |
| Reordering rows in a tree | `TreeDropRow` |
| News or a problem from the workspace or canvas | `NotificationController` |

If nothing fits, build the widget with its feature. Move it to `lib/ui/common` once a second
place needs it.

**Buttons.** Order them from quiet to strong, at the trailing edge, 8 px apart. Name each one
after what it does: **Delete**, not **OK**. Delete beside a canvas object is an ordinary icon
button, because undo brings the object back.

**Dialogs.** Dim the canvas with `barrierColor: BTheme.of(context).colors.scrim`. Explorer and
Find do not dim it. A confirmation opens with focus on the dialog itself, so Enter does nothing
until the user picks a button. A form opens in its first field.

**Fields.** Form and search fields have a box: `surface` inside, a 1 px `controlBorder` edge
that becomes 2 px `indicator` while editing, `radiusMedium` corners and 12 px at the sides. A
form field has its label 4 px above. A search field has a hint, and a name for screen readers.
Fields typed directly on the canvas, including titles, and renames in a list have no box.

**Errors.** Show an error in the panel it belongs to, as `body` text in `danger`, 8 px below what
caused it. Use a notification for anything that happens on the canvas itself.

## Contrast

Aim for at least 4.5 for text, and 3 for icons, markers, field edges and the keyboard outline.
Measure against what is really behind them, including a state color. This applies to the
canvas, cards, and Glass over the plain canvas. Glass over a bright or dark image can fall below
it, which the owner accepts.

## Adding a role

Add one only if no existing role means the same thing and a theme author could want to set it
apart. Name it by purpose: `dropTarget`, not `lightBlue`. Add it in `lib/theme` with a default
calculated from the theme's main colors, so existing themes keep working. Then show it in the
theme preview and add it here.

Stage 6 of the plan adds the steps for a new theme.
