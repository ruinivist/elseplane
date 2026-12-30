# Audit 1: hardcoded visual values

Source read of lib/ui, lib/canvas/editor, lib/library, lib/settings, lib/github,
lib/publishing, lib/app, lib/main.dart (previews and tests excluded). Nothing was
run or rendered. "What a user sees" is reasoned from the code.
Framework defaults were read in material_ui 1.11.1 and the pinned
flutter_markdown_plus fork.

Overall: color use is disciplined. The gaps are (a) theme slots left empty, so
Material supplies fixed colors, (b) missing roles for small text, selection/focus
outlines and state tints, and (c) a few radii and shadows typed by hand.

## Decisions after the design review

The [design direction](6-design-direction.md) reviewed this audit. Where a
recommendation below differs from this table, the table wins. Stages refer to
the [themes plan](../../archive/themes.md). The owner has reviewed these
decisions. The plan records the results.

| Finding | Decision | Stage |
| --- | --- | --- |
| 1 Dialog backdrop | Use the theme's `scrim` behind every dimmed dialog, and update it live on a theme change. Explorer and Find stay clear | 3 |
| 2 Markdown | **Changed.** Sizes and shapes stay fixed so a theme cannot reflow a document. No `markdown` token group. Its colors come from shared roles | 5 |
| 3 Pressed rows | Use the shared state fills, not only `highlightColor` | 3 |
| 4 Small text | One caption role, 12/16 regular. Dialog titles stay 13/18 semibold | 3 |
| 5 Outlines | **Changed.** Shared constants (1 px edges, 2 px focus and selection), not theme tokens. "Selected" uses `indicator`, never `focus` | 3 |
| 6 State tints | Calculate them once from `accent`. Block selection is an 8% wash. Marquee, drop target and guide strengths still need choosing | 3 |
| 7 Disabled | **Changed.** 60% `text` over the local background everywhere, not `textMuted` | 3 |
| 8 Text fields | One boxed field, 36 px high, radius 8. Inline canvas editing stays borderless | 3 |
| 9 Radii | Fixed scale of 4, 8 and 10 | 3 |
| 10 Shadows | Shadow geometry stays fixed, so the 48 px allowance stays valid. Colors derive from `scrim` | 3 |
| 11 Motion | Fixed constants: 150 ms, and 260 in / 180 out | As files are touched |
| 12 Icon sizes | 16 and 18. Lucide, except the Material trash icon for Delete | 4 |
| 13 Alpha preview | Preview over the canvas color and keep a checkerboard | 5 |

## Findings, by impact

### 1. Seven dialogs dim with Material black, not `colors.scrim`
Impact High. Complexity Small ↓. Category: color. Existing token bypassed.
- Fallback: lib/ui/common/surface_dialog.dart:19-23 (`Colors.black54`, 54% black)
- Callers that fall through to it: lib/library/widgets/canvas_file_picker.dart:215,
  lib/github/github_commit_dialog.dart:26, lib/github/github_import_dialog.dart:15,
  lib/publishing/publishing_settings_native.dart:171 and :189,
  lib/app/workspace.dart:459 and :505
- Only Settings passes the token: lib/canvas/editor/canvas_page.dart:130

Problem: `dialogTheme` is never set in lib/theme/starless.dart, so both theme
lookups return null. Already visible in Starless Light: Settings dims with a warm
32% scrim, every confirmation with 54% black.
Second theme: a tinted or light scrim applies to Settings only.
Fix: set `dialogTheme: DialogThemeData(barrierColor: colors.scrim)` in the
ThemeData, or default to `BTheme.of(context).colors.scrim` in `showScaleDialog`.
Then drop the argument at canvas_page.dart:130 and the black54 fallback. Keep the
deliberate `Colors.transparent` barriers (canvas_page.dart:155, workspace.dart:294,
shared_canvas.dart:128).
Note: docs/specs/surface-animations.md says each dialog "keeps its existing
backdrop color". The change lightens existing dialogs, so the owner should agree.

