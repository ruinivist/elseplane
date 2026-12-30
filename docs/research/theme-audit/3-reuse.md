# Elseplane reuse audit: duplicated UI that should be shared

Revision `445e4b9`. Source reading only: no tests, build, analyzer or browser run. Line counts are estimates.
Framework behavior was checked in the locked `material_ui` 1.11.1 source.
Paths are under `lib/` unless they start with `test/` or `docs/`.
Short names: `select.dart`, `surface_dialog.dart`, `menu_surface.dart`, `context_menu.dart`, `color_picker.dart`,
`discrete_slider.dart`, `labeled_switch.dart`, `surface.dart` and `glass_surface.dart` are in `ui/common/`.

## Decisions after the design review

The [design direction](6-design-direction.md) reviewed this audit. Where a
recommendation below differs from this table, the table wins. Stages refer to
the [themes plan](../../archive/themes.md). The owner has reviewed these
decisions. The plan records the results.

| Proposal | Decision | Stage |
| --- | --- | --- |
| P1 Interaction fill | Yes, with the new state strengths. **Changed:** keyboard focus is an outline, not the hover fill | 3 |
| P2 `dialogTheme` | Set the backdrop there, and keep an open dialog's backdrop live. **Changed:** do not make every raw dialog transparent | 3 |
| P3 Menu item theme, P4 Select trigger | Yes | 3 |
| P5 Input borders | Yes, radius 8, using this report's scoped approach | 3 |
| P6 Dialog layout, P7 Tool rows, P11 Inline status | Yes | 4 |
| P9 Confirmation helper | Yes, but not every caller is destructive: Enable mirror stays a primary action | 4 |
| P10 Scrolling body | No new widget now. Use the existing controller when a body is changed | As files are touched |
| P12 Arrange and Delete | Yes | 1 |
| P13 Swatch button, P15 Settings navigation | Yes | 3 |
| P8 Block surface, P14 Color tracks, P16 to P18 | Not worth doing for themes | Deferred |

## Main finding

Text, outlined, filled and icon buttons are themed in `theme/starless.dart:232-262`. Menus, dialogs and input borders are not,
so wrappers and features restate them. `starless.dart` sets no `dialogTheme`, `menuTheme`, `menuButtonTheme`,
`sliderTheme`, `switchTheme`, `progressIndicatorTheme` or `scrollbarTheme`; its `inputDecorationTheme` (269-271) sets only the hint color.
Filling the first gaps (P1-P5) gives more theme leverage than any new widget.

## Proposals, by value

### P1. One interaction fill and one selection outline
**Impact High. Complexity Small ↓. About -35 / +18.**

Fill copies (pressed → `surfacePressed`; hovered or focused → `surfaceHover`; otherwise transparent):
- Identical: `menu_surface.dart:48-54`, `context_menu.dart:213-219`, `library/widgets/file_tree_popup.dart:358-364`
- Same plus a disabled case: `theme/starless.dart:294-301`
- Same plus highlighted/selected: `select.dart:123-131`
- Partial: `select.dart:82-89` (no focus, idle is `surface`), `settings/settings_dialog.dart:307-309` (three ink colors by hand)

Outline copies (selected → accent, width 2; otherwise 1px border):
- `surface.dart:54`, `glass_surface.dart:38-40` (idle is `glassBorder`)
- `canvas/editor/elements/text/text_element_view.dart:151-155`, `canvas/editor/elements/code/code_element_view.dart:423-429` (these also have a no-border state)
- `canvas/editor/elements/media/media_element_view.dart:467-470`, `:541`

**Target:** in `theme/theme.dart`, a `WidgetStateProperty<Color> interactionFill` getter and a `BorderSide outline({required bool selected, Color? idle})` method on `BColors`. Callers keep their own disabled, highlighted and no-border cases.
**Risk:** none if values stay the same. Some callers use the fill as `backgroundColor`, others as `overlayColor`; keep that as is.
**Tests:** `test/ui/glass_surfaces_test.dart` covers menus and selects by behavior. Colors have no test, by project policy.

### P2. `dialogTheme`
**Impact High. Complexity Small ↓. About -10 / +8.**

- `surface_dialog.dart:61-65` and `library/widgets/canvas_file_picker.dart:260-263` both set transparent, elevation 0, inset 16. The first also clears `surfaceTintColor`.
- `showScaleDialog` already reads `DialogTheme.barrierColor` (`surface_dialog.dart:19-23`), but the theme sets none, so it falls back to `Colors.black54`. Only Settings passes the `scrim` token (`canvas/editor/canvas_page.dart:130`).

