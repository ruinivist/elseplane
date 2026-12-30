# Elseplane design direction

Design review of 445e4b9. This is a proposal for the plan. Accepted behavior still governs until a change is agreed and documented. References use the five report numbers and their finding IDs. ↓ means likely net code removal.

**Keep the quiet type and the compact tools. Make the three questions a user asks answerable at once.** Which file is open? Which row is under the pointer? Which one will Enter open? In Explorer those can be three different rows. The open file keeps its small bar, the pointer gets a neutral wash and the keyboard gets a precise outline. Carry that distinction throughout Elseplane.

I reviewed the six comparison images, all four canvas images, the individual state captures and contact sheets, the five audits, theme and widget sources, commit 37c287c, the UI and ownership contracts, interaction and surface specs, and button research. The Light canvas examples have blue prose and brown outlines. They illustrate layout and hierarchy, but cannot establish contrast for the default White preset.

## Owner decisions after this review

These replace the matching advice below. The [themes plan](../../archive/themes.md)
is current.

| Section | This document says | Decision |
| --- | --- | --- |
| §1 States | Hover and press mix in `text` at 12% and 18%, current mixes in `accent` at 18%, 24% and 30% | Mix in `accent` for all of them, 16% and 24% in dark themes, 10% and 16% in light ones. The current item takes the stronger step when hovered or pressed. Starless Dark on Glass sets today's exact colors instead: hover `#30363F`, press `#38414C`, current `#252F3B`, current while hovered `#303D4D`. The figures in the §1 table no longer apply |
| §1 Tools | A 3 × 16 px line under the active tool | 8 × 2 px |
| §3, §4 Fields and backdrop | Recommended, pending a taste check | Accepted |
| §5 Icons | Lucide for Delete | Keep the Material trash icon for Delete, in every place |
| §6 Glass | Try a 90% tint | Keep today's 60% and 48%. The figures for Glass over white or black no longer apply. Over those extremes, normal text is 2.03 in Dark and 3.94 in Light, and secondary text is 1.59 and 1.56 |
| §7 Older canvases | Keep their colors as exact values if they are accepted | They are not accepted. Example files are updated by hand |
| §8 Stage 7 | JSON themes | Not planned for now |

## 1. Keep the current marker, change the background on interaction

**Medium** · 1 §3, §5–7 · 2 N1–4, N10, N12 · 3 P1, P3–4, P12–13, P15 · 4 #5–7

Use a single state rule for the whole hit area. Every enabled control has a base, at most one interaction fill, and an independent focus cue. This avoids both the extra Material layer in the dropdown and the opaque current file covering feedback.

| State | Appearance |
| --- | --- |
| Rest | Transparent over the local surface. Use `text` for labels, `secondary` for secondary information and ordinary icons. Retain a field, filled button or swatch's own base. |
| Hover / press | Blend `text` over the local surface at **12% / 18%**. Press wins until release or cancellation. Promote active labels and shortcut text to `strong`. Keep destructive labels in `danger`. No ripple, flash, scale or second overlay. |
| Current / current + hover / current + press | Blend `accent` over the same base at **18% / 24% / 30%**. Choose one strength directly. Keep `strong` labels, the `indicator` marker and selected semantics in all three. |
| Keyboard focus | **2 px** continuous `focus` stroke, inside the control perimeter. Keep the underlying fill and marker. For filled buttons draw the inset stroke in `onAction` or `onDanger`. No layout change. |
| Disabled | Suppress hover, press and activation. Draw all parts including arrows at `disabled` (60% `text` over base), with `inset` for formerly filled buttons. Keep the current marker shape in disabled ink if applicable. Preserve toggle position and actual swatch colors. Keep explanatory text in `secondary`. |

