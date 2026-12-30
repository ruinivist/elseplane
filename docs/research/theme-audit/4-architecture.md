# Theme architecture audit

Read-only audit at `445e4b9`. Nothing in the repo was changed, built or run.
Contrast ratios were calculated with the WCAG formula. Dart sketches have not
been compiled. Package behavior was read from the installed sources:
`material_ui` 1.11.1, `re_editor` 0.10.0, `re_highlight` 0.0.3 and the
`flutter_markdown_plus` fork.

## Decisions after the design review

The [design direction](6-design-direction.md) reviewed this audit. Where a
recommendation below differs from this table, the table wins. Stages refer to
the [themes plan](../../archive/themes.md). The owner has reviewed these
decisions. The plan records the results.

| Finding or topic | Decision | Stage |
| --- | --- | --- |
| 1, 3 Private mapping and brightness rules | One shared mapping. Brightness only guides platform defaults | 2 |
| 2 Theme identity | A flat list of named themes with stable ids | 6 |
| 4 Syntax | Eight named colors plus base text. Tune Dark as well as Light | 2, values in 5 |
| 5, 10 Token names and links | Clean up in the foundation | 2 |
| 6 "Selected" fills | One accent wash plus a marker | 3 |
| 7 Material defaults | Fill together with the control styles | 3 |
| 8 Theme animation | Removed. Switching is instant, as the owner decided | 2 |
| 9 Fonts, 11 `BSizes` | Fonts and sizes stay fixed for every theme | None |
| 12 `arch/ui.md` wording | Correct it with the foundation | 2 |
| Eight author inputs | **Changed:** `canvas`, `surface`, `text`, `secondary`, `controlBorder`, `accent`, `action`, `danger`. The muted text tier goes, and the main button gets its own color | 2 |
| Readable text on fills | **Changed.** Default to black or white, whichever reads better. Choosing between `surface` and `text` can fail | 2 |
| Trial theme | **Changed.** Try a very different palette in stage 2, not at the end | 2 |
| JSON contrast | Show the failing pair and its ratio before a theme is applied, and keep the last working theme | Not planned |
| JSON inheritance | None, as recommended below | Not planned |

## Summary

The foundation is good. Almost every widget reads `BTheme.of(context)`, no
app widget reads `colorScheme`, and no painter or static keeps an old theme's
colors. The work is concentrated in `lib/theme`, the appearance controller and
`app.dart`.

Four things block a second theme:

1. The only `BTheme` to `ThemeData` mapping is private to `starless.dart`
   (`starless.dart:141-306`).
2. Theme choice is `ThemeMode`, from the preference to the settings menu.
   There is no theme id or list.
3. Some colors are chosen by brightness or hardcoded in the mapping, so a
   theme cannot set them.
4. Syntax colors are remapped by matching another theme's hex values.

Recommended target: a flat list of named themes. Each one is a small Dart
value that supplies about eight colors plus optional overrides, and one shared
function turns any of them into `ThemeData`.

## 1. From preference to pixels

| Step | Where |
| --- | --- |
| Read `'elseplane.theme.mode'`. `'light'` is light; everything else, including errors, is dark | `appearance_controller.dart:11, 22-28` |
| Await both preferences before `runApp` | `main.dart:41-45` |
| Ignore the saved value unless the choice is offered | `appearance_controller.dart:41-42` |
| Both flags are `false`, so the app always ships Dark and Glass | `feature_flags.dart:7-8` |
| Pass both Starless themes and `themeMode` to `MaterialApp` | `app.dart:131-137` |
| Copy `surfaceStyle` into the `BTheme` extension | `app.dart:94-96` |
| `MaterialApp` animates between themes for 200 ms, then a second `Theme` reapplies the surface style | `app.dart:138-141`, `material_ui theme.dart:20` |
| Widgets read `BTheme.of(context)` | `theme.dart:228` |
| The canvas background is pushed into the grid controller | `canvas_view.dart:402-417`, `canvas_background.dart:13` |

### Files to edit for a theme named X today