**Target:** `ThemeData.dialogTheme` with background, elevation, inset and `barrierColor: colors.scrim`. Drop the local values.
**Keep:** the transparent barriers for Find (`canvas_page.dart:155`), the library (`app/workspace.dart:294`) and Explorer (`app/shared_canvas.dart:128`) are deliberate overrides.
**Visible change:** confirm, commit and import dialogs move from black54 to `scrim` (`0x80000000` dark, `0x52201c1a` light).
**Risk:** any future raw `Dialog` is transparent by default and must supply a `Surface`.
**Tests:** `test/app/app_test.dart:51-63` (Settings barrier equals `scrim`), `test/app/workspace_handoff_test.dart:123` (library barrier stays transparent).

### P3. `menuButtonTheme`
**Impact High. Complexity Small to Medium ↓. About -45 / +25. After P1.**

Copies: `menuItemStyle` (`menu_surface.dart:31-56`) and `_selectOptionStyle` (`select.dart:115-143`).
- **Shared:** `radiusSmall` shape, body text, shrink-wrap target, left alignment, P1 fill.
- **Differ:** padding 10/8 vs 12/`_selectOptionVerticalPadding`; minimum height 34 vs 32; destructive vs selected/highlighted; feedback as overlay vs background.
- **Side effects today:**
  - Select options set no `overlayColor`, so Material's default 8-10% tint is painted on top of the background (matches the select item in the backlog audit).
  - `menuItemStyle` uses `textMuted` as foreground so shortcuts look muted. Labels then need explicit colors (`context_menu.dart:123-132`), and `github/github_sync_settings.dart:186-190` overrides it back.
  - `labeled_switch.dart:53-64` calls `menuItemStyle` just to borrow its minimum size and shape.

**Target:** base style in `ThemeData.menuButtonTheme` with a `textPrimary` foreground. Callers keep only destructive, selected or highlighted. `ContextMenu` must also keep its muted foreground and explicit label color: `MenuItemButton` draws the `shortcut` itself (`context_menu.dart:146`) in the button foreground, so there is no separate shortcut color to set.
**Framework trap:** `MenuItemButton` merges styles one whole property at a time, then builds a `TextButton`. A resolver that returns null for a state therefore falls through to `textButtonTheme`, not `menuButtonTheme`. Overrides must resolve every state.
**Optional:** move the constants in `menuShellStyle` (`menu_surface.dart:14-27`) to `menuTheme`; five call sites would keep only width and alignment (`select.dart:340,570`, `context_menu.dart:137,186`, `github_sync_settings.dart:195`). They are structural, so this has little theming value.
**Tests:** `test/ui/glass_surfaces_test.dart`, `test/canvas/editor/canvas_arrange_test.dart:609-670` (menu geometry), `test/canvas/editor/elements/code/code_language_picker_test.dart`, `test/theme/fonts_test.dart`. Unifying padding or height may move the geometry assertions.

### P4. Select trigger built on the button theme, plus shared anchor code
**Impact High. Complexity Medium ↓. About -75 / +40. After P1.**

- `_selectTriggerStyle` (`select.dart:72-113`) restates `radiusMedium`, body text, 16/6 padding, shrink-wrap and the transparent overlay from `starless.dart:203-205,232-238,289-306`.
- **Really different:** idle fill `surface`, fixed width, left alignment, border, compact size (32 high, padding 8), a 0.38-alpha disabled look, and no focus feedback (listed in the backlog audit).
- `_SelectState` and `_SearchableSelectState` duplicate the controller, trigger key, focus node, `_enabled`, `_triggerWidth`, close-on-disable and `MenuAnchor` setup: `select.dart:260-273,292-294,333-357` and `409-411,430,446-449,462-464,563-573,651-662`.
- `Select.showBorder` (244, 251) is passed by no caller. `SearchableSelect.showBorder` has one (`code_element_view.dart:292`), and `select.dart:560` treats it as "compact".

**Target:**
1. Keep `TextButton` and pass only the real differences. For normal buttons a null resolver result does fall through to the theme per state, so the fill can return `surface` when idle or disabled and null otherwise. This also adds the missing focus fill.
2. A private `_SelectAnchor` in `select.dart` that owns the controller, key, focus node, trigger and close-on-disable. It takes `label`, `enabled`, `onOpen`, `menuChildren` and width.
3. Delete `Select.showBorder`; rename the other to `compact`.

