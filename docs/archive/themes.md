# Consistent UI and multiple themes

Status: complete, 2026-12-30. Branch: `t3/audit-theme-consistency-extensibility`,
from `main` at `a5fb5e5`. The [theme guide](../arch/theme.md) is the contract from
here on; this plan records how the code got there.

## Scope

Make the UI coherent, style each kind of control in one place, and support many
themes. Theme files that users write as JSON are not planned for now.

The [approved design](../research/theme-review.html) shows every item before and after.
Open the file in a browser. If it and this plan differ, follow this plan.

This plan does not override accepted specifications. Each stage lists the ones to
change.

## Starting point

Checked against `a5fb5e5`. Rebase and check again before each stage.

- `BTheme` already holds colors, text styles and corners, and almost every widget
  reads it. Material's own dialog, menu, field and switch themes are mostly unset, so
  widgets restyle them one by one.
- Few raw colors are left outside `lib/theme`, mostly in the color picker. About 20
  icon sizes and 20 durations are typed directly into widgets.
- Users only get Dark with Glass. `themeSelection` and `surfaceStyleSelection` in
  `feature_flags.dart` stayed off until stage 6.
- Every selected canvas object already has one shared ring. Leave it alone.
- Canvas files are version 14 and store every color in one format.

## Decisions

Settled by the owner after reviewing before and after examples:

- Theme switching is instant, with no fade.
- All form and search fields are boxed. Inline canvas editing stays borderless.
- Every dimmed dialog uses the theme's backdrop. Explorer and Find stay clear.
- In Dark, every current item uses Explorer's `#252F3B`. Hovering any other row
  uses today's `#30363F`.
- Glass keeps today's tint: `surface` at 60% in Dark and 48% in Light. Small
  text over bright or dark images stays hard to read, which the owner accepts.
  Contrast targets apply to the canvas, cards and Glass over the plain canvas.
- Delete uses the Material trash icon that blocks have today
  (`Icons.delete_outline`), in every place. All other icons use Lucide.
- No legacy support anywhere. When something is replaced, delete the old version in the same
  stage: no aliases for old color names, no reading of old theme settings, and no old format
  code. An old saved theme setting simply falls back to the default.
- Older canvases get no support: no conversion and no fallback in the app. The example
  files in the repository are converted once, ad hoc, and the script is never committed.
- The theme picker goes in Settings, in the Appearance section.
- JSON themes are out of the plan.
- In Dark, a current item brightens to `#303D4D` when hovered. The active tool and
  the chosen dropdown option use the same `#252F3B` as Settings, Explorer and Find.
- The line under the active tool is 8 × 2 px. The Delete icon is 18 px on blocks and
  16 px in menus. Settings shows both choices, Theme before Surface style.

## Design rules

**States.** One rule for rows, menus, dropdowns, tools, swatches and buttons.

| State | Look |
| --- | --- |
| Hover | `accent` over the background, 16% in dark themes and 10% in light ones |
| Press | The same, at 24% and 16% |
| Current | The hover color by default, plus a marker that always stays |
| Current and hovered | One step stronger. The press color by default |
| Current and pressed | The press color |
| Keyboard focus | 2 px outline, shown for keyboard and assistive use only. On a filled button it uses the button's label color, because the marker color is nearly invisible there |
| Disabled | 60% `text`, no hover or press |

Text on a hovered, pressed or current row uses strong text, including shortcuts.
`secondary` is too faint there.

A theme can set these four colors itself for Glass. Starless Dark does, with
colors the app already uses: hover `#30363F`, press `#38414C`, current `#252F3B`
(Explorer's open file today) and current while hovered `#303D4D` (Find's current
result today). The owner asked to keep the hover color and Explorer's color. Solid
always uses the mix, because these colors are nearly invisible on its lighter
panels. Do not mix from `text`: it turns the rows gray.

Current-item markers: a leading bar for Settings, Explorer and Find rows, a
check for dropdown options, an 8 × 2 px line for tools, and a ring for color
swatches.

**Buttons.** 36 px high, radius 8. One filled primary per group, outlined
secondary, quiet for Cancel and utilities, and filled danger only for the last
step that confirms a loss. A confirmation opens with focus on the dialog, so
Enter does nothing until the user picks a button.