| File | Reason |
| --- | --- |
| `lib/theme/starless.dart` | Copy or generalize the private mapping, button style, typography and geometry |
| `lib/settings/appearance_controller.dart` | Preference, loader, setter and fallback all use `ThemeMode` |
| `lib/main.dart` | Passes `initialThemeMode` |
| `lib/app/app.dart` | Imports both Starless themes by name |
| `lib/app/feature_flags.dart` | Selection is off |
| `lib/settings/settings_dialog.dart` | `ThemeMode` types and two fixed options (`:85, 519, 547-555`) |
| `lib/ui/previews/theme_preview.dart` | Chooses Starless by brightness (`:18`) |
| `web/index.html` | The loader copies two Starless Dark colors (`:38-40`) |
| Tests | `appearance_controller_test`, `settings_dialog_test`, `app_test`, `app_web_test` |
| Docs | `interaction-model.md` Appearance, `playbooks/development.md` flags, `arch/ui.md:8-10` |

If X were added as only another `ThemeData`, nothing would crash. The user
could not select it, and it would inherit the brightness rules in finding 3.

## Findings

| # | Finding | Impact |
| --- | --- | --- |
| 1 | The mapping, typography, geometry and button styles are private to Starless (`starless.dart:67, 79, 141, 290`) | High |
| 2 | Theme identity is `ThemeMode` in the controller, `main.dart`, `app.dart` and Settings | High |
| 3 | Brightness decides roles that belong to the theme (`starless.dart:142-144, 162, 181-182, 248`) | High |
| 4 | The dark syntax theme is built by matching atom-one-dark hex values (`starless.dart:108-125`). An unmatched color passes through silently | High |
| 5 | Token names mix role, state and component, and several tokens carry unrelated meanings (section 2) | Medium |
| 6 | "Selected" has three different fills, so no single token controls it (section 2) | Medium |
| 7 | Material defaults leak in: ink highlight, dialog barrier, text fields and scrollbars (section 2) | Medium |
| 8 | A theme change rebuilds and reparses content throughout a 200 ms animation (section 5) | Medium |
| 9 | One font constant is the UI font, code font, saved document default and font-load fallback | Medium, once fonts are themeable |
| 10 | The dark palette imports a canvas content color: `textPrimary: defaultCanvasColor` (`starless.dart:51`) | Medium |
| 11 | `BSizes` is static. It holds layout sizes, which themes should not change | Low |
| 12 | `arch/ui.md:9` says the theme owns "Starless Light", but Dark is the shipped theme | Low |

**Finding 3 in detail.** Light mode fills buttons with `accentPressed` because
white text on `accent` is only 3.73:1, against 6.76:1 on `accentPressed`. Dark
mode uses `accent` with canvas-colored text, at 6.33:1. This is a real design
choice, but it is stored as `isDark` instead of a token. A new light theme
would silently have its `accentPressed` used as the main button color.

**Finding 10 in detail.** The interaction model deliberately makes the first
preset match Dark body text. The dependency should be reversed or dropped:
changing a drawing preset currently changes UI text.

## 2. Tokens

### Colors

| Token | Used for | Verdict |
| --- | --- | --- |
| `canvasBackground` | Canvas, scaffold, simulated glass; text on accent in Dark | Keep; add `onAccent` |
| `canvasGrid` | Grid dots | Keep |
| `surface` | Solid surfaces, fields, code and text cards, handles; text on accent in Light; tooltip text | Keep |
| `glassSurface`, `glassBorder` | `GlassSurface` only | Keep; derive by default |
| `surfaceRaised` | Solid raised panels, but also switch and slider thumbs and picker handles | Keep; thumbs are a second meaning |
| `surfaceSubtle` | Inline code, code gutters, link cards, disabled fills, a row being renamed | Rename `surfaceInset` |
| `surfaceHover` | Hover, focus and keyboard highlight | Keep; derive |
| `surfacePressed` | Pressed; also selected (`toolbar_button.dart:62`, `select.dart:126`), track (`labeled_switch.dart:74`, `discrete_slider.dart:67`) and checkerboard (`color_picker.dart:484`) | Overloaded |
| `textHeading` | Headings, titles, labels | Keep; default to `text` |
| `textPrimary`, `textSecondary`, `textMuted` | Text; muted also means disabled, placeholder and notification icon | Keep |
| `destructive` | Menu text and error text | Rename `danger` |
| `resizeHandle` | One icon (`resize_icon.dart:22`) | Remove; use `textSecondary` (small visual change) |
| `borderSubtle` | All borders and dividers | Rename `border` |
| `accent` | Selection outline, links, cursor, guides, drop targets, switch, selected text | Keep; overloaded but coherent |
| `accentHover` | Only `ColorScheme.*FixedVariant` in Light, which no app code reads | **Unused; delete** |
| `accentPressed` | Light button fill and container text. No widget reads it | Replace with `action` |
| `accentSoft` | Selected fill, drop target, glass selection tint | Rename `selection` |
| `accentSubtle` | Text selection, marquee, selected Find result | Rename `textSelection` |
| `focusRing` | Focus borders; also the selected swatch (`color_picker.dart:66`, `shape_tool_settings.dart:113`), dark syntax colors, and ink focus fill | Overloaded |
| `shadow`, `scrim` | Shadows; the Settings barrier only | Keep; derive |