**Risks:** focus return on close, menu width following the trigger, menu closing when disabled.
**Tests:** `glass_surfaces_test.dart` select cases. Line 137 casts the trigger to `TextButton`, another reason to keep that type. Also the language picker and font tests.

### P5. Input border and fill in `inputDecorationTheme`
**Impact High. Complexity Small to Medium ↓. About -28 / +15.**

- `select.dart:597-615` and `color_picker.dart:280-297` share `isDense`, filled, `surface` fill, `borderSubtle` enabled border and 2px `focusRing` focused border.
- **Differ:** `radiusSmall` vs `radiusMedium`; padding 12/8 vs 8/7; `counterText`. The select's hint color repeats the theme's.
- Unstyled fields fall back to Material's underline: `canvas/editor/widgets/canvas_find_dialog.dart:197`, `github/github_commit_dialog.dart:51`, `publishing/publishing_settings_native.dart:207`.

**Target:** put `fillColor` and one state-resolving `border` (`WidgetStateInputBorder.resolveWith`) in the theme. Keep `filled: true`, density and padding local.
**Do not** set `enabledBorder`, `focusedBorder` or `filled` in the theme. These borderless fields set only `border: none` and would gain a frame or fill: `media_element_view.dart:689`, `text_markdown_editor.dart:147`, `block_title_tab.dart:151`, `pdf_reader.dart:218`, `canvas_file_picker.dart:290`. A theme-level `border` is safe, because their local value wins.
**Risks:**
- The resolver must cover error, focused-error and disabled states.
- `media_element_view.dart:101-112` measures text using theme hint style and density, so leave those two unchanged.

**Visible change:** the three underlined fields become outlined, and one of the two radii changes. Owner decision.
**Tests:** `test/github/github_commit_dialog_test.dart` (validation), `test/canvas/editor/canvas_find_test.dart`, color picker cases in `shape_element_test.dart`. None checks field appearance.

### P6. Dialog scaffold
**Impact High. Complexity Small ↓ (commit), Medium (import). About -60 / +15. After P2.**

Copies of the `SurfaceConfirmationDialog` layout (`surface_dialog.dart:84-120`): `github_commit_dialog.dart:28-74` and `github_import_dialog.dart:47-107`.
- **Shared:** 280-560 width, flexible scrolling body with 24/24/24/16 padding, 16 gap below the title, right-aligned `OverflowBar` in 24/0/24/16.
- **Commit differs, apparently by drift:** 14px `titleLarge` instead of the title token, no `namesRoute`, no 8px action spacing.
- **Import differs on purpose:** close button beside the title, destination subtitle, no footer and 24 bottom padding while saving.
- **Both differ:** no `IntrinsicWidth`, so they fill to 560 while confirmations shrink to their content.

**Target:**
- Commit: use `SurfaceConfirmationDialog` as it is. `publishing_settings_native.dart:191-224` already puts a `Form` in it.
- Import: add an optional `onClose`/header action and hide the footer when `actions` is empty. It has one consumer, so do this only if the owner accepts that parameter; otherwise leave import separate.

**Risk:** the commit dialog may become narrower. Import must keep its key on `SurfaceDialog`, which `test/app/github_workspace_test.dart:1368` looks up.
**Tests:** `github_commit_dialog_test.dart`, `github_workspace_test.dart`, `glass_surfaces_test.dart` from 438, `test/settings/publishing_settings_test.dart:98-160`.

### P7. Tool setting row and background select
**Impact Medium to High. Complexity Small ↓. About -85 / +45.**

Label (`typo.label`), 6 gap, control, 10 gap to the next row, written by hand in:
- `canvas/editor/elements/shape/shape_tool_settings.dart:68,88,98-124,132,182,186,194`
- `canvas/editor/elements/text/text_tool_settings.dart:55,59,67,77`
- `canvas/editor/elements/arrow/arrow_tool_settings.dart:39`, `pen/pen_tool_settings.dart:45`, `code/code_tool_settings.dart:36`
- `canvas/editor/widgets/stroke_settings.dart:39,48`