### 2. Markdown text: type scale and block decoration are not theme roles
Impact High. Complexity Medium. Categories: typography, shape.
Shared with the canvas content audit, which should decide ownership.
- lib/canvas/editor/elements/text/text_markdown_preview.dart:232-263: headings
  24/22/20/18/16, code and tables 13, latex x1.2, line heights
  1.2/1.25/1.3/1.35/1.35/1.4/1.45/1.5, semibold w600
- same file :245: `MarkdownStyleSheet.fromTheme` leaves the blockquote, rule and
  table border to the fork (lib/src/style_sheet.dart:148-165): quote radius 3 and
  3px bar, 5px rule. `:265` replaces the code block decoration with square corners.

Good news: the fork's colors resolve through our ColorScheme (surfacePressed,
accent, borderSubtle), so they do follow the theme. The shapes and sizes do not.
Second theme: colors change; heading hierarchy, quote bar, rule weight and square
code blocks stay Starless. A theme with `radiusSmall` 0 still gets rounded quotes.
Fix: add one `markdown` group to the theme (heading sizes as ratios to body,
heading weight/height, quote and code block radius). Use `geo.radiusSmall` for the
two block radii now. The saved per-block font size must keep scaling the result.

### 3. Pressed rows use a fixed Material gray
Impact Medium. Complexity Small. Category: color. Existing token bypassed.
- lib/theme/starless.dart:272-275 sets focus, hover and splash, not `highlightColor`
- Affected `InkWell`s with no pressed color: lib/library/widgets/canvas_title.dart:93
  and :187, lib/canvas/editor/widgets/canvas_outline_panel.dart:268,
  lib/settings/settings_dialog.dart:307

Problem: `InkWell` takes its pressed color from `ThemeData.highlightColor`
(ink_well.dart:1076). Unset, that is 0x66BCBCBC light / 0x40CCCCCC dark
(theme_data.dart:595). `splashColor: surfacePressed` has no effect because
`NoSplash` is on, so settings_dialog.dart:311 is dead too.
Second theme: pressing the title, an outline row or a Settings section flashes
neutral gray while every other button uses `surfacePressed`.
Fix: `highlightColor: colors.surfacePressed` in the ThemeData. One line. The hover and
splash colors at settings_dialog.dart:309 and :311 are then redundant. Keep its
`focusColor` (:310): the theme's own focus color is `focusRing`, so removing it
would change the look. context_menu.dart:213 and file_tree_popup.dart:358 already
handle pressed through `overlayColor`.

### 4. No small-text role, so small text is typed by hand
Impact Medium. Complexity Small. Category: typography. New token.
Spread outside the theme and Markdown:

| Size | Where |
| --- | --- |
| 8 | media_link_card.dart:98 |
| 10 | media_link_card.dart:85, :137 |
| 11 | discrete_slider.dart:55, color_picker.dart:267 |
| 12 | github_sync_settings.dart:266 (via Material `bodySmall`); tooltip in starless.dart:283 |
| 14 | media_link_card.dart:87; github_commit_dialog.dart:42 (via `titleLarge`); block_title_tab.dart:13 starts from `bodyLarge` but merges body, so 13 |

Problem: `BTypo` has title/body/label all at 13 and nothing smaller. Two call
sites reach around it through Material's `textTheme`. The commit dialog title is
14 while other dialog titles use `typo.title` (13). discrete_slider.dart:56 also
repeats w600, which `typo.label` already has.
Second theme: with body text at 15, slider values and hex input stay at 11, and
the commit dialog follows a different role from its siblings.
Fix: add `typo.caption`. Use it for 11 and 12. Point github_commit_dialog.dart:42
at `typo.title`. Leave the 8/10/14 card steps local: they scale with card width.

### 5. Selection and focus outlines are repeated literals
Impact Medium. Complexity Small ↓. Category: shape/border. New token.
- Selected element/surface, `accent` at width 2, eight places:
  glass_surface.dart:39, surface.dart:54, text_element_view.dart:152,
  code_element_view.dart:424, media_element_view.dart:467-469 and :541,
  pen_element_view.dart:114-120, frame_element_view.dart:83 (highlight)