**Selected fill** is `accentSoft` in Settings navigation and the file tree,
`surfacePressed` in the toolbar and selects, and `accentSubtle` in Find
(`canvas_find_dialog.dart:221`).

### Other tokens

- `typo.display` is read by no widget. It only fills `TextTheme.display*`.
- `typo.code` already gives code its own role, although it uses the same font.
- `BGeo` is identical for both Starless variants. All its values are used.

### Missing roles

| Role | Why |
| --- | --- |
| `onAccent` | Computed from brightness at `starless.dart:143` |
| `action`, `onAction` | Filled button colors, chosen by brightness at `:248` |
| `dangerFill`, `onDangerFill` | Dark literals at `:181-182` |
| Syntax colors | See section 3 |

Do not add success, warning or info colors yet. Notifications deliberately use
one muted icon color (`notifications.dart:434`).

### Material coverage

No app widget reads `Theme.of(context).colorScheme`. Four places read
`textTheme`: `block_title_tab.dart:13`, `media_element_view.dart:83`,
`github_sync_settings.dart:266` and `github_commit_dialog.dart:42`.
`text_markdown_preview.dart:245` also passes the whole `ThemeData` to the
Markdown package. Its quote and rule colors then come from `ColorScheme` and
`dividerColor`, which are mapped.

| Area | State |
| --- | --- |
| Text, outlined, filled and icon buttons; tooltip; divider; cursor | Covered |
| Slider, menus | Styled locally from `BTheme` |
| Ink highlight | **Gap.** `highlightColor` is unset, so Flutter's fixed grey shows on press in `canvas_title.dart:93, 187`, `canvas_outline_panel.dart:268` and `settings_dialog.dart:307` |
| Ink focus | **Gap.** `focusColor` is the solid `focusRing` (`starless.dart:272`), so a focused title or outline row fills with the ring color |
| Dialog barrier | **Gap.** Without an explicit color, `showScaleDialog` uses `Colors.black54` (`surface_dialog.dart:19-23`), not `scrim`. Affects GitHub import and commit, publishing, and confirmations |
| Text fields | Only `hintStyle` is themed. `select.dart:597` and `color_picker.dart:280` build their own borders; Find, commit and publishing use Material's |
| Scrollbar, progress, `ListTile` | Follow `ColorScheme`; acceptable |

`ColorScheme` sets every optional role by hand. All tertiary and `*Fixed`
entries can go, because Flutter supplies fallbacks and nothing here uses them.

## 3. Who decides each value

**Theme author must supply (8):** `canvas`, `surface`, `text`,
`textSecondary`, `textMuted`, `border`, `accent`, `danger`.

**Derived, with an optional override:**

| Token | Suggested default |
| --- | --- |
| `surfaceRaised`, `surfaceInset`, `surfaceHover`, `surfacePressed` | `surface` blended with a little `text` |
| `textHeading` | `text` |
| `grid` | `border` |
| `selection`, `textSelection` | `accent` blended over `surface` |
| `focusRing`, `action` | `accent` |
| `onAccent`, `onAction` | The more readable of `surface` and `text` |
| `dangerFill`, `onDangerFill` | From `danger` |
| Glass tint and border | `surface` and `text` at fixed opacity |
| `shadow`, `scrim` | Black at fixed opacity |

Starless passes overrides wherever its current values differ, so its
appearance does not change. The blend strengths need a visual check with the
second theme.

**Always computed:** the selected and opaque glass fills
(`theme.dart:79-90`), disabled opacity and `ColorScheme`.

**Not themeable:**

- `BSizes`, padding and hit areas.
- Text sizes and line heights. Titles, the inline URL panel and select widths
  are measured from them (`media_element_view.dart:81-100`,
  `canvas_title.dart:61`).
- Glass blur and halo. The halo size feeds the blur-skipping calculation
  (`canvas_view.dart:406-407, 1530`).
- Drawing presets and saved content colors.
- `SurfaceStyle`. Keep it a user setting, because it also decides the
  background **saved into new blocks** (`canvas_view.dart:1044-1045`). Saved
  glass blocks stay glass in Solid mode, so every theme needs glass colors.