- **Settings, Explorer, Find** use Explorer's existing 3 px leading bar, shortened to leave 4 px at either end, inside the row with space for focus. Keep it on the open file while arrows move focus elsewhere. Find's bar follows the current result while the query field retains input. Clear the active treatment on stale results. Outline is a jump list. Give its rows the same hover, press and focus, without inventing a persistent current block.
- **Dropdowns** use a trailing 16 px check in a reserved column for the committed value. Arrow navigation outlines the candidate, including a searchable list's virtual highlight while the caret stays in search. Keep the check until commit. **Command menus** have no current item except genuine settings such as Auto, which already has a switch. Use the same hover and press. Preserve first-enabled menu focus and existing dismissal rules.
- **Tools** keep their icon, tinted tile and a 3 × 16 px horizontal indicator centered near the bottom, separated from the focus perimeter. **Swatches and No fill** use a 2 px circular `indicator` around the sample, with a gap to the outer rounded-square keyboard outline. Apply neutral hover and press only to the well around the sample. Never recolor the sample. Keep toggles indicated by thumb position, focus on the whole switch row and a keyboard outline around a slider thumb. Include the title and select triggers.
- **Arrange, Lock and Delete** use ordinary icon-button feedback. Keep the measured Arrange anchor, accessible names and existing gesture ownership. Move and Rotate remain drag affordances. Where controls float over arbitrary imagery, give them a local surface backing for reliable contrast. Keep object activation, selection, text editing, drop targets and keyboard focus independent.

**Why revisit 37c287c?** It removed unconditional focused borders. The earlier button research explicitly wanted keyboard traversal to stay visible, and the backlog still calls for that. Use focus-visible behavior for keyboard navigation and assistive focus, including keyboard-opened menus, never a ring merely because a pointer opened a dialog. Preserve actual focus through pointer hover. A text field always shows editing focus. I disagree with 2 N2 and 3 P1 on equating focus with hover. Neither a faint wash nor a full bright fill identifies the keyboard target in a busy row. The screenshot of a highlighted Cancel also shows why visual focus must be independent of emphasis.

### Numerical check for the four combinations

All ratios here and below are calculated WCAG relative luminance ratios, rounded to two decimals after blending sRGB channels to nearest 8-bit values. Use the local painted surface as the background, including transparency. These are design calculations, not pixels sampled from a prototype. Target ≥4.5:1 for enabled text and ≥3:1 for necessary marks, boundaries and focus. Hover contrast against rest is a design comparison, not a text or focus threshold.

| Proposed panel base | Hover / press vs rest | Current / hovered / pressed vs rest | Lowest strong label / indicator across states |
| --- | --- | --- | --- |
| Dark Glass over canvas `#1E2228` | 1.27 / 1.47 | 1.35 / 1.52 / 1.70 | 6.10 / 4.49 |
| Dark Solid raised `#2B3038` | 1.27 / 1.44 | 1.35 / 1.48 / 1.65 | 5.22 / 3.84 |
| Light Glass over canvas `#FDFCFB` | 1.27 / 1.44 | 1.31 / 1.45 / 1.60 | 10.31 / 4.13 |
| Light Solid raised `#FFFEFD` | 1.27 / 1.45 | 1.31 / 1.44 / 1.61 | 10.43 / 4.17 |
| Dark Glass over white `#35393E` | 1.27 / 1.43 | 1.32 / 1.45 / 1.59 | 4.75 / 3.49 |
| Light Glass over black `#E4E3E2` | 1.26 / 1.43 | 1.28 / 1.41 / 1.53 | 8.60 / 3.44 |

Dark Solid hover rises from 1.09 to 1.27. The marker does the important work even when a pressed neighbor has a stronger fill. On Glass over the proposed scrims, hover is 1.28 Dark and 1.27 Light. The minimum indicator contrast there is 4.56 and 3.92 respectively.

## 2. Give the next action one clear place

**Medium ↓** · 2 N5, N7 · 3 P2, P6, P9 · 4 #3, #5 · 5 F3

Use **36 px minimum actual height**, 16 px horizontal padding, 8 px radius, 13/18 semibold and no elevation for all text actions. Use standard density locally so desktop cannot shrink a 36 px minimum to 28. Allow growth with text scaling. Pair actions at the trailing edge with 8 px gaps, wrapping onto separate lines if needed. Preserve the toolbar's measured footprint when changing density.

| Role | Use | Paint |
| --- | --- | --- |
| Primary | One next step per group, such as Connect, Commit, Retry or an import without replacements | `action` and `onAction` |
| Secondary | Equally weighted choices such as the three Data actions | 1 px `controlBorder`, transparent, `text` |
| Quiet | Cancel, Close, utility actions, title Commit | Transparent, `text` or `secondary` icon |
| Destructive | Delete and overwrite commands use quiet danger ink. The last action that confirms loss uses the only filled button. | `danger` for quiet actions, `dangerFill` and `onDanger` for confirmation |

