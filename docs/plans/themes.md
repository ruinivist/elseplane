# Consistent UI and multiple themes

Status: the owner approved every item on 30 December 2026. Nothing is
implemented yet, and work starts only when the owner says so.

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
  `feature_flags.dart` stay off until stage 6.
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
- Older canvases get no support: no conversion and no fallback. The example
  files in the repository are updated once, by hand.
- The theme picker goes in Settings, in the Appearance section.
- JSON themes are out of the plan.
- In Dark, a current item brightens to `#303D4D` when hovered. The active tool and
  the chosen dropdown option use the same `#252F3B` as Settings, Explorer and Find.
- The line under the active tool is 8 × 2 px. The Delete icon is 18 px on blocks and
  16 px in menus. In Settings, Theme comes before Surface style.

## Design rules

**States.** One rule for rows, menus, dropdowns, tools, swatches and buttons.

| State | Look |
| --- | --- |
| Hover | `accent` over the background, 16% in dark themes and 10% in light ones |
| Press | The same, at 24% and 16% |
| Current | The hover color by default, plus a marker that always stays |
| Current, hovered or pressed | One step stronger. The press color by default |
| Keyboard focus | 2 px outline, shown for keyboard and assistive use only |
| Disabled | 60% `text`, no hover or press |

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

**Calculated roles.** Mix with ordinary sRGB blending. A theme can override each one.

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
| Backdrop | set by each theme | black at 128/255 | `#201C1A` at 82/255 |
| Text selection | 22% `accent` | default | default |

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
preset. A shape label uses the outline color. On a fill where that contrast is below
4.5, it uses black or white instead. A label color the user picked always wins.

**Syntax colors.** Eight named colors plus base text, tuned for both themes. Comments
are too faint today in both.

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
2. **Roles.** Names for a purpose, such as `rowHover`, `rowCurrent` or `danger`, read
   from `BTheme`. Every theme supplies or calculates them.
3. **Fixed scales.** Text styles, spacing, corners, control heights, icon sizes and
   motion. They are the same in every theme.

Shared widgets and Material component themes apply the roles, so most features never
pick one. A measurement that belongs to one component stays there with a named
constant. Two equal numbers do not need to share a token.

**Guide at `docs/arch/theme.md`.** It covers how to pick a color role, a text style,
a size and an icon, the state rules, which shared widget to use for each job, how to
add a role, how to add a theme, and a checklist for a new widget. It explains names
and use. Color values stay in code only, so the two cannot drift apart. The existing
theme preview shows every token. `AGENTS.md`, `lib/ui/AGENTS.md` and `docs/arch/ui.md`
link to the guide.

**Lint rules in `flutter analyze`.** Outside `lib/theme`, report raw colors, opacity
applied to a color, literal text sizes, corners, icon sizes and durations, and icons
from outside the approved set. Spacing gets guidance but no rule, because much of it is
local layout. A real exception, such as the hue bar in the color picker, needs an
ignore comment with its reason. CI does not run `flutter analyze` today, so add that
too.

Build the rules as a Dart analyzer plugin inside the repository. A trial with Flutter
3.50.3 reported `Color(0x…)` and `Colors.red`, allowed `Colors.transparent`, accepted
an ignore comment with a reason, and made the command fail. The plugin loaded from a
relative path. Its analyzer dependency has to move with Flutter upgrades.

## How the work runs

- Use this branch. Finish, check and show one stage at a time, then merge it to main
  before the next, because other work keeps changing the same widgets.
- Rebase on main before each stage and check that its findings still hold.
- Before stage 2, capture the main screens in Dark with Glass, and compare them after
  it. That stage must not change how the app looks, apart from the approved dialog
  backdrop.
- Before closing a stage, compare the app with that stage's items in the
  [approved design](../research/theme-review.html), including its small changes.
- Write each part of the guide in the stage that builds it, so it only describes what
  exists. Move lasting rules out of this plan as they land, then archive it.

## Checklist

### 1. Quick fixes (Small ↓)

Items 1–3 in the approved design.

- [x] Make Arrange and Delete ordinary icon buttons. Main already did this in
  `element_transform_controls.dart`.
