# Use Provider for shared widget state

Status: accepted; implemented

Date: 2026-12-28

## Context

Shared objects such as the open `EditorSession`, the attachment store and the
notification controller reached widgets through layers of constructor
parameters. Many layers only passed them along. Two broad rebuilds, in
`CanvasView` and `Workspace`, kept everything current, so one step of a drag
rebuilt the toolbar, title, panels, menu and outline although none of them
had changed.

## Decision

Widgets find shared objects with `provider`. Plain classes, such as
`CanvasInput` and `CanvasClipboard`, keep receiving what they need through
their constructors. Nothing stores a `BuildContext`.

Owners stay owners. The class that creates an object also disposes it, and
exposes it with a `.value` provider in the smallest subtree that needs it.
`Workspace` and `SharedCanvas` each provide their own session, attachment
store and notifications, so a shared link can never reach saved attachments.

Rebuild only what changed:

- Use `context.select` in the smallest widget that shows a value, and
  `context.read` in callbacks. Do not `watch` the session, canvas input,
  library or GitHub sync.
- Selectors run on every notification, including each pointer move while
  dragging. In widgets mounted once per element, keep them to field reads and
  lookups by ID.
- Keep narrower signals where many mounted elements listen, such as
  `EditorSession.toolListenable` and the per-element render states. One
  selector per element would run for every element on every pointer move.

Dialogs open on the root navigator, above these providers. Pass their
contents explicitly.

## Alternatives

- **Constructor parameters and callbacks:** no dependency, but each new
  consumer changes every layer above it.
- **Riverpod, Bloc or signals:** they also solve this, with more concepts or
  a larger rewrite. The existing `ChangeNotifier` classes work with Provider
  unchanged.
- **A service locator:** hides dependencies and cannot give a shared link
  its own store by position in the tree.

## Consequences

A widget that shows session state must select it. A missing select shows
stale content instead of being hidden by a broad rebuild, so tests cover both
that affected widgets update and that unaffected widgets do not rebuild.
Isolated widget tests wrap their subject with the shared `provideEditor`
helper.
