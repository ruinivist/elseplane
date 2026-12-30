# 5. Canvas content and startup across themes

Method: source reading at `445e4b9`, plus computed WCAG contrast ratios. Nothing was run, built or viewed in a browser.
Package behavior was read from the versions pinned in `.dart_tool`.

**Exposure today.** Theme selection is compiled off (`lib/app/feature_flags.dart:7`),
so `AppearanceController` forces Dark whatever was saved
(`lib/settings/appearance_controller.dart:41`). Most findings below are therefore
latent: they appear the day a second theme can be selected. F6 and F8 (manifest) are
visible now. "Impact" means impact once themes are selectable, unless noted.

## Decisions after the design review

The [design direction](6-design-direction.md) reviewed this audit. Where a
recommendation below differs from this table, the table wins. Stages refer to
the [themes plan](../../archive/themes.md). The owner has reviewed these
decisions. The plan records the results.

| Finding or topic | Decision | Stage |
| --- | --- | --- |
| F1 to F4 Saved colors, frames, picker | Nine preset names plus exact custom colors, frames included | 5 |
| Preset values | **Changed.** Retune both palettes. Dark ink becomes `#D0D0D0` instead of keeping `#B8B8B8`. The candidate values are in the design direction | 5 |
| Existing canvases | **Owner:** no support for older files and no conversion. Update the example files by hand | 5 |
| Labels on custom fills | Keep the outline color while it reads well (4.5:1), otherwise black or white | 5 |
| F5 Light syntax | Tune Light and Dark | 5 |
| F6, F8 Browser bar and splash | Fix now | 1 |
| F7 Web loader | Follow the active theme before Light is offered | 6 |
| F9 Document fonts, F10 Images and PDFs | Themes do not change them | None |
| F11 Demo canvas | Regenerate with the new format | 5 |
| Shared canvases | Use the viewer's theme | 5 |
| B1 and B3 Native error and window colors | Left out of the theme work | Deferred |
| B2 Endless web loader | A separate bug, not theme work | Separate |

## Leads

| Lead | Verdict |
| --- | --- |
| Fixed palette; White = `0xffb8b8b8`; TODO on light contrast | Confirmed, `lib/theme/preset_colors.dart:7-20`. White on light is 1.9:1. |
| Dark `textPrimary` is the same constant | Confirmed, `lib/theme/starless.dart:51`. Retuning dark text would silently change the default for new content, and vice versa. It also makes the picker's selection highlight correct only by coincidence (F4). |
| Saved colors parsed as opaque RGB hex at `document_codec.dart:188` | Partly. That is **text only**. Shape, pen, arrow and frame colors are ARGB **integers** with alpha (`document_codec.dart:162-178`). There are two formats. |
| `main.dart:25-30` literal fallback | Confirmed. Native only: web rethrows at line 21. |
| Other startup colors | `web/index.html` and `web/manifest.json` yes. `linux/` has one literal, `#000000`. |

---

# Part A: canvas content

## A1. What is saved, themed or fixed

| Element | Saved in document | From theme at draw time | Default for a new element |
| --- | --- | --- | --- |
| Text | `style.color` (nullable `#RRGGBB`), `fontFamily` (required name), `fontSize`, `background` kind (`canvas_element.dart:456-462`) | Card/glass fill, border, links, checkbox, inline code, code fences, quote and table chrome. Source editor text (`text_markdown_editor.dart:155`) | **Literal** `defaultCanvasColor` and literal font name (`canvas_view.dart:1053-1057`). Code-to-text conversion does the same (`canvas_view.dart:1614`) |
| Code | `language`, `background` kind, `showLineNumbers` (`canvas_element.dart:638-643`). No color or font | Everything: text, syntax, gutter, selection, surface (`code_element_view.dart:190,240-262,418-429`) | Fully themed. Background kind is resolved from the surface style |
| Shape | `strokeColor` (ARGB), `fillColor?`, `labelColor?`, label font and size (`canvas_element.dart:263-273`) | Selection accent, cursor. Label weight and height | **Literal** stroke; fill null = none; label null = follow outline (`shape_element_view.dart:117`) |
| Pen | `color` (ARGB) (`canvas_element.dart:815`) | Selection box only | **Literal** |
| Arrow | `color` (ARGB) (`canvas_element.dart:974`) | Accent when selected, handles | **Literal** |
| Frame | `color` (ARGB) (`canvas_element.dart:174`) | Tab fill, tab text, accent when active (`frame_element_view.dart:82,104`) | **Literal** (`canvas_view.dart:1681`), and **no control edits it** (`frame_tool_settings.dart:4-23`) |
| Media image | URL and geometry only | Selection border, URL panel | n/a |
| Link card | URL only | All (`media_link_card.dart:45-150`). Thumbnail pixels are fixed | Themed |
| PDF | URL, title, reading position | Surface, border, tab, controls (`pdf_reader.dart:19-20`) | Pages are white paper. pdfrx paints white while loading (`pdf_widgets.dart:418`, package) |
| Canvas background | Kind: `dotGrid` or `plain` | Both colors (`canvas_background.dart:13-21`) | Already semantic. This is the model to copy |