- Drop target, `accent` at 2: canvas_view.dart:2412, tree_drop_row.dart:125, :127
- Focus, `focusRing`: 2 in color_picker.dart:294 and select.dart:613, but 1.5 in
  labeled_switch.dart:62

Second theme: a high-contrast theme cannot thicken selection, and a hairline theme
cannot thin it. Shapes also have no outline at all when selected, they recolor
(shape_element_view.dart:147), so width cannot be the only selection cue.
Fix: `geo.selectionWidth` (2) and `geo.focusWidth` (2). A `BTheme` getter such as
`selectionSide` removes the repeated ternaries. Border width 1 is Flutter's default
hairline; leave it until a theme needs otherwise.
Color picker swatches (color_picker.dart:66) and No fill
(shape_tool_settings.dart:113) use `focusRing` to mean "selected". That is a role
mix-up: a theme that makes focus loud also makes selected swatches loud.

### 6. State tints are fixed alphas at the call site
Impact Medium. Complexity Small. Category: color. New tokens.
- Canvas overlays: marquee `accentSubtle` 0.45 (canvas_draft_layers.dart:199),
  media drop `accent` 0.08 (canvas_view.dart:2411), arrow guides `accent` 0.55
  (arrow_element_view.dart:122 and :405)
- Settings dividers `borderSubtle` 0.55 (settings_dialog.dart:221 and :344)
- Resize handle 0.8 over the dedicated `resizeHandle` token (resize_icon.dart:16)
- Selected glass `accentSoft` 0.25, inside the token class (lib/theme/theme.dart:89)

Problem: these alphas were tuned for the Starless accents. The marquee and the
drop fill mean the same thing but start from different tokens.
Second theme: a pale accent makes the 8% drop fill disappear; in a theme with a
faint `borderSubtle`, Settings dividers vanish; a glass theme cannot control how
strongly selection tints.
Fix: `colors.selectionFill` for marquee and drop target, `colors.guide` for the
arrow guides. Use plain `borderSubtle` for the two dividers, as other dividers do.
Bake 0.8 into the `resizeHandle` value and drop the `Opacity` ↓. Let the theme
supply selected glass if the architecture audit agrees.

### 7. Disabled looks different in Select and slider
Impact Medium. Complexity Small. Category: color. Existing token bypassed.
- select.dart:68 (`textPrimary` 0.38), :93 (`borderSubtle` 0.38),
  discrete_slider.dart:68 (`accent` 0.38)
- The rest use `textMuted`: starless.dart:244, :256, :292 and menu_surface.dart:36
- select.dart:195 keeps the arrow at full `textPrimary` when disabled

Second theme: a theme that tunes `textMuted` for legible disabled text changes
buttons and menus but not selects.
Fix: `textMuted` for the select label and arrow, plain `borderSubtle` for its
border. For the slider track use `textMuted` or `surfacePressed`. No new token.

### 8. Text fields in three dialogs have Material's underline
Impact Medium. Complexity Small ↓. Categories: shape, color.
- No border given: canvas_find_dialog.dart:197, github_commit_dialog.dart:51,
  publishing_settings_native.dart:207
- Outlined by hand: color_picker.dart:280-296 (`radiusMedium`),
  select.dart:597-615 (`radiusSmall`)
- Theme sets only `hintStyle`: starless.dart:269

Second theme: changing the radii or `focusRing` restyles the color and select
fields only. The dialog fields keep an underline whose colors come from the
ColorScheme, so they recolor but never match in shape.
Fix: define filled/outlined borders once in `inputDecorationTheme`, then remove
both local copies. The borderless canvas fields already say
`InputBorder.none`, but the ones that omit `enabledBorder`/`focusedBorder` would
inherit the theme's, so set those two to none as well (text_markdown_editor.dart:148,
block_title_tab.dart:154, media_element_view.dart:691, pdf_reader.dart:220,
canvas_file_picker.dart:294).