**Syntax:** both atom-one maps group their scopes identically. Eight colors
plus the base text color reproduce them: `comment`, `keyword`, `tag`,
`literal`, `string`, `number`, `title` and `type`. One shared function can
expand these to scopes, replacing both imports and the hex matching. The
`root` entry has no effect: neither highlighter looks it up.

## 4. What JSON will need

| Topic | Recommendation | Affects design now? |
| --- | --- | --- |
| Token names | JSON keys equal the Dart field names. Rename before any file ships | **Yes** |
| Theme id | Stable string such as `starless-dark`, separate from the display name | **Yes** |
| Required and derived values | Same split for Dart and JSON themes | **Yes** |
| Syntax | A small set of named colors, never raw highlighter scopes | **Yes** |
| Built at runtime | The mapping must accept any definition, not top-level constants | **Yes** |
| Bad or missing theme | An unknown id shows the default and leaves the saved id alone | **Yes**, for ids |
| Inheritance | None in v1. Overriding `accent` on a finished theme would keep the old theme's derived fills. "Customize" should export a complete file | Decide now, build later |
| Schema version | Required `"version": 1`; reject unknown versions | No |
| Color format | `#RRGGBB` or `#RRGGBBAA`. Documents already use uppercase `#RRGGBB` (`document_codec.dart:131`). The theme preview prints alpha first (`theme_preview.dart:130`) | No |
| Structural checks | Reject unknown keys, bad colors and long names. Require an opaque `canvas`, since simulated glass is painted over it | No |
| Contrast | Warn, do not reject. Starless Light itself has muted text at 4.10:1, accent text at 3.73:1 and comments at 2.58:1 | No |
| Fonts | Separate UI and code names from the existing catalog, with the bundled fallback. Loading is asynchronous and covers weights 400 and 600 only (`fonts.dart:23-44`) | No |
| Storage | A separate store under `settings/`, with the decoder in `theme/`. Startup must survive a bad file | No |
| Sync | Preferences are local today and are not part of library export. Treat theme sharing as file import and export first | No |

## 5. Performance and stale values

**What rebuilds.** Every widget that reads `BTheme` or `Theme`. The workspace
widget itself is protected (`app.dart:111`). That is fine once per change, but
two things multiply it:

- `BTheme` has no equality and `_styledTheme` creates a new one each build.
  Even a surface-style change therefore runs the 200 ms theme animation.
- On each animation frame, mounted Markdown blocks get a new style sheet and
  parse again (fork `widget.dart:357-368`), and the canvas recalculates every
  element's glass footprint (`canvas_view.dart:402-417`).

Turning the animation off with `themeAnimationStyle: AnimationStyle.noAnimation`
makes it one rebuild. It also removes the need for the second `Theme` in
`app.dart:138` and about 55 lines of `lerp` code.

**Stale values.** I found one: the Settings barrier color is read when the
dialog opens (`canvas_page.dart:130`). Changing theme inside Settings leaves
the old dimming color until it closes. Low impact.

**Checked and safe:**

- Painters compare their colors in `shouldRepaint`.
- The canvas view recalculates its cached halo, glass flag and background when
  the theme changes.
- Dialogs follow a live change, because the theme sits above the navigator.
- `ZoomControl`'s static sizes come from `BSizes`, which stays fixed.
- `starlessLightThemeData` and `starlessDarkThemeData` are cached top-level
  values. That is safe for built-in themes, but not a pattern for user themes.

## Recommended design

A flat list, where Starless Light and Starless Dark are two themes. Each has a
brightness, so dark-only themes need no special case.

```dart
// lib/theme/theme_definition.dart
@immutable
final class ThemeDefinition {
  const ThemeDefinition({
    required this.id,
    required this.name,
    required this.brightness,
    required this.colors,
    required this.syntax,
  });

  final String id; // Saved in preferences. Never rename.
  final String name;
  final Brightness brightness;
  final BColors colors;
  final SyntaxColors syntax;
}

// lib/theme/theme.dart: required inputs, then overridable defaults.
@immutable
class BColors {
  BColors({
    required this.canvas,
    required this.surface,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.border,
    required this.accent,
    required this.danger,
    Color? surfaceHover,
    Color? action,
    Color? onAction,
    // ...the other optional roles from section 3
  }) : surfaceHover = surfaceHover ?? _blend(text, 0.06, surface),
       action = action ?? accent,
       onAction = onAction ?? _readableOn(action ?? accent, surface, text);
  // ...fields
}

// lib/theme/theme_data.dart: the only ThemeData mapping.
ThemeData buildThemeData(ThemeDefinition theme, SurfaceStyle surfaceStyle) { ... }

// lib/theme/themes.dart
final builtInThemes = [starlessDark, starlessLight, x];
ThemeDefinition themeById(String? id) =>
    builtInThemes.firstWhere((theme) => theme.id == id, orElse: () => starlessDark);
```