- [ ] Remove the extra hover overlay from dropdown options in `select.dart`.
- [ ] Set both colors in `web/manifest.json` to the default canvas color, and
  pass the active canvas color to `MaterialApp`.

The interrupted-press bug on the Arrange, Lock and Delete buttons stays a separate
[backlog](../backlog.md) entry.

### 2. Theme foundation (Large)

Item 4 in the approved design.

- [ ] Move the `ThemeData` mapping out of `starless.dart` into one shared
  function. Starless keeps only its values.
- [ ] Remove the theme animation, the `lerp` code and the second `Theme`.
- [ ] Add the eight inputs, calculated roles and named syntax colors. Remove
  the light/dark branches and unused tokens.
- [ ] Add the fixed scales. Rename or remove tokens that do not match a role.
- [ ] Write the guide and link it from the agent instructions.
- [ ] Add the lint plugin with the color rules, move the remaining raw colors to roles,
  and run `flutter analyze` in CI.
- [ ] Try a very different palette internally and correct the calculated roles
  before relying on them.

Done when Dark looks the same as before and the trial palette needs no widget
changes. The theme setting stays switched off. A raw color in a widget fails the check.

### 3. Consistent controls (Medium ↓)

Items 5–11 in the approved design.

- [ ] Apply the state rules, removing each local override in the same change.
- [ ] Style buttons, menus, dropdowns, switches, sliders and swatches once.
- [ ] Move sizes, corners, text and motion to the scales, then turn on those lint rules.
- [ ] Add the state rules and shared controls to the guide.
- [ ] Line up the switch label in tool panels with the other labels.
- [ ] Box the form and search fields, and use one backdrop.
- [ ] Update the backdrop rule in
  [surface animations](../specs/surface-animations.md).

Done when Dark and Light, each in Glass and Solid, pass a visual check of
hover, press, current, keyboard focus and disabled.

### 4. Shared widgets (Medium ↓)

Items 12–15 in the approved design.

- [ ] Share the action dialog layout, confirmation helper, inline status and
  tool setting row. Show errors in `danger` inside the panel they belong to,
  including Explorer and GitHub settings.
- [ ] Share the icon button used beside one object and in the group popup.
- [ ] Give Explorer and Outline the same row look. Keep their behavior separate.
- [ ] Use Lucide icons throughout, except for Delete. Point every Delete button
  and menu entry at one shared icon, including the canvas and Explorer menus.
- [ ] Turn on the icon lint rule, and list the shared widgets in the guide.
- [ ] Size the Arrange menu to its longest label, and use regular weight for Auto.

### 5. Canvas colors (Large)

Items 16 and 17 in the approved design.

- [ ] Update the Appearance, Text and Shape rules in the
  [interaction model](../specs/interaction-model.md) and the
  [frames](../specs/frames.md) spec first.
- [ ] Save nine preset names or an exact custom color, for every element type.
- [ ] Raise the canvas format version and reject older files, as today. Never
  overwrite a file that could not be read.
- [ ] Update the demo canvas and the example in `docs/examples` by hand.
- [ ] Update the picker, defaults, clipboard, sharing and frame previews.
- [ ] Choose a readable label color automatically when a fill needs it.
- [ ] Preview transparent colors over the canvas color instead of white.
- [ ] Tune the canvas and syntax palettes for Dark and Light, and review them
  by eye.

### 6. Multiple themes (Medium)

Item 18 in the approved design.

- [ ] Replace the light/dark setting with a flat list of named themes and
  stable ids. An unknown id falls back to the default.
- [ ] Show the theme list in the existing Appearance section of Settings.
- [ ] Make the web loader follow the active theme.
- [ ] Add "how to add a theme" to the guide, and follow it for the second theme.
- [ ] Ship the second theme, check it in Glass and Solid, then switch the
  setting on.

## Verification

Add tests for behavior, not color values: keyboard focus apart from hover,
Enter on a newly opened confirmation, an editor staying open when Arrange is
clicked, preset colors resolving per theme while custom colors stay exact, and
fallback for an unknown theme id. Run focused tests, `flutter analyze` and `make build`
for each stage.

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
