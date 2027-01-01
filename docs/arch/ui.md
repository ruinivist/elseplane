# UI architecture

The [theme guide](theme.md) says which color, text style, size, icon and shared
widget to use.

## Ownership

- App-wide Flutter primitives live in `lib/ui/common/`, including the canvas
  title. Canvas controls that elements and the view share live in
  `lib/canvas/widgets/`, and the page with its chrome in `lib/app/`. Feature widgets stay with their owning
  feature.
- `ui/common` depends on Flutter and theme, never on a feature. The theme owns
  the color roles, the list of named themes, text styles, syntax colors and
  the fixed spacing, sizes, corners and motion. Components own their layout details;
  equal numeric values alone do not establish shared meaning.
- Components read semantic `BTheme` values internally. Do not expose visual
  overrides without a concrete product requirement. Expose behavior parameters
  required by current consumers, not speculative flexibility.
- Buttons, menu rows and list rows draw their states through
  `lib/theme/control_style.dart`, and inherit them from the app theme where they
  can. The switch track, slider thumb and fields draw their own. Use
  `SurfaceIconButton` when an action needs its own surface; keep feature
  layout and selection local. Retain shared primitives only with production
  consumers.

## Sync presentation

Settings owns section navigation and its responsive layout. Workspace supplies
Linux publishing or web GitHub content for Sync. Linux keeps publishing
controls in Settings only. Web GitHub uses the shared searchable select and
themed buttons, with setup feedback in the section. Workspace opens the library's
[import dialog](../specs/github-sync-ux.md#import) for Sync and for files.
Canvas chrome lays out the generic title indicator and action. The title keeps
the name in place while hover or descendant focus reveals the action. It also
provides a generic widget slot directly below the title for workspace
notifications. Page controls select the values they show, so a canvas edit
rebuilds only the controls it changes; see the
[Provider rules](../adr/0015-provider-for-shared-widget-state.md). The slot follows title wrapping, stays clear of toolbar and tool
options, and participates in chrome layout rather than a workspace-root overlay;
it reserves no viewport clearance. GitHub supplies notification copy and its
**Check GitHub** action for uncertain commits.

## Dependencies and reuse

- Use `scroll_animator` 0.3.0 with `ChromiumEaseInOut` for smooth pointer
  scrolling.
- Keep spatial rendering, culling, navigation mechanics, and generic overlap
  calculations in the owned `infinite_lazy_grid` library. Expose non-mutating
  arrangement calculation there; commit its result through editor operations.
- Use the `flutter_markdown_plus` fork's exposed styling API first. Modify the
  fork when its rendering mechanics cannot achieve required styling.
- `lib/canvas/elements/media/media_element_view.dart` owns one private
  `_MediaBody` for shared tap, drag, cancellation, device filtering, sizing, and
  resize animation. Image content keeps its image clip and selection border;
  `MediaLinkCard` remains the link content, with only the keyboard and semantics
  wrapper around the shared body. Link cards show resolved host and path without
  scheme, query, or fragment; raw text is only the fallback when resolution
  fails. Media resources stay with their existing resource owner. Do not add
  provider-specific widgets or a generic media framework.
- Local PDFs reuse the Code title tab and the shared Media body. The
  [reader](../specs/interaction-model.md#pdf-viewing) uses a lazy Flutter list
  of PDFium pages so ordinary scroll routing still applies. Use an opaque
  toolbar fill to preserve contrast over arbitrary document colors.
- Isolate platform implementations and reuse installed dependencies.

## Previews and tests

Reusable UI widgets have annotated previews. Shared primitive and preview tests
belong under `test/ui/`; canvas-specific controls are tested
under the `test/canvas/` folder that mirrors theirs. Verify behavior and failure boundaries, not theme-token
values. Mirror behavior tests with their owner, check import boundaries, and
verify web only at this stage. Keep the interaction model current;
implementation shortcuts do not silently redefine it.
