# UI inconsistency audit

Revision 445e4b9. Report only: no tracked files changed.

**How it was checked.** `make build` passed. The shipped app has `themeSelection` and `surfaceStyleSelection` off, so users only see Dark/Glass. I viewed all four theme and surface combinations through an untracked copy of HEAD built with both flags on. Dark/Glass and Light/Solid got the full walk. Dark/Solid and Light/Glass got a shorter one (canvas, tool panel, dropdown, Explorer, Settings). GitHub screens used mocked in-page responses, with no sign-in. Viewport 1280×800, desktop web. No page errors were reported.

Each item is marked **Seen** (in browser) or **Source** (source only). Screenshots are in `screenshots/`.

## Decisions after the design review

The [design direction](6-design-direction.md) reviewed this audit. Where a
recommendation below differs from this table, the table wins. Stages refer to
the [themes plan](../../archive/themes.md). The owner has reviewed these
decisions. The plan records the results.

| Finding | Decision | Stage |
| --- | --- | --- |
| N1 Arrange and Delete | Ordinary icon buttons, like Lock | 1 |
| N2 Keyboard focus | **Changed.** A 2 px outline shown only for keyboard and assistive focus, separate from the hover fill. It does not return on mouse clicks, which was the reason for `37c287c` | 3 |
| N3 Current item | **Changed.** An accent wash plus a marker that never disappears: leading bar for rows, check for dropdown options, small line for tools, ring for swatches | 3 |
| N4 Dropdown hover | Remove the extra overlay first, then use the shared state fills | 1, then 3 |
| N5 Destructive confirmations | A filled danger button, used only for the final confirmation. Focus starts on the dialog, not on a button | 3 and 4 |
| N6 Fields | Boxed, 36 px, radius 8 | 3 |
| N7 Button heights | 36 px actual minimum height | 3 |
| N8 Icons | Lucide at 16 and 18. **Owner:** Delete keeps the Material trash icon, in every place | 4 |
| N9 Errors | One inline status style, inside the panel it belongs to | 4 |
| N10 Trees | Full-row feedback, leading chevron and 16 px indent in both. Their behavior stays separate | 4 |
| N11 Dialog frames | Shared backdrop, then shared title, padding and close button | 3; 4 |
| N12 Switch | Align to panel labels; regular weight in menus | 3 |
| N13 Smooth scrolling | Only when a scrolling body is changed for another reason | As files are touched |
| N14 Arrange width | Size the menu to its longest label | 4 |
| N15 to N17 Wording, loaders, resize timing | Kept off the theme path | Deferred |
| N18 Shared Explorer | Keep the dialog and move its note into the body | 4 |

## Status of the seven earlier findings

| # | Finding | Status | Evidence |
|---|---|---|---|
| 1 | Dropdown triggers show no focus | Still present | Seen, see N2 |
| 2 | Arrange and Delete lack button feedback | Still present | Seen, see N1 |
| 3 | Current file row hides hover and focus | Still present | Seen: same pixel hovered and not (`#252F3B` dark, `#FDF4F1` light), see N3 |
| 4 | Dropdown options add an extra overlay | Still present | Seen: hovered option `#434950`, hovered menu row `#30363F`, see N4 |
| 5 | Selection borders override focus | Mostly no longer applies | 37c287c removed button focus rings on purpose. Swatches now draw selection inside the button (`lib/ui/common/color_picker.dart:58-81`). "No fill" still uses a fixed border (`lib/canvas/editor/elements/shape/shape_tool_settings.dart:112-115`), but it looks the same as a selected swatch |
| 6 | Title and Settings navigation have partial states | Still present | Settings press seen, title focus from source, see N3 and N2 |
| 7 | Some panels miss smooth scrolling | Still present | Source, see N13 |

## New and updated findings, by impact

### High

**N1. Two of the five block controls look dead on hover.** Seen, `cmp-transform-hover.png`
- Where: `lib/canvas/editor/widgets/element_transform_controls.dart:74-97` (Arrange), `:98-112` (Lock), `:113-135` (Delete).
- Difference: Lock fills on hover. Arrange and Delete, directly above and below it, only show a tooltip. They are gesture detectors, so they also have no press or keyboard focus state.
- Standard: Lock. Fix: make Arrange and Delete ordinary icon buttons. Move and Rotate stay drag controls.
- Impact High. Complexity Small ↓.