Pen, shape and arrow defaults come from `EditorSession(initialColor:)`
(`editor_session.dart:70-84`), passed as the constant by `workspace.dart:253` and
`shared_canvas.dart:73`. The chosen tool color also carries over to the next canvas
(`workspace.dart:254`).

**Existing contract.** `docs/specs/interaction-model.md:100` and `:116` say this is
intended: new content defaults to "this fixed color", and saved custom colors "remain
fixed when switching themes". `docs/specs/frames.md:241` specifies a plain border color.
Fixing F1 means changing an accepted spec, not only code.

## A2. Contrast

Targets: 4.5:1 for text, 3:1 for strokes and large text. Glass is the opaque
equivalent, `simulatedGlass`: dark `#1f2329`, light `#fdfcfb`.

| Preset | Dark canvas `#16191e` | Dark surface `#252930` | Dark glass | Light canvas `#fbf9f7` | Light surface `#ffffff` | Light glass |
| --- | --: | --: | --: | --: | --: | --: |
| **White (default)** | 8.88 | 7.36 | 7.96 | **1.89** | **1.98** | **1.94** |
| Gray | 3.47 | 2.88 | 3.11 | 4.83 | 5.07 | 4.95 |
| Red | 4.67 | 3.87 | 4.18 | 3.59 | 3.77 | 3.68 |
| Orange | 6.24 | 5.17 | 5.59 | 2.69 | 2.82 | 2.76 |
| Yellow | 8.57 | 7.10 | 7.68 | **1.96** | **2.05** | **2.01** |
| Green | 5.91 | 4.90 | 5.29 | 2.84 | 2.98 | 2.91 |
| Blue | 4.90 | 4.06 | 4.39 | 3.43 | 3.60 | 3.51 |
| Purple | 4.82 | 3.99 | 4.32 | 3.48 | 3.65 | 3.57 |
| Pink | 5.08 | 4.21 | 4.55 | 3.30 | 3.47 | 3.38 |

- Light canvas: 8 of 9 presets fail 4.5, and 4 (White, Yellow, Orange, Green) fail 3.
- Dark is not clean either: Gray fails 4.5 everywhere and fails 3 on `surface`. Red, Blue,
  Purple and Pink fail 4.5 on `surface`.

Hypothetical themes, same presets:

| Canvas | White default | Range of the other eight |
| --- | --: | --- |
| Sepia `#f4ecd8` | 1.68 | 1.75 to 4.31 |
| Mid gray `#6b7078` | 2.51 | 1.02 to 2.43 |
| Black `#000000` | 10.59 | 4.14 to 10.22 |
| Navy `#0b2a4a` | 7.33 | 2.87 to 7.08 |

The fixed palette only works on dark canvases. No fixed palette can fix this: the
two Starless canvases are about 16.8:1 apart, so the best any single color can score on both is
about 4.1:1, below the 4.5 text target.

## A3. A canvas made in dark, opened elsewhere