Keep Starless Light's warm accent for selection and links. Echo Dark's slate in the Light primary and reserve cranberry for danger. Light's identical primary and destructive colors were **1.00:1** apart. The new colors still have similar luminance, so wording and placement carry meaning even without hue. Blend filled buttons toward their own foreground by 6% on hover and 12% on press.

| Fill / foreground | Rest | Hover | Press |
| --- | ---: | ---: | ---: |
| Dark action `#879DB8` / `#16191E` | 6.33 | 5.74 | 5.18 |
| Dark danger `#D09A9A` / `#16191E` | 7.36 | 6.63 | 6.00 |
| Light action `#385875` / `#FFFFFF` | 7.44 | 6.38 | 5.48 |
| Light danger `#91163B` / `#FFFFFF` | 8.82 | 7.84 | 6.92 |

Even pressed, these fills contrast against the adverse Glass bases by 3.42, 3.96, 4.28 and 5.40 respectively.

**Confirmations** name the object or consequence in the title, explain what will be lost, show paths where relevant, then quiet Cancel followed by filled Delete, Overwrite and import or Overwrite mirror. Keep GitHub's specified **Import canvases** wording and change to destructive emphasis only when there are replacements. Keep **Enable mirror** primary. The native confirmation helper serves both, so 3 P9 cannot assume all callers are destructive. Keep undoable canvas Delete immediate.

**Initially focus the dialog itself. Neither button gets automatic focus.** Enter on open does nothing. First Tab in a plain confirmation lands on Cancel, subsequent Tab on the explicit verb. Escape cancels where permitted. Restore focus to the invoker when it survives. This follows GitHub import's existing rule across phases. A form opens in its field. Keep the fixed GitHub Close slot disabled while saving, with no Cancel, Escape or outside dismissal. Outside dismissal remains unavailable in every GitHub import phase.

## 3. Box stand-alone fields, preserve inline editing

**Small ↓** · 1 §4, §7–8 · 2 N6–7, N9 · 3 P4–5, P11 · 4 #7

**Owner taste check immediately before implementation. Recommend yes.** In the comparison image, the repository search, Find and hex field look like three products. Use one recognizable field for search, forms, hex and ordinary selects.

- Minimum 36 px, radius 8, horizontal inset 12, single-line text 13/18, solid `surface` fill. Match select label alignment. Keep 32 px for genuinely compact controls such as hex and the title language picker. Grow for scaled or multiline text.
- Persistent 13/18 semibold label 4 px above forms. Give search a short hint and a persistent accessible name supplied by the heading or search context. Keep the name when the hint disappears. No floating micro-label. Use `secondary` for hints.
- Resting 1 px `controlBorder`, hover 1 px `secondary`, focus 2 px `focus` with no shift. Error uses a 1 px `danger` border plus a specific, announced message 4 px below. Focused error retains the message and gains a 2 px focus stroke separated from the error edge by a 1 px surface gap. Use the same disabled rule for text, icon and arrow.
- Keep raw Markdown, code, shape labels, title tabs, media URL, PDF page number, file rename and the compact language picker borderless. Follow 3 P5's scoped decoration approach. A global fill or individual global state borders can leak through a local borderless choice. Keep the editor's caret and selection visible.

## 4. Give surfaces a shared frame and keep their jobs distinct

**Medium ↓** · 1 §1, §9–10 · 2 N9–11, N18 · 3 P2, P6, P9–11 · 4 #7–8, §5

**Owner taste check immediately before implementation. Recommend one live theme scrim for dimmed dialogs.** Keep Dark black at 128/255 and Light `#201C1A` at 82/255. Dimmed plain canvas vs undimmed is 1.11 Dark and 2.01 Light. The scrim directs attention, it cannot carry the panel boundary alone. Settings must update its already-open barrier immediately on theme change. Setting a route default only at open misses this. Amend the accepted surface spec first. Explorer, its shared version and Find stay clear. Outline stays nonmodal. Preserve all dismissal policies.