**N2. Keyboard focus has four different looks, and dropdowns have none.** Seen for dropdown, switch and swatches; source for title and outline. `dark-glass-sel-focused.png`, `dark-glass-focus-switch.png`
- Where: `lib/ui/common/select.dart:82-89` (nothing), `lib/ui/common/labeled_switch.dart:60-63` (1.5px ring), `lib/theme/starless.dart:272` (default focus fill is the ring color), used by `lib/library/widgets/canvas_title.dart:93-95,187-189` and `lib/canvas/editor/widgets/canvas_outline_panel.dart:268-270`, `lib/library/widgets/file_tree_popup.dart:358-364` (`surfaceHover`), `lib/ui/common/discrete_slider.dart:75-76` (nothing).
- Difference: buttons and file rows use a quiet fill, the switch keeps a ring, the title and outline rows fill with the bright ring color, and dropdowns and sliders show nothing.
- Standard: the quiet `surfaceHover` fill chosen in 37c287c. Fix: add it to dropdowns and the switch, and set the app-wide focus color to it. Sliders need a small thumb cue.
- Impact High. Complexity Small.

**N3. "Current item" has six looks and reacts to hover differently.** Seen, `cmp-settings-nav.png`, `dark-glass-ex-cur-hover.png`, `dark-glass-find-results.png`, `dark-glass-toolbar-pen.png`
- Where and how:

| Element | Current look | Hovered while current |
|---|---|---|
| Settings section, `lib/settings/settings_dialog.dart:298-312` | accent tint and accent text | tint replaced by gray |
| Explorer file, `lib/library/widgets/file_tree_popup.dart:365-385` | accent tint, 3px bar, normal text | no change |
| Find result, `lib/canvas/editor/widgets/canvas_find_dialog.dart:219-222` | stronger accent tint | no change (source) |
| Dropdown option, `lib/ui/common/select.dart:121-129` | gray fill | not checked |
| Tool, `lib/canvas/editor/widgets/toolbar_button.dart:54-64` | gray fill, accent icon | fill gets weaker |
| Color swatch, `lib/ui/common/color_picker.dart:58-81` | ring | hover fill (source) |

- Pressing a Settings section also flashes a much brighter gray than any other press, because the row leaves Material's default highlight in place.
- Standard: accent tint for navigation and list rows; gray fill with accent icon for tools; ring for swatches. Hover on a current item should strengthen it, never erase it. Fix: one shared row state style for Settings, Explorer, Find and dropdown options, and keep the tool's selected fill on hover.
- Impact High. Complexity Medium ↓.

**N4. The same hover is a different color in dropdowns and menus.** Seen, `cmp-menu-vs-dropdown-hover.png`
- Where: `lib/ui/common/select.dart:115-143` against `lib/ui/common/menu_surface.dart:47-55`.
- Difference: a hovered option is `#434950` dark and `#D9D3D0` light; a hovered menu row is `#30363F` and `#F8F4F1`. In dropdowns, hover is stronger than the selected option (`#38414C`, `#F2ECE8`), so the wrong row looks chosen. Rows also differ in padding (12×10 against 10×8).
- Standard: menu rows. Fix: set the option overlay to transparent, or reuse the menu row style.
- Impact High. Complexity Small ↓.

**N5. Destructive confirmations are unmarked, while Light's primary button is the destructive color.** Seen, `cmp-confirm-buttons.png`
- Where: `lib/library/widgets/canvas_file_picker.dart:220-223`, `lib/app/workspace.dart:473-476`, `lib/theme/starless.dart:27,32,246-249`, `lib/publishing/publishing_settings_native.dart:176-179`.
- Difference: Delete is red in the menu, then plain text in the confirmation. Cancel takes focus, so it is the filled-looking one. "Overwrite and import" is also plain text, but "Overwrite mirror" is a filled primary button (source). In Light, primary fill and destructive text are both `#914534`, so a harmless Retry reads as dangerous.
- Standard: filled destructive button for confirming loss, text button for Cancel. Fix: add one destructive button style and use it in all three places. Give Light a primary fill distinct from destructive.
- Impact High. Complexity Small.

### Medium

**N6. Search and form fields have two unrelated designs.** Seen for the first three, source for commit. `cmp-text-fields.png`
- Where: `lib/ui/common/select.dart:592-616`, `lib/ui/common/color_picker.dart:258-296`, `lib/canvas/editor/widgets/canvas_find_dialog.dart:188-198`, `lib/github/github_commit_dialog.dart:47-55`, `lib/publishing/publishing_settings_native.dart:204-210`.
- Difference: dropdown search is a boxed field with a hint. Find, commit and publishing use Material's underline with a small floating label and larger text. The hex field is boxed with a different radius and 11px text.
- Standard: the boxed dropdown search field. Fix: define it once in the theme's input decoration; keep inline canvas fields borderless.
- Impact Medium. Complexity Small ↓.