- **In light:** default headings, paragraphs, lists, tables, LaTeX, shape outlines and
  labels, strokes, arrows and frame borders all become pale gray on near-white, about
  1.9:1. Code blocks, links, inline code, cards, link cards and the grid switch correctly.
  The result looks half-converted.
- **Mid-tone or sepia theme:** the same, and the colored presets go too.
- **Another dark theme:** readable, but the palette does not match the theme.
- **Made in light:** the reverse of A3 does not happen with defaults, because defaults are
  the dark ink even in light. New content in light is unreadable as soon as it is created.
- **Shared canvas:** it uses the viewer's theme (`app.dart:131-141`) and the author's
  literal colors. The share route provides no `AppearanceController` (`app.dart:127-128`),
  so Settings has no Appearance section (`settings_dialog.dart:242-246`). A viewer cannot
  switch theme on that page to rescue an unreadable canvas. Shared canvases are not truly
  read-only; edits are temporary (`shared_canvas.dart:137`), so recoloring by hand is possible.
- **Copy and paste, duplicate, export, GitHub:** the clipboard writes element JSON verbatim
  (`canvas_clipboard.dart:59-70`) and paste only changes IDs and position
  (`element_cloning.dart:35-56`). Literal colors travel everywhere. Ordinary pasted text
  becomes a block with the literal default (`canvas_view.dart:1859`).

---

## Findings

### F1. Default and preset colors are saved as literals
**Impact: High. Complexity: Large.**

- Files: `lib/theme/preset_colors.dart:7-20`; `lib/canvas/editor/canvas_view.dart:1055,1614,1681`;
  `lib/app/workspace.dart:253`; `lib/app/shared_canvas.dart:73`;
  `lib/canvas/editor/editor_session.dart:70-84`;
  `lib/canvas/document/canvas_element.dart:174,264,266,273,461,816,975`;
  `lib/ui/common/color_picker.dart:57`.
- User sees: switching to Light makes nearly all default content about 1.9:1.
- Fix: the storage model in A4.
- Why it is first: every canvas saved before this lands adds more ambiguous literals.

### F2. Frames cannot be repaired by the user
**Impact: High. Complexity: Small once F1 exists.**

- Files: `canvas_view.dart:1681`, `frame_element_view.dart:82`,
  `frame_tool_settings.dart:4-23`, `frame_preview.dart:17`.
- User sees: frame borders at 1.89:1 in light, with no color control to change them.
- Fix: store the palette name `ink` for frames. Resolve it in the view and the preview.
- Alternative: since no UI ever sets it, remove `color` from `FrameElementData` and draw it
  from the theme. That is Small ↓ and can ship before F1. The cost is losing the field if a
  frame color picker is planned.

### F3. Text blocks mix fixed and themed colors
**Impact: High. Complexity: solved by F1.**

- Files: `lib/canvas/editor/elements/text/text_markdown_preview.dart:227-267,289-295`;
  fork `flutter_markdown_plus/lib/src/style_sheet.dart:148-165`.
- With a saved color, headings, body, quotes, bullets, tables and LaTeX use it. Links and
  checkboxes use `accent`. Inline code and unhighlighted fences use `textPrimary` on
  `surfaceSubtle`. Quote fill, table lines and rules use the Material color scheme, which
  Starless sets, so they follow the theme.
- User sees: in light, prose vanishes while links and code stay. Default text inside a quote
  is 1.69:1 (`#b8b8b8` on `#f2ece8`). Clicking in to edit makes the text readable again,
  because the source editor always uses `textPrimary`.
- Link contrast: light accent is 3.55 on canvas and 3.73 on surface, below 4.5. Dark is 6.33
  and 5.25. That is a theme-token problem.

### F4. The picker cannot say "use the theme's color"
**Impact: Medium. Complexity: part of F1.**

- Files: `color_picker.dart:33,47-66,130`; `text_tool_settings.dart:69-75`;
  `canvas_element.dart:459-461,471`.
- The model already supports a null text color meaning "theme". No UI writes it:
  `TextNodeStyle.copyWith(clearColor:)` has no caller in `lib/`.