### 9. Hand-typed corner radii
Impact Medium. Complexity Small. Category: shape. Mostly existing tokens.

| Value | Where | Action |
| --- | --- | --- |
| 8 | color_picker.dart:12 | use `geo.radiusMedium` |
| 7 | discrete_slider.dart:225 (value bubble) | use `geo.radiusMedium` |
| 24 | canvas_view.dart:2417 (drop label) | use `Surface` or `geo.radiusLarge` |
| 5 | color_picker.dart:13 | local: half the 10px track, a pill |
| height/2 | labeled_switch.dart:76 | local: pill switch |

Second theme: in a square-cornered theme these three stay rounded. The drop label
is also a plain container, so it ignores Glass, border and elevation.

### 10. Shadows and elevation typed at the call site
Impact Medium. Complexity Small. Category: elevation. Existing token plus one new.
- tree_drop_row.dart:88 `elevation: 4` equals `geo.elevationLow`
- Control thumbs: labeled_switch.dart:89-92 (blur 2, y 1),
  discrete_slider.dart:139 (elevation 2), color_picker.dart:638 (black 16%, y 1)
- canvas_view.dart:1532 assumes a solid card's shadow never extends past 48px

Second theme: a flat theme (elevations 0) still shows a shadow on the drag label
and on every switch, slider and picker handle. The 48 is worse in the other
direction: a theme with much larger elevation may cast past the reserved area, and
nearby glass could then skip its blur over that shadow. Not reproduced.
Fix: use `elevationLow` for the drag label. Add `geo.controlShadow` for the three
thumbs. Derive the 48 from `elevationLow`, next to `_glassHaloOutset`
(canvas_view.dart:407), which already derives from the theme.

### 11. Motion timings have no token
Impact Low. Complexity Small ↓. Category: motion. New tokens.

| Timing | Places |
| --- | --- |
| 260 in / 180 out, easeOutCubic | six: color_picker.dart:111, canvas_view.dart:2109, text_element_view.dart:117, media_element_view.dart:276 and :481, tool_options.dart:29 |
| 220 | code_element_view.dart:404, used at :277 and :335 |
| 160 | labeled_switch.dart:82, notifications.dart:399 |
| 150 | zoom_control.dart:27, canvas_title.dart:73 |
| framework default, easeOut | surface_dialog.dart:48 |

Scale-in from 0.94 is repeated in five places: surface_dialog.dart:48,
canvas_view.dart:2512, text_element_view.dart:190, media_element_view.dart:777,
discrete_slider.dart:201.
Second theme: nothing looks wrong. This matters only if themes should control
motion, and mostly removes repetition.
Fix: `motion.fast` (150) and `motion.reveal` (260/180) with one curve. Fold 160
into fast and 220 into reveal. Constants are enough; put them in the theme only if
the owner wants themes to set motion.

### 12. Icon sizes drift around one constant
Impact Low. Complexity Small. Category: sizing.

| Size | Places |
| --- | --- |
| 14 | canvas_outline_panel.dart:294, file_tree_popup.dart:392 |
| 15 | zoom_control.dart:127 |
| 16 | context_menu.dart:138, :148; select.dart:31; block_title_tab.dart:122; canvas_outline_panel.dart:172; file_tree_popup.dart:93; github_sync_settings.dart:208, :215, :241 |
| 18 (= `BSizes.defaultIconSize`) | notifications.dart:434, :463; media_element_view.dart:711, :716 |
| 20 | element_transform_controls.dart:58, :72, :91, :108, :128; settings_dialog.dart:317; media_element_view.dart:703; canvas_draft_layers.dart:174 |
| 28 | media_link_card.dart:163 |

Second theme: colors follow. Sizes are the same for all themes by design today,
because `BSizes` is static and not part of `BTheme`.
Fix: drop the four explicit 18s ↓, since they equal the ambient size. Add
`BSizes.smallIconSize` (16) and move 14, 15 and 16 to it. Move 20 to 18, or name it.
Keep 28 local.