**N7. Button heights do not line up.** Seen, `cmp-confirm-buttons.png`, `dark-glass-settings.png`, `dark-glass-outl-hover.png`
- Where: `lib/theme/starless.dart:227-250`, no `visualDensity` set there; used together at `lib/app/shared_canvas.dart:222-223` and `lib/github/github_commit_dialog.dart:63-68`.
- Difference: on desktop web, filled and outlined buttons are about 28px, text buttons about 32px, and dropdowns 36px. The primary button is therefore shorter than the Cancel beside it. The likely cause is Material's compact desktop density, so touch devices would show other sizes. The backlog already notes the import dialog's alignment.
- The commit dialog also leaves no gap between Cancel and Commit, while shared dialogs use 8px (`lib/ui/common/surface_dialog.dart:113`; source).
- Standard: 36px for all of them. Fix: set density and one minimum height in the theme.
- Impact Medium. Complexity Small.

**N8. Two icon families are mixed for the same meaning.** Seen in part, `cmp-transform-hover.png`, `cmp-menu-vs-dropdown-hover.png`, `dark-glass-note-close.png`
- Where: trash `element_transform_controls.dart:127` against `lib/canvas/editor/canvas_view.dart:962-968`; close `lib/ui/common/notifications.dart:460-465` against `lib/settings/settings_dialog.dart:171-177`; rename `canvas_view.dart:839` against `lib/library/widgets/canvas_file_picker.dart:330`; plus and minus `lib/canvas/editor/widgets/zoom_control.dart:74,89` against `lib/canvas/editor/elements/media/pdf_reader.dart:242,248`; external link `lib/github/github_sync_settings.dart:208` against `settings_dialog.dart:416`. The submenu arrow is Material's solid triangle (`lib/ui/common/context_menu.dart:134-141` sets none), while other arrows are thin chevrons.
- Difference: stroke weight and shape change between neighbors. Sizes also vary among 15, 16, 18 and 20.
- Standard: Lucide at 18, or 16 in menus. Fix: replace the Material icons.
- Impact Medium. Complexity Small.

**N9. Errors have four styles.** Seen for GitHub and Explorer, source for others. `dark-glass-repo-picked.png`, `dark-glass-ex-rename.png`
- Where: `lib/settings/settings_dialog.dart:565-585` (red), `lib/github/github_sync_settings.dart:262-268` (small, normal color), `lib/library/widgets/canvas_file_picker.dart:348-352` (plain text below the panel, directly on the canvas), `lib/publishing/publishing_settings_native.dart:61,107` (plain text).
- Difference: a failed save in GitHub settings looks like a status note. The Explorer error has no surface and can overlap canvas content. It also moves the panel up about 18px.
- Standard: the Settings inline status. Fix: share it, and show the Explorer error inside its panel.
- Impact Medium. Complexity Small ↓.

**N10. Explorer and Outline are both trees but behave differently.** Seen, `dark-glass-explorer.png`, `dark-glass-outline-hover.png`
- Where: `lib/library/widgets/file_tree_popup.dart:92,320,387-411`; `lib/canvas/editor/widgets/canvas_outline_panel.dart:166,204,262-297`.
- Difference: Explorer puts the chevron on the left, indents 18px and highlights the full row. Outline puts it on the right, indents 12px and highlights only from the indent. The Outline title is regular weight, while other panel titles are bold.
- Standard: Explorer's row. Fix: move the chevron, use full-row highlight and the title style.
- Impact Medium. Complexity Medium.

**N11. Dialog frames differ.** Seen for backdrop and headers, source for commit. `light-solid-settings.png`, `light-solid-ex-delete.png`
- Where: `lib/canvas/editor/canvas_page.dart:130`, `lib/ui/common/surface_dialog.dart:19-23,103`, `lib/github/github_commit_dialog.dart:42`, `lib/settings/settings_dialog.dart:171-177`.
- Difference: Settings uses the theme scrim. Confirmations fall back to `black54`, which is much darker in Light (`#737271` against `#B4B2B0`). Titles are 13 or 14px, and Settings has none. Settings, Explorer and import have a close button; commit, Find and confirmations do not.
- Standard: theme scrim and 13px title. Fix: make the scrim the default in the shared dialog helper and use the title style in commit.
- Impact Medium. Complexity Small ↓.

**N12. The switch looks out of place in panels and menus.** Seen, `dark-glass-text-active.png`, `dark-glass-arrange-menu.png`
- Where: `lib/ui/common/labeled_switch.dart:56,68`.
- Difference: in tool panels its label sits 8px to the right of every other label. In the Arrange menu its label is bold beside regular-weight actions.
- Standard: panel labels align left; menu labels use body weight. Fix: let the caller choose panel or menu layout.
- Impact Medium. Complexity Small.