- A themed text block shows White as selected in dark only because `textPrimary` equals the
  preset constant. Clicking that already-selected swatch freezes the block to the literal.
  In light, no swatch is selected.
- Selection compares color values, so two names with one value in a future theme would both
  look selected.
- The swatch named "White" is gray, and would be wrong for any light theme.

### F5. Light syntax colors are weak
**Impact: Medium. Complexity: Small.**

- Files: `lib/theme/starless.dart:127-131` (raw `atomOneLightTheme`) against the hand-tuned
  dark map at `:108-125`.
- Code text is never saved with colors, so it always switches. Values on light:

| Token | Card `#ffffff` | Glass | Transparent on canvas | Fence in text `#f7f3f0` |
| --- | --: | --: | --: | --: |
| comment, quote | 2.58 | 2.51 | 2.45 | 2.34 |
| string, regexp | 3.21 | 3.13 | 3.05 | 2.90 |
| built_in, class title | 3.20 | 3.12 | 3.04 | 2.90 |
| name, tag, deletion | 3.67 | 3.58 | 3.49 | 3.32 |
| title, link, meta | 4.05 | 3.95 | 3.86 | 3.67 |
| literal | 4.18 | 4.08 | 3.98 | 3.79 |
| number, attr, type | 4.87 | 4.75 | 4.63 | 4.41 |
| keyword | 6.11 | 5.97 | 5.82 | 5.54 |
| line numbers (`textMuted`) | 3.71 on the card gutter | | | |

- Dark passes throughout: the lowest is comment, at 5.13 on surface and 4.76 when selected.
- Fix: tune a Starless Light map the way dark is tuned. Hold every theme to 4.5 on
  `surfaceSubtle`, its hardest background here.

### F6. The browser and installed-app bar color is wrong, and is wrong today
**Impact: Medium. Complexity: Small.**

- Files: `lib/app/app.dart:131-137` (no `color:` passed); `web/manifest.json:6-7`.
- `MaterialApp` uses `theme.primaryColor` when `color` is absent, meaning the **light** theme
  even in dark mode (`material_ui` `app.dart:1021`). For Starless Light that is the terracotta
  accent `#c66b53`. Flutter web writes it to `<meta name="theme-color">`
  (engine `platform_dispatcher.dart:553`, `util.dart:661`).
- User sees, where the browser honors `theme-color` (installed app title bar, mobile browser
  bar): Flutter-default blue `#0175C2` from the manifest, then terracotta over a dark app.
- Fix: pass `color:` from the active theme's `canvasBackground`. Traced in source only.

### F7. The web loader is always dark
**Impact: Medium. Complexity: Small.** Details in Part B.

### F8. Installed-app splash is Flutter blue
**Impact: Medium. Complexity: Small.**

- `web/manifest.json:6-7`: `background_color` and `theme_color` are still template values.
- User sees: blue splash, then the dark loader. This happens now.
- Fix: `#16191e` for both. A manifest is static, so it can match only the default theme.

### F9. Document fonts bypass the theme font
**Impact: Low now, Medium if themes can change fonts. Complexity: Small.**

- Files: `canvas_view.dart:1054,1614`; `shape_element_view.dart:115`;
  `canvas_tool_options.dart:84`; `lib/theme/fonts.dart:12,46-52`.
- New text stores the literal name `JetBrains Mono`. Shape labels with no saved font use the
  constant `defaultFontFamily`, not `theme.typo.body`. Code blocks do use the theme's font.
- A theme with another font would change the UI, code blocks and the text source editor, but
  not text blocks or labels.
- Recommendation: keep document fonts independent of themes. A font change reflows saved
  boxes and alters layout; a color change does not. If the owner disagrees, make
  `fontFamily` nullable with null meaning the theme's font.

### F10. Images and PDFs do not adapt
**Impact: Low. No change recommended.**

- PDF paper stays white and transparent PNGs keep their pixels. A dark-on-transparent diagram
  disappears on a dark theme. PDF controls already use an opaque fill for this
  (`pdf_reader.dart:200-202`). Recoloring user media would be wrong.

### F11. The demo canvas has mixed literal colors
**Impact: Low (debug only). Complexity: Small.**