### 13. Color picker alpha previews assume white
Impact Low. Complexity Small. Category: color.
- color_picker.dart:250 blends the preview swatch over white
- color_picker.dart:598 paints white under the alpha checkerboard

Second theme: on a dark canvas a translucent color previews far lighter than it
will draw. Already true in Starless Dark.
Fix: use `colors.canvasBackground` for the swatch and `surface` for the checker.
The saturation, hue and black/white gradients (:513-552) are color-space
definitions and must stay literal.

## Smallest token set

| Token | Starless value | Replaces |
| --- | --- | --- |
| `typo.caption` | 11 or 12, w400 | finding 4: 11 and 12 (4 sites) |
| `geo.selectionWidth` | 2 | finding 5: 8 selected + 3 drop target |
| `geo.focusWidth` | 2 | finding 5: 3 focus sites |
| `geo.controlShadow` | blur 2, y 1, `colors.shadow` | finding 10: 3 thumbs |
| `colors.selectionFill` | accent tint | finding 6: marquee, drop target |
| `colors.guide` | accent at 0.55 | finding 6: 2 arrow guide sites |
| `markdown` group | current scale | finding 2 |

Constants, not theme tokens: `BSizes.smallIconSize`, `motion.fast`, `motion.reveal`.
Findings 1, 3, 7, 8 and 9 need no new token.

## Suggested order
1. Fill the empty ThemeData slots: findings 1, 3, 8. Small edits, wide effect.
2. Swap bypassed tokens: findings 7, 9 and the drag label in 10.
3. Add the new tokens: findings 4, 5, 6 and the rest of 10.
4. Markdown group, once the content audit settles ownership.
5. Findings 11 to 13 when those files are next touched.

## Should stay local
- Panel sizes and paddings: find 520x400, outline 240, file tree 380, menu 224,
  tool options 160, notifications 380. Layout, not theme.
- The 6 and 10 gaps in tool settings. Repeated, but a layout matter for the
  duplicated-widgets audit.
- Control heights 30 (tree rows), 32/36 (select), 34 (menu rows, block title),
  40 (icon button), 48 (toolbar, headers). Caution: a theme with much larger text
  can clip in the fixed 30 and 34 rows. Limit type sizes when themes come from
  JSON, or make these minimum heights.
- Switch, slider and picker dimensions; arrow handle and snap ring sizes; dash
  lengths; pen cursor. One-off component drawing.
- Hairline strokes of 1, `Colors.transparent`, spinner stroke 2.
- Drag ghost opacity 0.4 (tree_drop_row.dart:97), single use.

## Checked and fine
- No raw hex color outside lib/theme except the hue gradient and lib/main.dart:25, :30.
- `Surface`, `GlassSurface`, `MenuSurface`, block title tab, code editor, toolbar
  and context menu take colors, radii and elevation from the theme, apart from the
  outline widths above.
- SVG icons are tinted from tokens. The About logo keeps its brand colors.
- Scrollbars, progress indicators and the shared-canvas ListTile use the
  ColorScheme, which the theme fills.

## Not verified
- Nothing was rendered, and no second theme was applied.
- Finding 10's 48px glass effect is reasoned from code only.

## For other audits
- Content: text blocks, shape labels and arrows store `defaultFontFamily` and
  `defaultCanvasColor` (canvas_view.dart:1054-1055, :1614, :1681;
  workspace.dart:253; shared_canvas.dart:73), so they ignore the theme.
  frame_preview.dart:17 draws with that color too.
- Architecture: `textFontStyle` falls back to JetBrains Mono, not the theme font
  (lib/theme/fonts.dart:49). `glassShadow` has its own black, separate from
  `colors.shadow` (starless.dart:74). `accentHover` and `accentPressed` are read
  only inside starless.dart.
- Startup: lib/main.dart:25, :30 error screen colors.
- Inconsistency: Arrange and Delete are not themed buttons
  (element_transform_controls.dart:74-135), and Select triggers have no focus
  style (select.dart:82-96). Both are in docs/research/ui-consistency-audit.md.