**N13. Wheel scrolling is animated in some places and not in others.** Source
- Where: missing at `lib/settings/settings_dialog.dart:193,212`, `lib/ui/common/surface_dialog.dart:96`, `lib/canvas/editor/widgets/canvas_chrome.dart:53`, `lib/github/github_import_dialog.dart:55`, `lib/github/github_commit_dialog.dart:35`, `lib/ui/common/notifications.dart:357`, `lib/ui/common/select.dart:637`, `lib/canvas/editor/widgets/canvas_find_dialog.dart:208`. Present at `lib/ui/common/menu_surface.dart:82`, `lib/library/widgets/file_tree_popup.dart:253`, `lib/canvas/editor/widgets/tool_options.dart:48`, `lib/canvas/editor/widgets/canvas_outline_panel.dart:180`.
- Standard: animated. Fix: use the existing controller at each site.
- Impact Medium. Complexity Small.

### Low

**N14. The Arrange popup wraps its labels.** Seen, `dark-glass-arrange-menu.png`. "Bring to Front" and "Send to Back" break onto two lines beside their shortcuts, making uneven rows. Menu labels live at `lib/canvas/editor/canvas_view.dart:802-807` and the width at `lib/ui/common/context_menu.dart:74`. Fix: widen the menu. Small.

**N15. Wording varies.** Source, partly seen. Arrange actions use Title Case (`canvas_view.dart:802-807`) while other menus use sentence case. Error messages differ in final periods (`lib/app/workspace.dart:186,326,483`). Empty results say "No results" on the left (`lib/ui/common/select.dart:627`) or "No matches" in the center (`canvas_find_dialog.dart:175,204`). Search hints use "…" only for languages (`lib/canvas/editor/elements/code/code_element_view.dart:286`). Standard: sentence case, no final period on one-sentence messages, "No matches". Small.

**N16. Loading indicators vary.** Source. 16px muted (`lib/ui/common/notifications.dart:426-433`), 18px primary (`lib/github/github_import_dialog.dart:127-132`), default 36px accent (`lib/app/shared_canvas.dart:217`, `lib/canvas/editor/elements/media/pdf_reader.dart:23`). Standard: 16px inline and one page size. Small ↓.

**N17. The resize handle fades in on some blocks and snaps on others.** Source. Animated for text and media, not for code, shape or frame: `lib/canvas/editor/elements/text/text_element_view.dart:111-134`, `lib/canvas/editor/elements/media/media_element_view.dart:475-503`, `code_element_view.dart:303-317`, `lib/canvas/editor/elements/shape/shape_element_view.dart:209-222`. Small ↓.

**N18. The shared-canvas Explorer is a confirmation dialog.** Source, `lib/app/shared_canvas.dart:125-143`. It has the same name as the library Explorer but a different layout, with a note placed among the buttons. Medium.

## Differences that are justified

- Swatches are round and use a ring; tools use a fill and accent icon.
- Move, Rotate and Resize are drag controls without button states.
- Title tabs, media link, shape label and file rename are borderless inline fields.
- Explorer and Find keep the canvas clear behind them; Settings dims it (specs).
- An active frame gets an accent border while other active blocks do not (`docs/specs/frames.md:26`).
- The zoom readout is muted. The PDF toolbar is opaque (spec).
- The language picker in code blocks is compact and borderless.
- GitHub import cannot be dismissed by clicking outside while it works (spec).
- Notification icons are muted and errors stay until dismissed (spec).

## Checked and consistent

- Toolbar, settings and Explorer icon-button hover.
- Context menu rows across canvas and Explorer: same hover, red Delete, muted disabled rows.
- Tool panels for text, pen, shape and arrow: same surface, slider and swatch grid.
- Tooltip styling, and panel, popup and dialog borders within each surface style.
- Corner radii of panels and menus.

## Not verified

- The GitHub import phases and commit dialog. The mock could not save a repository choice, so these are source only.
- Linux-only publishing settings, PDF and image blocks, touch, and other browsers.
- Smooth scrolling feel, and focus on the title and outline rows, from source only.

## For other audits

- Hover is nearly invisible in Dark/Solid: `#30363F` on `#2B3038` (`lib/theme/starless.dart:46,48`). Light/Solid is also faint: `#F8F4F1` on `#FFFEFD`.
- Light/Glass Settings turns gray over the scrim, and row fills are opaque near-white, so hovered and current rows look almost alike (`light-glass-settings.png`).
- The default `#B8B8B8` drawing color has weak contrast in Light.
- Startup error colors in `main.dart` are fixed.