- `assets/demo/canvas.elseplane.zip` is a v11 document. Its text uses `#B8B8B8`. Shapes use
  pastel fills with an old Gray outline `#887b73`, and labels following it would be 3.2 to
  3.4:1. Regenerate it after F1.

---

## A4. Recommended color storage

### Options

| Option | For | Against | Complexity |
| --- | --- | --- | --- |
| **1. Palette names plus custom hex** | Themes restyle content predictably. Custom hex stays exact. Same approach as `CanvasBackgroundKind` | Format change; every theme must supply nine content colors | Large |
| 2. Adapt literals at draw time | No format change | Changes exact user colors, cannot tell a default from a choice, can collapse distinct colors, shifts on every theme. Picker shows one color and canvas another | Medium |
| 3. Only the default is semantic (null = theme) | Smallest useful fix; fixes F1's worst case | Yellow, Orange and Green still fail 3:1 in light. Null already means "none" for fills and "follow outline" for labels | Medium |
| 4. Save the theme in the canvas | Looks as the author intended | Overrides the reader's theme; needs custom themes embedded in files; paste between canvases still clashes | Medium |

**Pick option 1.** Option 3 is the fallback if scope must shrink. Its default can be written
as the name `ink`, so it upgrades to option 1 without another format change.

### Model

```dart
// lib/canvas/document: saved vocabulary, no theme lookup
enum CanvasColorName { ink, gray, red, orange, yellow, green, blue, purple, pink }

sealed class CanvasColor {}
final class NamedCanvasColor extends CanvasColor { final CanvasColorName name; }
final class CustomCanvasColor extends CanvasColor { final Color color; } // exact, may have alpha
```

- **JSON:** one string format for every color field: `"ink"`, `"red"`, `"#D85B5B"` or
  `"#D85B5B80"`. This replaces both current converters.
- **Meaning of null:** keep `fillColor: null` (none) and `labelColor: null` (follow outline).
  Make text color required, so null no longer has a third meaning.
- **The name set is closed.** Themes set the nine values and cannot add names. A canvas then
  always opens in any theme, with no fallback stored in the document.

### Changes

| Area | Change |
| --- | --- |
| Format | `CanvasDocument.version` 12 to 13 (`canvas_document.dart:97`); clipboard 5 to 6 (`canvas_clipboard.dart:29`) |
| Codec | Replace `_ArgbColorConverter`, its nullable helpers and `_TextColorConverter` (`document_codec.dart:154-197`) with one converter; regenerate |
| Theme | Add a `CanvasPalette` with nine required colors to `BTheme`. Set dark to today's preset values. Give `textPrimary` its own literal and delete `defaultCanvasColor` |
| Resolution | An extension in `canvas/editor`, like `canvas_background.dart:12`. `document` may not look up themes and `theme` may not import features, so neither can own it. Resolve once in each view's `build`; painters keep receiving `Color` |
| Views | Text preview, shape, pen, arrow and frame views, plus the four draft previews |
| Session | `DrawingDefaults` holds `CanvasColor`, all starting at `ink`. Drop the `initialColor` parameter |
| Picker | Preset clicks emit a name; the square, sliders and hex field emit a custom color. Selection compares names. Opening the custom panel on a named color starts from its resolved value and changes nothing until edited. Show a hint such as "Follows theme" on presets |
| Picker location | `ui/common` may not import a feature, so `ColorControl` cannot use `CanvasColor` there. All five product uses are canvas panels. Move the preset row to `canvas/editor/widgets` and keep the raw picker in `ui/common` |
| Labels | Rename White to "Default" |
| Specs | `interaction-model.md:80,100,116`; `frames.md:20-28,241-242` |

Useful tests: a named color resolves differently under two themes; a custom hex does not;
v12 presets convert and other literals do not; saving, copying and sharing keep the name.

Candidate Starless Light values, as a starting point for visual tuning. All reach at least
5.2:1 on light canvas, surface and glass:

| ink | Gray | Red | Orange | Yellow | Green | Blue | Purple | Pink |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `#201c1a` | `#6b625d` | `#b23a3a` | `#a8501c` | `#856100` | `#3b7440` | `#3560b0` | `#6f4bb4` | `#a83c70` |

### What happens to existing canvases

1. **Convert v10-v12 on load**, as raw JSON in `CanvasDocument.fromJson`, before elements are
   decoded. It has to be version-gated: `"#B8B8B8"` on a v12 text block means the old White
   preset, but in v13 it means an exact custom color. A converter alone cannot tell.
2. A literal equal to one of today's nine presets becomes its name. Anything else becomes
   custom and stays exact. Dark rendering of those colors does not change.
3. **What is lost:** a hex typed by hand that equals a preset becomes themed. The file does
   not record the difference.
4. **What is not caught:** older literals. Presets changed on 2026-09-13 (`42da5cb`), and
   until 2026-10-16 (`a5346c4`) default shape and arrow colors were captured from the theme's
   `textSecondary`, `#a3a3a3` in dark. These stay custom. Adding old values to the conversion
   table is possible, but guesses more.
5. Text saved with a null color becomes `ink`. In dark, its headings change from `#d0d0d0` to
   `#b8b8b8`, matching how new text already looks.
6. Stored records are rewritten only when a canvas is edited (`library_store_codec.dart:62`),
   so nothing changes in bulk. The committed GitHub copy goes through the same conversion
   (`library_store_codec.dart:131,175`), so canvases should not become "uncommitted". The
   exception is old hash-only baselines, whose hash covers the encoded JSON
   (`github_metadata.dart:111-115`); those stay uncommitted until the next commit.
7. An older app build rejects v13 files (`canvas_document.dart:99`). That affects a Linux
   build that lags behind the web app, or an older self-hosted copy.

Skipping conversion is allowed by project policy, but every existing canvas would then stay
unreadable in light. Conversion is a small function, so I recommend it.

### A risk this model adds

A named color over a custom color can clash after a switch. Example: a shape with a custom
dark fill `#1e2229` and a default label is 8.04:1 in dark, and would be 1.06:1 in light once
ink turns dark. The reverse improves: a pastel fill with a default label is 1.6:1 today in
dark and would be 13:1 or better in light, though still 1.6:1 in dark. Transparent text laid
over a custom-filled shape behaves the same way.

Same-name pairs are safe from surprises but not automatically readable: `ink` on the candidate
light fills is only 2.7 to 3.1, and today's White label on preset fills is 1.04 to 2.56 in
dark. If this matters, the clean rule is that a label with no color of its own picks ink or
the canvas color, whichever reads better on an opaque fill. That is an owner decision.

---

# Part B: startup and platform

| Place | Value | Follows saved theme? | What the user sees |
| --- | --- | --- | --- |
| `web/index.html:37-48` root and body | `#16191e`, `#a3a3a3`, `color-scheme: dark`. Hand-copied from Starless Dark, as the comment says | No | In light, a dark page until the first frame, then a jump to `#fbf9f7`. The body stays dark afterwards and could show behind the canvas on resize or overscroll |
| `web/index.html:50-62` loader | Same variables; `14px monospace`. Text is 6.98:1 | No | Same flash. Font differs from JetBrains Mono |
| `web/index.html:95-120` inline logo | `#16191E` tile, `#B8B8B8` line | No | Tile blends in on dark. On a light loader it shows as a dark app icon, which is acceptable |
| `web/index.html:125-143` script | No theme or storage read. Removes the loader on `flutter-first-frame` | n/a | See B2 |
| `web/index.html:26` | iOS status bar `black` | No | Black bar over a light app when installed on iOS |
| `web/index.html:22` | `darkreader-lock` | n/a | Correct: blocks the Dark Reader extension |
| `web/manifest.json:6-7` | `#0175C2` twice | No | Blue splash and title bar today (F8) |
| `web/icons/*` | Dark tile, light line | No | Brand asset; fine |
| Flutter `theme-color` | `#c66b53`, light accent | No, always light | F6 |
| `lib/main.dart:23-34` | `#202020`, `#ffffff`, platform font, 16.3:1 | No | Native only. Dark error screen in any theme. Readable, unstyled, and matches no token |
| `linux/runner/my_application.cc:65` | `#000000` view background | No | The window is shown only after the first frame (`:18-20,70-73`), so no startup flash. Black could show on resize; not verified |
| `linux/runner/my_application.cc:45-53` | GTK header bar | Follows the desktop's GTK theme | A light title bar over a dark app, or the reverse |
| `linux/` fonts, desktop file | None | n/a | |
| First Flutter frame | `loadThemeMode` is awaited before `runApp` (`main.dart:41-44`) | Yes, when the flag is on | No flash inside Flutter |
| Library loading | Themed `Scaffold` with chrome (`canvas_page.dart:169`) | Yes | |
| Shared canvas loading and error | Themed spinner and dialog (`shared_canvas.dart:211-227`) | Yes, viewer's theme | |