**Differ:** slider rows have no 6 gap; Fill has a trailing button; columns use start or stretch alignment.
**Target:** `ToolSetting({required String label, Widget? trailing, required Widget child})` in `canvas/editor/widgets`, with parent columns using `spacing: 10`. For sliders, the clean fix is to take the 6 gap out of the slider's own height; confirm that visually.
**Also:** the same three `BlockBackgroundKind` options appear in `text_tool_settings.dart:79-88` and `code_tool_settings.dart:38-47`. Add `BlockBackgroundSelect` beside `CanvasFontSizeSelect` (`canvas_font_controls.dart:13`).
**Risk:** stretch alignment changes the width some controls receive.
**Tests:** text, shape, pen, arrow and code element tests drive these controls by key. Keep the keys on the controls.

### P8. Transparent/card/glass block surface
**Impact Medium to High. Complexity Medium. About -45 / +40. After P1; coordinate with the canvas-content audit.**

- Text: `text_element_view.dart:139-169`. Code: `code_element_view.dart:354-374` with helpers at `418-429`.
- **Shared:** glass uses `GlassSurface`; otherwise `Material` with the same selected color, card fill, elevation, shadow and outline rules.
- **Differ:** `radiusLarge` vs `radiusMedium`; clip none vs antiAlias; transparent outline shown when `editing` vs `active`.
- Code's radius must match the title tab cutout (`block_title_tab.dart:83,91,97`).

**Target:** `BlockSurface({background, selected, showOutline, blurEnabled, borderRadius, child})` in `canvas/editor/widgets`. Drop `borderRadius` if the owner picks one block radius.
**Risk:** antiAlias clipping could cut off text overflow or handles in text blocks. Settle this before merging.
**Tests:** `text_element_test.dart`, `code_interaction_test.dart`, selective canvas glass test.

### P9. `showConfirmation`
**Impact Medium. Complexity Small ↓. About -30 / +20. Needs a button decision.**

- `app/workspace.dart:459-479`, `canvas_file_picker.dart:215-226`, `publishing_settings_native.dart:170-182`: `showScaleDialog<bool>`, Cancel, confirm, null treated as false.
- **Differ:** the confirm button is `TextButton`, `TextButton`, `FilledButton`. Cancel returns false, false, null, with the same result.

**Target:** `Future<bool> showConfirmation(context, {title, content, confirmLabel})` in `surface_dialog.dart`.
**Depends on** "App-wide button styling" (`docs/backlog.md:106`); do not add an emphasis parameter to avoid that decision.
**Tests:** `publishing_settings_test.dart:119` expects `FilledButton`; `test/app/workspace_transfer_test.dart` covers overwrite.

### P10. Smooth-scrolling panel body
**Impact Medium. Complexity Small. About -20 / +20.**

- `AnimatedPrimaryScrollController` around a primary `SingleChildScrollView`, differing only in padding: `menu_surface.dart:82-88`, `file_tree_popup.dart:253-262`, `canvas_outline_panel.dart:180-189`, `tool_options.dart:48-54`.
- Plain scroll views that miss it: `surface_dialog.dart:96`, `settings_dialog.dart:193,212`, `github_commit_dialog.dart:35`, `github_import_dialog.dart:55`.

**Target:** `PanelScrollView({padding, child})` in `ui/common`. Keep `PointerScrollBoundary` separate, because its scope differs: the outline also wraps its header and the modal file tree has none.
**Value:** little for theming. It fixes `docs/backlog.md:126-129` in one place.
**Tests:** `tool_options_test.dart`, `file_tree_popup_test.dart:140-161`, `canvas_outline_panel_test.dart:194`, `settings_dialog_test.dart:307`.

### P11. Inline status text
**Impact Medium. Complexity Small. About -15 / +10.**

- `_InlineStatus` (`settings_dialog.dart:565-585`): top 8, body, red or secondary, live region.
- `_status` (`github_sync_settings.dart:262-268`): top 4, `bodySmall`, live region; errors look like normal text (84-85).
- `publishing_settings_native.dart:61,80,107`: plain `Text`, no live region.

**Target:** move `_InlineStatus` to `ui/common/inline_status.dart` with its current two options.
**Visible change:** GitHub errors turn red and grow slightly. Publishing status becomes announced to screen readers.
**Tests:** GitHub and publishing tests find messages by text, so they should still pass.

### P12. Element Arrange and Delete controls bypass `IconButton`
**Impact Medium. Complexity Small ↓. About -35 / +20.**

