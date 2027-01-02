# Ownership and dependencies

## Project structure

```text
lib/
  main.dart            # Initialise Flutter and start the app
  app/                 # Compose dependencies and the page; the web or native choice
  canvas/
    document/          # Saved values, JSON, links, outline edits, attachment discovery
    geometry/          # Paths, bounds, hit tests, transforms
    session/           # Document writes, interaction state, undo
    search/            # Find's text index, its worker and the order of results
    input/             # Choose, start, end and cancel gestures; keys
      gestures/        # One class per canvas drag, plus double-clicks
    widgets/           # Controls and colors elements and the view share
    elements/          # What all types share, then one folder per type
    view/              # Grid, toolbar, menus, outline, clipboard, Find dialog
  project/             # Portable file tree: path rules, JSON, ZIP, demo
  library/             # File tree, open canvas, saving, claims between windows, imports
    widgets/           # File picker, file tree and import dialog
  sync/                # What Workspace knows about a sync
    github/            # GitHub UI, API, session and browser boundary
    publishing/        # Folder mirror, Git and their UI on Linux
  attachments/         # Files by reference, their byte storage, and image and PDF checks
  settings/            # Appearance controller and settings UI
  theme/               # Semantic theme, concrete styles, font resources
  ui/common/           # App-wide Flutter primitives and the canvas title
test/                  # Mirrors the owner of each behavior
```

Create a folder when it has a responsibility. Code folders carry a short `README.md` that
says what belongs there and what goes elsewhere. Keep file lists and allowed imports out of it.

## Allowed dependencies

This table gives the reasons. The [import test](../../test/architecture/import_boundaries_test.dart)
holds the exact imports.

Use [Squadron](../adr/0011-use-squadron-for-background-workers.md) for work that must run off the UI thread. Build tooling is shared; services and their runtime lifetimes belong to the calling feature. Workers do not own document writes or durability.

| Owner | May depend on | Boundary |
| --- | --- | --- |
| `app` | All feature entry points | Constructs dependencies and connects lifetimes. Only its platform files open the stores. Only they and `shared_canvas.dart` know which sync there is. |
| `canvas/document` | Value types, pure attachment reference validation and serialization support | No widgets, theme lookup, loading, storage, or browser APIs. |
| Attachment discovery, in `canvas/document` | Document values, Markdown and LaTeX parsers, attachment reference predicate | Reads element content only. No byte I/O, path resolution, or editor dependencies. |
| `canvas/geometry` | Document values and graphics/math primitives | Computes geometry without application state or I/O. |
| `canvas/session` | Document, geometry, Flutter's `foundation` | The only writer of the open document. No widgets or I/O. |
| `canvas/search` | Document, geometry, session | The worker service imports no app code. |
| `canvas/input` | Document, geometry, session, Flutter input/notifier primitives | No widget construction. |
| `canvas/widgets` | The canvas folders above except `search`, Flutter, theme, shared UI | Controls shared by elements and the view. |
| `canvas/elements` | The same, `canvas/widgets`, attachments | Requests edits; never writes document fields. Element types never import each other. |
| `canvas/view` | Every canvas folder, attachments, Flutter, theme, shared UI, grid | Requests edits; never writes document fields. The clipboard constructs no widgets. |
| `project` | Document, attachment discovery, attachment contracts | The portable tree. No networking. |
| `library` | Document, attachment discovery, attachments, GitHub destination values, `project`, platform storage in concrete stores | No editor or GitHub networking imports; widgets additionally use Flutter, theme, and shared UI. |
| `sync` | Library, `project`, attachments, notifications | Only the contract between Workspace and a sync. |
| `sync/github` | `sync`, GitHub/mediator HTTP and browser APIs, library, `project` and attachment contracts, Flutter/theme/shared UI | Owns GitHub UI, session controller, transport orchestration, and browser boundary. |
| `sync/publishing` | `sync`, library, `project` and attachment contracts, files and Git processes, Flutter/theme/shared UI | Owns the mirror, publishing records, Git and the native Sync UI. |
| `settings` | Flutter, theme, shared UI, canvas background values | Owns the appearance controller and Settings UI. Receives sync content and transfer callbacks. |
| `attachments` | Byte, image and PDF primitives, the system clipboard and platform storage | Browser imports stay in the browser implementation. |
| `ui/common` | Flutter, theme and `provider` | Never imports a feature. |
| `theme` | Flutter, font and highlighting dependencies | Never imports features or app composition. |

### Exceptions

The goal is code that is easy to maintain, not perfect layers. A small, direct shortcut can be
better than another layer, but **only the owner decides that**. If you think an exception is
right, stop. Suggest it with the reason and the clean alternative, and wait for a clear yes. An
accepted exception is never a reason for another one. Never loosen the import table, or work
around it, to make a change pass.

Accepted exceptions:

- `sync/github/github_sync.dart` opens its commit dialog directly. The commit checks right after
  the dialog that the canvas is still the same, so one function shows the whole order.