- Action dialogs retain the 16 px viewport inset and available-width-clamped 280–560 range. Use 24 px top and sides, 16 px title-to-body, 16 px before actions and 16 px below. Use 24 px bottom without actions. Keep forms and import wide, short confirmations content-sized. Long lists scroll above fixed actions. Title is 13/18 semibold with an announced route name. Use 8 px before a destination subtitle.
- Use a quiet 32 px Close target with an 18 px Lucide X in Settings, Explorer, Outline, Find and phased import. Keep short confirmations and commit forms free of duplicate Close when Cancel is present. Keep the compact Settings section navigation instead of adding a redundant page banner. Give Explorer a small title in the spare header space, keeping actions accessible at narrow widths. Move the shared Explorer note into its body. Keep Find's focused query visible.
- Use radius 10 for panels and dialogs, 8 for menus. Keep 16 px Settings navigation and Find padding, 12 px tool panel padding, 8 px tree gutters and 4 px menu insets. One existing Surface supplies the border, shadow or Glass halo. Do not make every raw dialog globally transparent. Keep the PDF toolbar opaque.
- Keep local errors with recovery inside the panel, including an Explorer save failure inside its fixed frame. Use 13/18 `danger`, 8 px above, live announcement. Keep routine status in `secondary`. Respect the notification spec for workspace events, muted icons and persistent warnings. Avoid announcing the same event twice.

## 5. Keep a short, fixed scale

**Small ↓** · 1 §2, §4–5, §9, §11–12 · 2 N7–8, N10, N12, N14–17 · 3 P3, P7, P16 · 4 #9, #11

The canvas already has strong hierarchy. Reserve the changes for repeated interface roles so theme switches cannot reflow a document or move controls.

| Dimension | Decision in logical pixels unless noted |
| --- | --- |
| Type | JetBrains Mono. Caption and tooltip 12/16 regular. Body and menu rows 13/18 regular. Labels, buttons, panel and dialog titles 13/18 semibold. Retain the existing 20/26 semibold heading where already used. Weights 400 and 600. Keep code 14/1.4 and saved Markdown scaling separate. |
| Spacing | 4, 8, 12, 16, 24. Respect the existing compact 6 px label gap and 10 px between tool options as local layout. Align switches to that label edge and use regular weight in menus. |
| Corners | 4 for list highlights and tooltips, 8 for controls and menus, 10 for outer panels. Preserve circles, pills and measured title cutouts. Strokes 1 for edges and 2 for focus and selection. |
| Heights | 32 compact including tree rows, header icons and swatches. 36 standard including menus, options and form actions. 40 for the main tool strip, transform and zoom actions at desktop density. Keep larger touch targets and scaled text. Use measured extents consistently for keyboard scrolling. |
| Icons | Lucide, 16 for menus, checkmarks and disclosure, 18 for ordinary actions including Close, Delete and zoom. Keep genuine logos, content illustrations and drawn geometry. Match the chevron in submenus. |
| Motion | Instant theme changes and press/focus feedback. 150 ms for small controls and the existing dialog scale 0.94 → 1, ease-out. 260 in / 180 out, ease-out cubic for existing larger reveals and anchored URL motion. Keep the appropriate origin and motion type. Respect reduced motion. Preserve full blur on every visible frame, independently animated barrier, equal timing in both styles. No surface fade. |

Use full-row feedback and leading disclosure in both trees, 16 px per nesting level, with a separate branch hit area in Outline. Moving a branch button must preserve its own focus and must never jump. Keep Outline's editor focus on pointer interaction. Use 12 px horizontal menu padding and size Arrange to fit its longest label plus shortcut and icon at normal scale, bounded by the viewport. Allow wrapping when constrained. Keep existing scrolling containment. No global motion or copy rewrite is needed to achieve this.

## 6. Give authors eight purposeful inputs and check the resolved theme

**Medium** · 1 §3, §5–7, §10 · 2 N2–5, N11 · 4 #1–12, §§3–5 · 5 F3, F5, F9

Keep 4's flat named list, stable ID independent of display name, declared brightness, a shared mapping and instant switching. Brightness guides platform defaults. It cannot tell us which foreground works. Leave surface style an independent preference even if a theme looks best in one style. Saved Glass blocks must remain usable in Solid.