- `canvas/editor/widgets/element_transform_controls.dart:74-97` and `113-135` build buttons from `MouseRegion`, `Semantics` and `GestureDetector`. Lock, between them (`98-112`), uses `IconButton`.
- They have no hover, focus or keyboard behavior. No primitive is missing.

**Target:** `IconButton` for both. Keep the `Builder` that supplies Arrange's bounds.
**Risks:** focus may leave an open editor on click, and semantics labels must stay (`Delete text block`). The interrupted-press bug at `docs/backlog.md:27` is in these controls; fix it separately or together, but do not hide it. Check ADR 0016 (one gesture per press).
**Tests:** `element_controls_test.dart`, `canvas_arrange_test.dart:38`. Nothing covers keeping the editor open while clicking, so add that check.

### P13. Color swatch button
**Impact Medium. Complexity Small. About -35 / +28.**

- Circular 32px `IconButton`: `color_picker.dart:54-62` (preset), `85-95` (expand), `shape_tool_settings.dart:103-119` (No fill).
- **Differ:** the selected ring is an inner border for presets (66) but the button's `side` for No fill (112-115), which replaces any focus border.

**Target:** `SwatchButton({selected, tooltip, onPressed, child})` in `color_picker.dart`, drawing the ring one way.
**Tests:** `shape_element_test.dart:678,691`, `pen_element_test.dart:95,141`. The pen test reads the nearest `Semantics` ancestor of a preset (`134-145`), so the wrapper order matters.

### P14. Hue and alpha tracks
**Impact Low to Medium. Complexity Small ↓. About -85 / +50.**

- `_HuePicker` (`color_picker.dart:409-447`) and `_AlphaPicker` (`449-493`) have the same structure; so do `_HuePainter` (`542-581`) and `_AlphaPainter` (`583-624`).
- **Differ:** range, step, value text and what is painted in the track.

**Target:** one private track widget and painter in the same file.
**Tests:** `text_element_test.dart:1046`, `shape_element_test.dart:185,672`, `pen_element_test.dart:94`.

### P15. Settings navigation item
**Impact Low to Medium. Complexity Small ↓. About -10. After P1.**

`settings_dialog.dart:300-330` builds a selectable row from `Material` and `InkWell` with manual colors. Use a themed `TextButton` with a selected fill, as Find rows do (`canvas_find_dialog.dart:217-222`).
**Tests:** `settings_dialog_test.dart`. `github_workspace_test.dart:1171` finds this item through `InkWell`; a `TextButton` still contains one.

### P16. Active-control switcher
**Impact Low to Medium. Complexity Small ↓. About -55 / +30.**

- 260/180ms ease-out fade and 0.94 scale: `text_element_view.dart:116-132,186-195`, `media_element_view.dart:480-501`, `canvas/editor/canvas_view.dart:2107-2114` with its transition helper.
- **Differ:** scale origin (bottom right vs center left) and stack alignment in `canvas_view`.

**Target:** a small canvas widget taking `alignment` and `child`. Exclude slide or size animations (tool options, code title, color picker).
**Theming value:** only if motion becomes a theme token.

### P17. Small cleanups
**Impact Low. Complexity Small ↓. About -45 / +10.**

- `ui/common/resize_icon.dart` has one production consumer, `resize_handle.dart:47,51`. Fold it in.
- `ui/common/icon_drag.dart` is used only by canvas code. Its `createGestures` is always passed in production (`element_transform_controls.dart:54,62`), so make it required and move the file to `canvas/editor/widgets`.
- `ui/common/retained_scroll_controller.dart` is used only by text, code and shape resources. Move it and its test.
- `FileTreeDropPosition` (`file_tree_popup.dart:18-28`) copies `TreeDropPosition` one to one. Delete it; `canvas_file_picker.dart`, one preview and one test also refer to it.
- `discrete_slider.dart:9-11` defaults to stroke limits. Make them required and pass them from stroke settings.
- `Tooltip` + `ToolbarButton` pairs (`canvas_tool_button.dart:23-32`, `shape_tool_settings.dart:73-84`, `arrow_tool_settings.dart:44-52`) could use a `tooltip` parameter.

### P18. Body-drag bookkeeping (not styling)
**Impact Low. Complexity Medium ↓. About -60 / +25.**