## Document ownership

The document library keeps sealed element values and private codec helpers in
Dart parts alongside generated serialization. Geometry uses ordinary imports.
Published document collections are unmodifiable copies; unchanged immutable
elements and stroke samples may be shared between snapshots. `Offset`, `Size`,
`Rect`, and `Color` are suitable value types. Element colors use `CanvasColor`: the
document owns the preset names, the theme owns how they look, and the editor joins
the two while painting. The shared color picker stays generic, so it never imports
the document. Saved enums belong to the
document; background builders and syntax-highlighting mappings belong to
presentation. Font-download availability does not determine document validity.
`MediaElementData.url` stores raw user content. The pure, use-time URI resolver,
media classification and link recognition live in `canvas/document/` and never
rewrite saved values. Canvas clipboard, project, and library transfer
code preserve source strings while retaining structural and attachment
validation. The library does not import the editor.

Frames and members share the flat element list. The document validates
membership references and stores each element's own lock. `EditorSession`
resolves membership and inherited locks. Geometry defines the frame hit
regions, and the editor measures the tab using the current text style.

Keep one in-memory representation per concept. Convert JSON and color formats
at boundaries, validate external structure and attachments, and enforce
document invariants on edits.

## App and library ownership

`app/app.dart` owns the `AppearanceController` from `settings/`, which holds the theme and
saves each choice in order. `theme/themes.dart` lists the themes and their ids.
`web/index.html` picks the saved theme for the loading page itself, because Dart has not
started yet; afterwards the app keeps that page in step. A share route provides no
controller, so its Settings omits Appearance while the saved theme still applies. Settings
preferences are independent of document history, and changing the theme never rewrites
saved content.

`Workspace` and `SharedCanvas` create and dispose their open session, attachments and
notifications, and provide them to the page below under the
[Provider rules](../adr/0015-provider-for-shared-widget-state.md). Workspace also provides
the library. Never provide the saved attachment store above both of them.

Workspace passes each new document to the library, replaces the editor when the library
opens or overwrites a canvas, picks the files to import and owns the transfer callbacks of
Settings. It blocks the canvas only while an edit would get lost: while an import is stored,
and while the canvas is saved before closing the app or leaving for GitHub. The open import
dialog is the import: it holds every phase, and closing it stops the work at the next step.

`LibraryController` alone knows whether this window still has its canvas, and decides what
happens to unsaved work when it does not. Workspace only shows that state: it covers the
canvas and keeps the file picker in front of the cover. Durability is in
[persistence](persistence.md).

`app/app_platform.dart` selects web or native composition at compile time. At startup it
builds one `PlatformServices`: the library and attachment stores, file picking, and, where
they exist, the sync and the share link that the app was opened with. Tests build their own.

### Sync

Workspace holds at most one [`Sync`](../../lib/sync/sync.dart) and doesn't know which one.
It creates and starts it after the library has loaded, and keeps it across Settings opens and
canvas switches. If that fails, a notification says so and the canvas opens anyway. A sync
may use only what `SyncHost` lends it. It follows the open canvas through `SyncedLibrary`, the
part of `LibraryController` that offers no way to edit, rename, delete or replace a canvas.

In each folder a setup file joins the workflow with its settings widget, so the workflow never
imports that widget. The folder mirror gets its dialogs from the widget as callbacks. GitHub
opens its commit dialog itself, which is an [accepted exception](#exceptions).

- **Linux** uses the folder mirror, bound to the private support directory. There is no
  native GitHub client or share route.
- **Web** uses GitHub if the build names an HTTPS mediator and a public GitHub App slug.
  Hosted builds get both from `GITHUB_MEDIATOR_URL` and `GITHUB_APP_SLUG`. The Docker build
  uses the browser's HTTPS origin and loads the slug from there at startup.

The library stores GitHub destinations and baselines. Installation IDs and credentials
remain in memory.

## Design and file rules

- Keep one owner for each state, policy, and lifecycle. Share rules whose
  consumers must change together; an abstraction must remove existing
  duplication, enforce an invariant, or isolate an external boundary.
- Extend actual variation points. Explicit exhaustive dispatch is appropriate
  for the closed set of element types; a shared contract promises only behavior
  every implementation supports, and consumers receive only needed operations.
- Keep related small declarations together; remove obsolete paths, unused
  options, and speculative flexibility. Equal numeric values do not establish
  that two values have the same meaning.
- Use descriptive `snake_case` Dart filenames and one element vocabulary:
  `TextElement` is saved data, `TextElementView` renders it,
  `TextMarkdownField` retains Flutter resources, `PenGesture` draws one stroke,
  `EditorSession` owns an editing lifetime, and `CanvasStore` persists. Avoid vague
  `manager`, `helpers`, and `utils` buckets.
- Use ordinary imports for independent components. Reserve `part` for generated
  code or a genuinely inseparable Dart library. Sealed variants may share one
  file. Keep feature widgets with their feature.