### F7 in detail: loader

Fix: have `settings/` save the resolved startup colors (background, text, light or dark)
whenever the effective theme is applied. A short script in `<head>`, before the styles are
used, reads them, accepts only `#RRGGBB`, and sets the two CSS variables and `color-scheme`.
Missing or invalid values keep today's dark defaults.

- Save colors, not a theme name. A name would need a copy of every theme in the HTML, which
  cannot work for user JSON themes.
- `SharedPreferencesAsync` on web writes JSON-encoded values to `localStorage` under the plain
  key (`shared_preferences_web.dart:204,265`), so the script can read it synchronously. It must
  decode the JSON quoting.
- Because the app saves the *effective* theme, a user with an old saved `light` value and the
  flag off still gets a dark loader.
- `make test-js` already covers this inline script and could cover the new logic.

### B1. Native error screen
**Impact: Low. Complexity: Small.** `main.dart:19,23-34`. Load the theme mode before
`initializePlatform()` and show the message with the matching theme. Theme loading already
falls back to dark on failure, so it is safe here.

### B2. Web startup failure never shows an error
**Impact: Medium, not theme-related. Complexity: Small.** `main.dart:21` rethrows on web and
only `flutter-first-frame` removes the loader (`index.html:140-142`). A failure before the
first frame leaves "Loading ..." forever.

### B3. Linux view background
**Impact: Low. Complexity: Small.** `my_application.cc:65`. Use `#16191e`. Following a saved
theme would need native code to read preferences, which is not worth it.

---

## Order of work

1. F8 and F6: visible now, tiny.
2. F1 with F2, F3 and F4 in one change, before a second theme can be selected.
3. F5 and tuned light palette values.
4. F7, then B1 and B3.

F1, F5 and F7 should be treated as conditions for turning on `themeSelection`.

## Owner decisions

1. **Does a preset mean a name or an exact color?** I recommend: presets follow the theme,
   the custom picker stays exact. This reverses `interaction-model.md:100,116`.
2. **Convert existing canvases?** I recommend yes, matching today's nine presets only.
3. **Whose theme does a shared canvas use?** I recommend the viewer's. Consider a theme
   toggle on shared pages.
4. **Frames:** follow the theme with no saved color, or keep the field for a future picker?
5. **Labels on custom fills:** automatic readable color, or leave it to the user?
6. **May themes change document fonts?** I recommend no.
7. **Should default headings be brighter than body text?** One `ink` for both keeps the look
   of current new text.

## For other audits

- Architecture: `BTheme` has no content palette, and syntax colors are keyed off a package's
  literal values (`starless.dart:108-125`), which a JSON theme cannot express.
- Architecture: the light accent used for links is 3.55:1 on canvas.
- Hardcoded values: `surface_dialog.dart:23` uses `Colors.black54` instead of `scrim`.
- Inconsistency: the custom swatch previews alpha over white in every theme
  (`color_picker.dart:250`).

## Not verified

- Nothing was viewed running. Flash length, resize edges and `theme-color` are from source.
- Glass contrast assumes only the canvas is behind it. Blur over other content varies.
- iOS and installed-app behavior depends on the browser.
- Candidate light colors meet contrast numerically but were not judged by eye.