The previous-position/delta code repeats in `shape_element_view.dart:129-140`, `pen_element_view.dart:55-66`, `arrow_element_view.dart:58-69`, `frame_element_view.dart:130-138`, `text_markdown_preview.dart:117-127` and `media_element_view.dart:436-451,752-763`. `CanvasBodyGesture` (`canvas_press.dart:55`) could report deltas. Frame has no cancel handler and is conditional on the tool. Input-sensitive and no help for themes: do it only when next changing gestures.

## Component themes or wrappers?

| Role | Verdict |
|---|---|
| Dialog shell and scrim | Theme (P2); wrapper keeps `Surface` and layout |
| Menu items | Theme (P3); wrapper keeps glass surface and scrolling |
| Inputs | Theme for border and fill (P5); density stays local |
| Progress indicators | Theme for color and stroke: `github_import_dialog.dart:125-132` and `ui/common/notifications.dart:425-433` set both by hand |
| Scrollbars | Theme, if they are to be styled: `text_element_view.dart:90`, `pdf_reader.dart:156` use the default |
| Slider | Keep in `discrete_slider.dart:64-87`. It is the only slider, reads tokens and needs custom shapes |
| Switch | Keep in `labeled_switch.dart:70-101`. It is custom painted, so `switchTheme` would do nothing |

## Large files

- `select.dart` (679): P3 and P4 reduce it. The two selects belong together.
- `color_picker.dart` (647): remove duplicates first (P13, P14). No split needed.
- `settings_dialog.dart` (585): P11 and P15 take pieces out. No split for size alone.
- `notifications.dart` (482): state and view share private types; splitting would only add public API.

## Leave separate

- **`Surface` and `GlassSurface`:** glass is also a per-block user choice, whatever the app surface style.
- **`MenuSurface`, `SurfaceDialog`, `SurfaceIconButton`:** thin role wrappers over `Surface`, not copies.
- **`ContextMenu` and `Select`:** actions and submenus vs choosing a value. Share the item theme only.
- **`Select` and `SearchableSelect`:** real focus nodes vs a highlighted lazy list. Share the anchor only.
- **File tree and outline rows:** already share `TreeDropRow`; selection, keyboard and click behavior differ.
- **Find and searchable-select navigation:** Find handles async results and tracks rows by identity.
- **`CanvasOutlineDropPosition` and `TreeDropPosition`:** the first is a document type and must not depend on UI.
- **Element and preview painters:** already share the paint functions that matter.
- **Settings, Find and file picker bodies:** fixed panels, not action dialogs.
- **GitHub and publishing commit fields:** different validation rules.
- **PDF toolbar zoom and `ZoomControl`:** different targets and semantics.
- **Close buttons:** already share `BSizes.compactIconButtonStyle`.
- **GitHub access menu trigger** (`github_sync_settings.dart:215-247`): similar keyboard handling to select, but one consumer. Revisit after P4.

## Suggested order

1. **P1** theme helpers
2. **P2** dialog theme
3. **P3** menu item theme (needs P1)
4. **P4** select trigger and anchor (needs P1; easier after P3, same file)
5. **P5** inputs (after the owner picks a radius and accepts outlined fields)
6. **P6**, then **P9** dialogs (P6 needs P2; P9 needs the button decision)
7. **P7** tool settings
8. **P10**, **P11** scrolling and status
9. **P12**, **P13**, **P15** controls (P15 needs P1)
10. **P8** block surface (needs P1 and the radius decision)
11. **P14**, **P16**, **P17** cleanup; **P18** only with gesture work

**Owner decisions:** outlined fields and their radius (P5), confirm button emphasis (P9), one block radius (P8), import header parameter (P6).

## For other audits

- `canvas/editor/elements/frame/frame_preview.dart:17` uses a constant canvas color.
- `canvas/editor/canvas_view.dart:2417` hardcodes a radius of 24.
- `color_picker.dart:12-13,250,638` hardcodes radii, white and black.
- The opaque selected row in `file_tree_popup.dart:365-375` probably covers hover and press feedback.
- Find's selected row uses `accentSubtle` (`canvas_find_dialog.dart:221`); file tree and settings use `accentSoft`.
- Close icons mix Lucide and Material (`canvas_outline_panel.dart:172`, `notifications.dart:463`).

## Related documents

`docs/backlog.md` (43-78, 106-110, 126-129) and `docs/research/ui-consistency-audit.md` already track several visible symptoms of P3, P4, P9, P10, P13 and P15. The audit is older and its line numbers are stale.