**Eight required opaque UI colors** are `canvas`, `surface`, `text`, `secondary`, `controlBorder`, `accent`, `action`, `danger`. Compared with report 4, spend the extra text tier on a distinct primary fill, and make the required border the functional one. Muted enabled hints must be readable. Decorative dividers can be much quieter. These eight describe the interface, not an entire syntax and drawing palette.

| Role | Starless Dark / Light | Contrast Dark / Light |
| --- | --- | --- |
| Canvas and text | `#16191E` with `#B8B8B8` / `#FBF9F7` with `#201C1A` | 8.88 / 16.09 |
| Surface and same text | `#252930` / `#FFFFFF` | 7.36 / 16.90 |
| Secondary | `#A3A3A3` / `#655A53` | 5.79 / 6.69 on fields, 4.61 / 5.22 on adverse Glass |
| Control border | `#85898E` / `#827974` | 4.15 / 4.25 on fields, 3.30 / 3.32 against adverse Glass |
| Accent | `#879DB8` / `#914534` | 5.25 / 6.76 on surface. Use the stronger indicator for marks on tinted states |
| Action | `#879DB8` / `#385875` | 6.33 / 7.44 with button label |
| Danger text | `#F0B5B5` / `#91163B` | 4.62 / 4.81 even on neutral press over adverse Glass |
| Strong | `#D0D0D0` / `#201C1A` | 4.75 / 8.60 minimum on current pressed |
| Indicator, focus and link | `#A3B5C9` / `#914534` | 6.96 / 6.76 on field, 4.90 / 4.72 for links on worst selected Glass block. Underline links |
| Inset | `#1E2229` / `#F7F3F0` | 8.04 / 15.32 with text |
| Decorative grid and divider | `#262B32`, `#393E46` / `#DED7D2`, `#EAE3DE` | Grid against canvas 1.24 / 1.35. Divider against raised panel 1.23 / 1.26. Never the sole control boundary |

**Derive once from final values.** Use ordinary source-over sRGB blending. Specify a base and a proportion of the overlaid color. Paint over live Glass once. Do not preblend an opaque hover tile against Solid and paste it onto Glass.

- Default raised to surface with 4% text, inset to surface with 50% canvas, divider to surface with 16% text, grid to canvas with 12% text. On the two Starless bases those recipes give decorative contrasts of 1.08 / 1.08, 1.10 / 1.02, 1.40 / 1.39 and 1.26 / 1.27 respectively. Keep Starless overrides from the tables. Use inset for quotes, fences and idle tracks. Keep track/thumb and selected outlines distinguishable with the control border or indicator. Disabled text on adverse Glass is 3.15 / 4.08.
- Default strong to text, indicator to accent, focus and link to indicator, danger fill to danger. These are distinct uses with optional color overrides. Choose the higher-contrast black or white for text on each opaque action, danger or accent fill by default, permitting a verified override such as Dark's canvas ink. The better endpoint always gives at least 4.58 on an opaque solid. Report 4's surface/text choice alone can fail. Derive states using §§1–2. Use separate 22% accent text selection with strong selected ink where supported (6.49 / 12.03 on fields). Check retained syntax foregrounds separately. Canvas block selection has an 8% accent wash and 2 px indicator edge. Do not repurpose the pressed state for selections, checkerboards, gutters or tracks.
- **Glass needs a contrast budget.** Current Dark Glass over flat white yields body 2.03 and secondary 1.59. Current Light Glass over black yields 3.94 and 1.56. Blur cannot fix a uniform backdrop. Prototype a 90% tint over the live blur using each old plain-canvas Glass appearance as the tint color, `#1F2329` / `#FDFCFB` (secondary against the tint alone 6.26 / 6.53). This preserves the plain-canvas look within one channel step and greatly reduces bleed over photos. For other themes default to surface at 90% and validate both extremes. Use the same effective tint for selected and simulated paths with the appropriate wash. Keep the existing centered exterior halo, sigma 16, border and shadow geometry. Use the theme's existing scrim per §4 and derive decorative shadows from it. The stronger tint is a visible change over content. Judge its frost on detailed real imagery before adopting it.
- Keep optional whole **syntax** and **canvas** palettes with checked built-in defaults for each brightness. Syntax uses report 4's eight scope groups plus base text, independent of focus and palette hex matching. Check comments, line numbers, source, fences, selected code and links. Light comments currently reach only 2.34 on fences. Even Dark's current comment falls to 3.61 on the proposed selected Glass over white. Tune both before enabling choices. A fallback palette must pass on the actual theme.
- **Fixed in the app** are UI fonts and metrics, spacing, icons, target sizes, shapes, motion, blur and halo geometry, state logic, focus visibility and contrast rules. Keep document fonts, saved backgrounds, media pixels and literal colors outside theme control. No new success, warning or info palette. No theme inheritance, component-specific style JSON, downloaded UI fonts or user motion settings inside color files.