**Fixed for every theme.** Fonts, text sizes, spacing (4, 8, 12, 16, 24), radii
(4, 8, 10), control heights (32, 36, 40), icons (16, 18), motion, Glass blur and
tint strength, and all state behavior.

**Set by a theme.** Eight colors: `canvas`, `surface`, `text`, `secondary`,
`controlBorder`, `accent`, `action` and `danger`. Everything else is calculated
and can be overridden. A theme can also set its syntax and canvas palettes.

## Values

These are starting values. Once a stage lands, the code is the source.

**Theme colors**

| Input | Starless Dark | Starless Light |
| --- | --- | --- |
| `canvas` | `#16191E` | `#FBF9F7` |
| `surface` | `#252930` | `#FFFFFF` |
| `text` | `#B8B8B8` | `#201C1A` |
| `secondary` | `#A3A3A3` | `#655A53` |
| `controlBorder` | `#85898E` | `#827974` |
| `accent` | `#879DB8` | `#914534` |
| `action` | `#879DB8` | `#385875` |
| `danger` | `#F0B5B5` | `#91163B` |

**Calculated roles.** A theme can override each one. The rules for calculating:

- A theme says whether it is dark or light. That picks the default strengths, palettes,
  backdrop and Glass values. Widgets never read it.
- Blend each sRGB channel separately and round to a whole number.
- Draw a state once, as `accent` at the given strength over whatever is behind it. Do not
  mix it in advance, or it looks wrong on Glass.
- Choose the text for each filled button last, after any override, from its final fill.

| Role | Default | Starless Dark | Starless Light |
| --- | --- | --- | --- |
| Raised | `surface` with 4% `text` | `#2B3038` | `#FFFEFD` |
| Inset: quotes, code fences, idle tracks | `surface` with 50% `canvas` | `#1E2229` | `#F7F3F0` |
| Divider | `surface` with 16% `text` | `#393E46` | `#EAE3DE` |
| Grid | `canvas` with 12% `text` | `#262B32` | `#DED7D2` |
| Strong text | `text` | `#D0D0D0` | default |
| Marker, focus and links | `accent` | `#A3B5C9` | default |
| Filled danger button | `danger` | `#D09A9A` | default |
| Text on a filled button | black or white, whichever reads better | `#16191E` | default |
| Backdrop | black at 128/255 in dark themes, `text` at 82/255 in light ones | default | default |
| Glass tint | `surface` at 153/255 in dark themes, 122/255 in light ones | default | default |
| Glass edge | strong text at 41/255 in dark themes, white at 184/255 in light ones | default | default |
| Shadow | black at 128/255 in dark themes, 31/255 in light ones | default | `#302A27` at 31/255 |
| Drop target: dropping, marquee and guides | `accent` at the hover strength | default | default |
| Text selection | 22% `accent` | default | default |

The starting Dark values above differ a little from the defaults on purpose, to keep
today's look.

Other colors in use today: the resize handle becomes `secondary`. Hints, line numbers and
other muted text become `secondary`, and only disabled controls use the disabled color. The
Glass halo, elevations and compact button density stay fixed for every theme. The unused
`display` text style goes, and `title` merges into `label` because they are identical. One
function fills Material's own color scheme from these roles.

Filled buttons mix in 6% of their label color on hover and 12% on press. Aim for a
contrast of 4.5 for text and 3 for markers, field edges and focus.

**Canvas colors**

| Name | Dark | Light |
| --- | --- | --- |
| Default | `#D0D0D0` | `#201C1A` |
| Gray | `#B5ABA3` | `#615851` |
| Red | `#FF9088` | `#A52832` |
| Orange | `#FFA75E` | `#974400` |
| Yellow | `#F4D564` | `#715600` |
| Green | `#80C580` | `#286332` |
| Blue | `#80AFFF` | `#2853A0` |
| Purple | `#BEA4FF` | `#643BA4` |
| Pink | `#F590CA` | `#993366` |

A preset follows the viewer's theme. A custom color stays exact, even when it equals a
preset.