A new theme is then one short file and one list entry:

```dart
final x = ThemeDefinition(
  id: 'x-dark',
  name: 'X Dark',
  brightness: Brightness.dark,
  colors: BColors(
    canvas: const Color(0xff101418),
    surface: const Color(0xff1b2128),
    text: const Color(0xffd8dee6),
    textSecondary: const Color(0xffaab4c0),
    textMuted: const Color(0xff8a95a3),
    border: const Color(0xff333c47),
    accent: const Color(0xff6fb1d6),
    danger: const Color(0xffe08a8a),
  ),
  syntax: const SyntaxColors(
    comment: Color(0xff8a95a3),
    keyword: Color(0xffc3a6dd),
    tag: Color(0xffe0a0a0),
    literal: Color(0xff7cc4c9),
    string: Color(0xff9cc79a),
    number: Color(0xffd6b48a),
    title: Color(0xff6fb1d6),
    type: Color(0xffd9c58a),
  ),
);
```

`AppearanceController` holds the selected definition and saves its id.
`MaterialApp` receives one `theme`. `BGeo` and text sizes stay shared.

### Alternatives

1. **Theme families with light and dark variants.** Better if "follow the
   system" matters soon. It keeps two settings and must define what happens for
   a dark-only theme. With the flat list, system support can come later as a
   preferred light id and a preferred dark id.
2. **An enum of tokens with a color map.** Serialization, equality and preview
   swatches come almost free. A missing color becomes a runtime error instead
   of a compile error, and widgets lose plain field access.

## Steps

Each step leaves the app working. Steps 1 to 5 are needed for a second theme.

| # | Step | Complexity |
| --- | --- | --- |
| 1 | Move the mapping, typography, geometry and button style out of `starless.dart` into `buildThemeData`. Keep the two `starless…ThemeData` names, since about 30 test files use them | Small |
| 2 | Turn off the theme animation. Reduce `lerp` to a switch and remove the second `Theme` | Small ↓ |
| 3 | Replace the raw syntax maps with `SyntaxColors` | Small ↓ |
| 4 | Clean up the tokens: add `onAccent`, `action`, `onAction` and danger fills; delete unused ones; rename; add derived defaults; remove `isDark` and the literals | Medium |
| 5 | Add ids and the theme list. Replace `ThemeMode` in the controller, `main.dart`, `app.dart`, Settings, previews, tests and docs | Medium |
| 6 | Fill the Material gaps: dialog barrier, ink highlight and focus, shared field borders; trim `ColorScheme` | Medium ↓ |
| 7 | Use `selection` for every selected fill | Small |
| 8 | Add the second theme. Test unknown-id fallback, and check contrast for every listed theme | Small |
| Later | JSON decoding, validation, storage, import and export, theme fonts | Large |

Step 4 should match current pixels except for `resizeHandle`. Steps 6 and 7
change visible states, so they need a visual check.

## Can wait until JSON

Schema version, color parser, validation messages, contrast warnings, theme
fonts, storage, sync, an editor UI, `BColors` equality and themeable radii.

## Decisions for the owner

1. Flat list, or families with a separate light/dark setting?
2. Is "follow the system" wanted soon? It is not supported today.
3. Is losing the 200 ms fade between themes acceptable?
4. Which fill should mean "selected"?
5. Should default drawing and text colors stay fixed across themes? `#B8B8B8`
   is 1.98:1 on a white surface.
6. Should Starless Light's contrast be fixed before it is offered?

## Not verified

- Nothing was run, so rebuild cost and the ink and barrier gaps come from
  reading code, not from profiling or screenshots.
- The derived-color strengths and the example theme have not been seen on
  screen.

## For other audits

- Canvas content: new text saves the fixed `defaultCanvasColor`, so it does not
  follow the theme (`canvas_view.dart:1053-1057`).
- Startup: `web/index.html:38-42` and `main.dart:25-30` hardcode dark colors;
  `web/manifest.json:6` still has Flutter's default blue.
- Inconsistency: four fields build borders differently.