**Stress cases.** Report 4's eight inputs are a useful start, insufficient as a guarantee. A 6% text wash on Starless raised surfaces gives only 1.13 in both. On pure black with white foreground it gives 1.10 even though text is 21.00. High contrast needs the physical markers and strong boundaries. A pastel accent on white in a sample calculation gave 1.13, and 1.09 against its own current-pressed tint. Let it tint a row but require a darker indicator, link and action. A saturated cyan on deep indigo measured 12.83 at rest and 6.49 after 30% tint. Verify chroma by eye too. Contrast cannot catch a glowing blue wash. Allow the selection tint source to be overridden independently if needed. Check composed pairs, including pressed fills and keyboard focus. For built-ins, fix failures before release. For JSON, report the failing pair and measured ratio before applying, keep the last working theme available and reject malformed files. No silent recoloring of authored content.

## 7. Save intent for presets, preserve exact custom color

**Large** · 1 §2, §6, §13 · 3 P8, P13 · 4 #10, §3 · 5 A1–4, F1–5, F9–11

Adopt report 5 A4's named presets, including frames, drafts, conversions, pasted text, tool defaults, copied objects and shared views. One fixed ink cannot meet 4.5 on both canvases. Keep a closed vocabulary in the document and resolve it in presentation using the viewer's theme. Keep one ink for headings and body. Identify the first swatch as **Default** with the hint **Follows theme**. Custom edits, even the same hex as a preset, remain exact including supported alpha. Opening the editor alone changes nothing. Compare selection by identity. Preview alpha over the canvas and retain a transparency checker.

**Candidate palette.** Each pair of ratios gives bare canvas / lowest across canvas, card, inset, simulated Glass, opposite-extreme live Glass and their 8% selected variants. The hardest samples here are `#3C4148` and `#DDD6D4`. These are calculated candidates, not a visual sign-off.

| Name | Dark | Ratios | Light | Ratios |
| --- | --- | --- | --- | --- |
| Ink | `#D0D0D0` | 11.42 / 6.67 | `#201C1A` | 16.09 / 11.79 |
| Gray | `#B5ABA3` | 7.82 / 4.56 | `#615851` | 6.61 / 4.84 |
| Red | `#FF9088` | 8.05 / 4.70 | `#A52832` | 6.78 / 4.96 |
| Orange | `#FFA75E` | 9.18 / 5.36 | `#974400` | 6.36 / 4.66 |
| Yellow | `#F4D564` | 12.21 / 7.13 | `#715600` | 6.59 / 4.83 |
| Green | `#80C580` | 8.57 / 5.00 | `#286332` | 6.85 / 5.01 |
| Blue | `#80AFFF` | 7.97 / 4.65 | `#2853A0` | 7.05 / 5.17 |
| Purple | `#BEA4FF` | 8.34 / 4.87 | `#643BA4` | 7.40 / 5.42 |
| Pink | `#F590CA` | 8.16 / 4.76 | `#993366` | 6.62 / 4.85 |

Tune hues individually, including ochre for Light yellow. Keep stable order, visible names on hover or focus, accessible names and the selection ring. Inspect neighboring colors at the actual 20 px sample, as thin strokes and as labels, including color-vision simulations. Flag near duplicates for human review. Minimum pairwise Euclidean OKLab distance is 0.082 Dark (blue/purple) and 0.077 Light (red/orange). This is a comparison aid, no guarantee of perceptual separation. Dark ink is deliberately brighter so readable Gray can remain visibly distinct. I disagree with retaining today's Dark palette unchanged.