A shape label uses the outline color. When the shape has a fill, work out the color people
see: the fill over the canvas color, then the label over that. Below 4.5, use black or white
instead, whichever reads better. A label color the user picked always wins. **Use outline
color** still restores the link, even when the label then shows as black or white. The
editor, the preview and the picker share this rule. Objects behind the shape are ignored.

**Syntax colors.** Eight named colors plus base text, tuned for both themes. Keep today's
bold and italics. Light comments are too faint today, at 2.6. Dark comments pass at 5.1, so
tuning them is about looks.

**Sizes**

| Kind | Values |
| --- | --- |
| Text | Caption and tooltip 12/16. Body and menu rows 13/18. Labels, buttons and titles 13/18 semibold. Heading 20/26 semibold. Code 14/1.4 |
| Heights | 32 for tree rows, small icon buttons, swatches and the color code field. 36 for menus, options, fields and buttons. 40 for the main toolbar and the buttons beside an object |
| Fields | Radius 8, 12 px side padding, label 4 px above. 1 px `controlBorder` at rest, 2 px focus edge |
| Dialogs | Title 13/18 semibold. 24 px top and sides, 16 px before and below the actions, 8 px between buttons |
| Lists | 16 px indent per level, arrow in front, hover across the full row |
| Motion | 150 ms for small controls. 260 ms in and 180 ms out for larger reveals. Themes switch instantly |

Values are in logical pixels and grow with text scaling.

## Tokens and the theme guide

The owner wants one guide that any future contributor or agent can follow, backed
by tokens in code, so no widget types its own color or size.

**Tokens in `lib/theme`.** Three layers, and widgets use only the last two:

1. **Theme inputs.** The eight colors and any overrides. Only a theme file sets them.
2. **Roles.** Names for a purpose, such as `hover`, `current` or `danger`, read
   from `BTheme`. Every theme supplies or calculates them. The
   [theme guide](../arch/theme.md) lists every role and today's name for it.
3. **Fixed scales.** Text styles, spacing, corners, control heights, icon sizes and
   motion. They are the same in every theme.

Shared widgets and Material component themes apply the roles, so most features never
pick one. A measurement that belongs to one component stays there with a named
constant. Two equal numbers do not need to share a token.

**Guide at `docs/arch/theme.md`.** The [theme guide](../arch/theme.md) comes first, so
the work follows it. It covers how to pick a color role, a text style, a size, an icon and
a shared widget, the state rules, and how to add a role. It gives the lasting name of each
role beside the one to type today. Color values stay in code only, so the two cannot drift
apart.

**Lint rules in `flutter analyze`.** Check only styling in the app's own widgets. Report:

- raw colors, and a role faded with a fixed opacity
- fixed numbers for a text size, a corner radius or an icon size
- a fixed duration passed to an animation
- icons from outside the approved set

Leave out `lib/theme`, saved document values, tests, generated code, timers, network limits
and values that change during an animation. Media card text, 48 px header bars and document
text keep their own sizes as named constants. Spacing gets guidance but no rule, because
much of it is local layout. A real exception, such as the hue bar in the color picker, needs
an ignore comment with its reason. Test each rule with one line it must report and one it
must allow. CI does not run `flutter analyze` today, so add that too.

Build the rules as a Dart analyzer plugin inside the repository. A trial with Flutter
3.50.3 reported `Color(0x…)` and `Colors.red`, allowed `Colors.transparent`, accepted
an ignore comment with a reason, and made the command fail. The plugin loaded from a
relative path. Its analyzer dependency has to move with Flutter upgrades.

## How the work runs

- Use this branch and commit each finished stage to it. The owner reviews the result
  before anything is merged to main.
- Rebase on main before each stage and check that its findings still hold.
- Before stage 2, capture the main screens in Dark with Glass, and compare them after
  it. That stage must not change how the app looks.
- Before closing a stage, compare the app with that stage's items in the
  [approved design](../research/theme-review.html), including its small changes.
- Follow the theme guide while building. Each stage updates the names it changes.
  If a rule does not work in practice, change the guide in the same commit. Move other
  lasting rules out of this plan as they land, then archive it.

## Checklist

### Before stage 1

- [x] Write the [theme guide](../arch/theme.md) and link it from the agent instructions.

### 1. Quick fixes (Small ↓)

Items 1–3 in the approved design.

- [x] Make Arrange and Delete ordinary icon buttons. Main already did this in
  `element_transform_controls.dart`.
- [x] Remove the extra hover overlay from dropdown options in `select.dart`.
- [x] Set both colors in `web/manifest.json` to the default canvas color, and
  pass the active canvas color to `MaterialApp`.

Done when a hovered option is painted once and the installed app and browser bar use the
canvas color.

The interrupted-press bug on the Arrange, Lock and Delete buttons stays a separate
[backlog](../backlog.md) entry.

### 2. Theme foundation (Large)

Item 4 in the approved design.

- [x] Move the `ThemeData` mapping out of `starless.dart` into one shared
  function. Starless keeps only its values.
- [x] Switch themes with no animation. Remove the second `Theme` and the `lerp` code in
  the color, text and geometry classes. Flutter still requires one short `lerp` on `BTheme`.
- [x] Add the eight inputs, calculated roles and named syntax colors. Remove
  the light/dark branches and unused tokens. Where a new value would change today's look,
  such as the danger color, text selection, line heights and backdrop, keep the old one
  until stage 3.
- [x] Add the fixed scales. Rename or remove tokens that do not match a role.
- [x] Replace today's names in the guide with the new ones.
- [x] Add the lint plugin with the color rules, move the remaining raw colors to roles,
  and run `flutter analyze` in CI.
- [x] Extend the theme preview to every role and scale, in Dark and Light, with Glass and
  Solid.
- [x] Add one test that checks the contrast of real text, marker and focus pairs in every
  built-in theme.
- [x] Try a very different palette internally and correct the calculated roles
  before relying on them.

Done when Dark looks the same as before, the trial palette needs no widget changes, and a
raw color in a widget fails CI. The theme setting stays switched off.

### 3. Consistent controls (Large ↓)

Items 5–11 in the approved design.

- [x] Switch to the new danger color, text selection, line heights and backdrop.
- [x] Apply the state rules, removing each local override in the same change.
- [x] Decide in one place when the keyboard outline shows. Flutter treats a mouse click as
  focus on desktop, and dropdown options take focus on hover, so its focused state alone is
  not enough.
- [x] Style buttons, menus, dropdowns, switches, sliders and swatches once.
- [x] Move sizes, corners, text and motion to the scales, then turn on those lint rules.
- [x] Update the state rules and shared controls in the guide to match the code.
- [x] Line up the switch label in tool panels with the other labels.
- [x] Use the drawn row height for keyboard scrolling in dropdowns and Find, so large text
  and new sizes stay in step.
- [x] Box the form and search fields, and use one backdrop.
- [x] Update the backdrop rule in
  [surface animations](../specs/surface-animations.md).

Done when Dark and Light, each in Glass and Solid, pass a check of hover, press, current,
keyboard focus and disabled in the preview, and controls hold up with large text and in a
narrow window.

### 4. Shared widgets (Medium ↓)

Items 12–15 in the approved design.

- [x] Share the action dialog layout, confirmation helper, inline status and
  tool setting row. Show errors in `danger` inside the panel they belong to,
  including Explorer and GitHub settings.
- [x] Share the icon button used beside one object and in the group popup.
- [x] Give Explorer and Outline the same rows and headers: arrow in front, 16 px indent,
  hover across the full row, and an **Explorer** heading. Keep their behavior separate.
- [x] Use Lucide icons throughout, except for Delete. Point every Delete button
  and menu entry at one shared icon, including the canvas and Explorer menus.
- [x] Turn on the icon lint rule, and list the shared widgets in the guide.
- [x] Size the Arrange menu to its longest full row, including the icon and shortcut, and
  place it using that width. Use regular weight for Auto.

Reuse `SurfaceConfirmationDialog` for the GitHub commit dialog, and keep its checks and
focus in the message field. The GitHub import steps stay separate.

Done when focus, Enter, tree navigation, menu placement and closing still work as the
interaction model says.

### 5. Canvas colors (Large)

Items 16 and 17 in the approved design.