**Automatic labels** follow the outline when unfilled. On a fill, keep the resolved outline if text contrast reaches 4.5. Otherwise choose the higher-contrast black or white for the label alone. Apply in both preview and editing, independent of selection. On custom `#1E2229`, Light ink gives 1.06 and white gives 15.96. On midgray `#808080`, Light ink gives 4.28, white 3.95 and black 5.32. Ink and canvas alone are insufficient. For partial alpha, evaluate the fill over the theme canvas and acknowledge that underlying objects can change the result. Explicit text colors always win. Offer **Automatic** as the reset, describing the new behavior in place of **Use outline color**. Never rewrite the stored label on theme change. No guaranteed contrast for chosen literals or transparent content over arbitrary imagery.

Change the accepted Appearance, Text, Shape text and Frame rules before the format change. Do not guess that legacy hex matches were intentional presets as suggested in 5 A4. Old literal and preset choices were indistinguishable. With compatibility out of scope, avoid speculative conversion. If old files are accepted, retain ambiguous values as literals, preserve any unambiguous automatic default and disclose the limitation. Never overwrite an unreadable library with an empty one. Refresh the debug demo explicitly.

## 8. Change the order to expose bad assumptions sooner

**Medium ↓ for consolidation, Large for content and later JSON** · 1 §1–13 · 2 N1–18 · 3 P1–18 · 4 #1–12 · 5 F1–11, B1–3

| Order | Plan change and reason | Complexity | Findings |
| --- | --- | --- | --- |
| 1 | Fix Arrange, Delete and the extra dropdown overlay. Keep the interrupted-press defect visible as a separate correctness concern. Match both static manifest colors to default canvas and the running browser bar to effective canvas. | Small ↓ | 2 N1, N4 · 3 P12 · 5 F6, F8 |
| 2 | Separate Starless values and shared mapping. Make theme switches instant, including the open Settings backdrop when approved. Try a distinctly different palette internally now, before finalizing which values are derived. Keep release flags off. | Medium ↓ | 4 #1–8, #10–12 |
| 3 | Apply states and control metrics together. Review the two owner choices just before their respective edits. Combine each component style with removal of the local overrides that would otherwise hide it. | Medium ↓ | 1 §1, §3–9 · 2 N2–8, N11–12 · 3 P1–5, P13, P15 |
| 4 | Share action-dialog layout, confirmation emphasis, status and tool rows with real consumers. Share tree visuals and keep the two interaction models. Fix Arrange width and common icons here. | Medium ↓ | 2 N8–10, N12, N14, N18 · 3 P6–7, P9, P11 |
| 5 | Agree the document rules, then land the nine names, exact colors, labels, frame previews, Markdown and syntax contrast together. Protect clipboard, transfer, viewer and save behavior. | Large | 4 #4, #10 · 5 F1–5, F11 |
| 6 | Offer flat named choices with independent surface style and safe fallback. Align web startup with validated effective background, text and brightness before exposing Light. Verify all four combinations and the early trial theme. | Medium | 4 #2, #8, #12 · 5 F6–8 |
| 7 | Add versioned JSON using the same resolved roles and contrast review. Keep a reliable local fallback and user recovery path. | Large | 4 §§3–5 |

**Leave out of this pass.** No generic button class, merged tree controller, merged select navigation, universal transparent dialog, shared block clipping rewrite, themeable Markdown metrics, gesture refactor or wholesale tokenization of local geometry. Defer 3 P8, P14 and P16–18 until the affected behavior warrants it. Use existing smooth scrolling when touching bodies, retaining boundary behavior. Keep unrelated scrolling, wording and resize timing cleanup off the theme release path (2 N13, N15–17). Track the web endless-loader failure separately (5 B2). Leave native window recoloring, document fonts, logo, PNG and PDF pixels alone.

**Review still needed.** Compare actual keyboard traversal and assistive announcements, current + hover + keyboard together, canceled presses, short viewports and large text. Inspect Glass over detailed imagery and selected syntax during editing, all import phases, native publishing, installed browser chrome and startup. No running app, build, device measurement or new rendered mockup was used. Only the boxed fields and common dimming color remain owner taste checks. Theme switching is settled.