- [x] Update the Appearance, Text and Shape rules in the
  [interaction model](../specs/interaction-model.md) and the
  [frames](../specs/frames.md) spec first.
- [x] Add one color value to the document: either a preset name or an exact color. Two
  values are equal only when both the kind and the color match. Reject unknown names.
  Text, shape outline, fill and label, pen, arrow and frame use it. Keep today's meaning of
  an empty Text color, no fill and an automatic label.
- [x] Keep the preset names with the document and their colors with the theme. The picker
  reports a preset or a custom color without importing the document, as
  [ownership](../arch/ownership.md) requires.
- [x] Raise the canvas and clipboard format versions, and reject older data as today. A
  failed load must write nothing, and an import must not replace a local canvas with a file
  it skipped.
- [x] Update the demo canvas and the example in `docs/examples`, and check that both open.
  Commit only the updated files.
- [x] Update the picker, defaults, clipboard, sharing and frame previews.
- [x] Choose a readable label color automatically when a fill needs it.
- [x] Preview transparent colors over the canvas color instead of white.
- [x] Tune the canvas and syntax palettes for Dark and Light, and review them
  by eye.

**Warning: one old canvas stops the whole library from opening.** The app reads every canvas,
and the copy of each one last committed to GitHub, before it opens. After this stage an
existing library will not open at all, and older exports and GitHub copies will not import.
The owner's own canvases are handled separately, outside this plan.

**Never commit conversion code.** Convert old canvases ad hoc with a throwaway script, check
that the result opens, then delete the script. No converter, migration or helper goes in the
app, the tools or the tests.

A GitHub commit still replaces the file at its path without reading it, as
[ADR 0005](../adr/0005-folder-based-canvas-transfers.md) says. That includes an old canvas.

Done when the checks for this stage under Verification pass.

### 6. Multiple themes (Medium)

Item 18 in the approved design.

- [x] Replace the light/dark setting with a flat list of named themes and
  stable ids. An unknown id falls back to the default.
- [x] Show the theme list in the existing Appearance section of Settings.
- [x] Update an open Settings dialog, its backdrop, the canvas and the browser bar together
  when the theme changes. Today the backdrop keeps the color it opened with.
- [x] Make the web loader follow the saved theme from its first frame. Fall back to the
  default when storage is blocked, the id is unknown or the setting is off.
- [x] Add "how to add a theme" to the guide, and follow it for the second theme.
- [x] Ship the second theme and check it in Glass and Solid. Then turn on both
  `themeSelection` and `surfaceStyleSelection`. New users still start in Dark with Glass.

Done when switching, restarting, shared canvases and the installed app all show the right
theme.

## Verification

Test behavior, not color values. Extend existing tests where they already cover the area.

- **Controls:** the keyboard outline appears for the keyboard and not after a mouse click or
  hover. Enter does nothing on a newly opened confirmation. Choosing a color while typing
  keeps the editor open. Arrange still ends typing, as the interaction model says.
- **Canvas colors:** choose a preset, then enter its exact color as a custom one. Undo, redo,
  copy, ZIP export and reopening all keep the two apart, and only the preset changes with the
  theme. Switching themes adds no undo step and saves nothing.
- **Old data:** an old canvas, an old committed copy and an old clipboard are rejected with
  nothing written, on the web and on Linux. Importing an old file beside a good one keeps the
  local canvas and imports the good one. Both example files open.
- **Labels:** one see-through fill, and one label color the user picked.
- **Themes:** an unknown id falls back, and a theme change reaches an open Settings dialog.

For each stage, run focused tests, `flutter analyze`, `make build` for the web and
`flutter build linux --debug`. Run `make test-js` after changing the loader.

Still to check in the running app: GitHub import and commit, Linux publishing
settings, touch, large text, Glass over detailed images, and the installed app.

## Not in this plan

- JSON themes (Large, item 19 in the approved design). The eight named colors
  leave room for them later.
- Merging the two trees or the two dropdown types, a shared block surface, and
  gesture refactors.
- Document fonts, images and PDF pages, which themes never change.
- Wording, loading indicators and resize timing.
- The web loader staying on "Loading ..." when startup fails. This is a
  separate bug in `main.dart`.
