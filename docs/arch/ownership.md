# Ownership and dependencies

## Project structure

```text
lib/
  main.dart                         # Initialise Flutter and start the app
  app/
    app.dart                         # Compose dependencies, theme, and root UI
    platform_services.dart           # What the platform supplies to the app
    workspace.dart                   # Connect editor, library, settings lifetimes
    canvas_page.dart                 # Compose the canvas, title, controls and dialogs
    canvas_cover.dart                # Covers a canvas that another window has or deleted
    canvas_chrome.dart               # Place the floating controls
  sync/
    sync.dart                        # What Workspace knows about a sync, and what it lends one
    github/                          # GitHub UI, API, session, and browser boundary
    publishing/                      # Folder mirror, Git and their UI on Linux
  canvas/
    document/                        # Saved values, JSON, links, outline edits, attachment discovery
    geometry/                        # Paths, bounds, hit tests, transforms
    session/                         # Document writes, interaction state, undo
    search/                          # Find's text index, its worker and the order of results
    input/                           # Choose, start, end and cancel gestures; keys
      gestures/                      # One class per canvas drag, plus double-clicks
    widgets/                         # Controls and colors elements and the view share
    elements/                        # What all types share, then one folder per type
      markdown/                      # The field Text blocks and shape labels share
      previews/                      # Previews of element options and cards
    view/                            # Grid, toolbar, menus, outline, clipboard, Find dialog
  project/                           # Portable file tree: path rules, JSON, ZIP, demo
  library/
    canvas_library.dart               # The file tree, its rules and its stored form
    github_metadata.dart              # Local GitHub destination and baselines
    library_controller.dart           # The open canvas, saving and file actions
    canvas_import.dart                # Plans an import and merges it into the library
    canvas_store.dart                 # Claims, and the rules for reading and saving canvases
    canvas_store_web.dart             # IndexedDB transactions and messages between windows
    canvas_store_native.dart          # SQLite transactions
    widgets/                          # File picker, file tree and import dialog
    previews/
  attachments/
    attachments.dart                  # Store files by reference, never changing their bytes
    media_files.dart                  # Read dropped, pasted and picked files
    attachment_store.dart             # Byte-storage contract
    attachment_reference.dart        # Pure canvas-relative reference validation
    image_import.dart                 # Validate local images and PDFs before upload
    attachment_store_web.dart         # Browser implementation
    attachment_store_native.dart      # Desktop media files
  settings/                          # Appearance controller and settings UI
  theme/                             # Semantic theme, concrete styles, font resources
  ui/
    common/                          # App-wide Flutter primitives and the canvas title
    previews/                        # Previews of those primitives
test/                                # Mirrors the owner of each behavior
```

Create a file or folder when it has a responsibility; this tree does not require
empty scaffolding.

Code folders carry a short `README.md` that says what belongs there and what
goes elsewhere. Keep file lists and allowed imports out of it. The
[import test](../../test/architecture/import_boundaries_test.dart) holds the
exact imports.

## Allowed dependencies

Use [Squadron](../adr/0011-use-squadron-for-background-workers.md) for work that must run off the UI thread. Build tooling is shared; services and their runtime lifetimes belong to the calling feature. Workers do not own document writes or durability.

| Owner | May depend on | Boundary |
| --- | --- | --- |
| `app` | All feature entry points | Constructs dependencies and connects lifetimes. |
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

`main.dart` initializes Flutter and starts the app. `app/app.dart` constructs
dependencies. It owns the `AppearanceController` from `settings/`, which holds
the theme and saves each choice in order. `theme/themes.dart` lists the themes
and their ids. `web/index.html` picks the saved theme for the loading page
itself, because Dart has not started yet; afterwards the app keeps that page in
step. A share route provides no controller, so its Settings omits Appearance
while the viewer's saved theme still applies.

`Workspace` and `SharedCanvas` create and dispose their open session,
attachment store connection and notifications, and provide them to the page
below under the [Provider rules](../adr/0015-provider-for-shared-widget-state.md).
Workspace also provides the library. A shared canvas provides
only its temporary objects. Never provide the saved attachment store above
both of them.

Workspace owns the open editor session and passes its documents to the
library. It also picks the files to import, opens the import dialog, and owns
settings transfer callbacks and editor replacement after durable
overwrite. The open dialog is the import: it holds every phase, and closing it stops
the work at the next step. It blocks the canvas only while an edit would get lost: while an import is
stored, and while the canvas is saved before closing the app or leaving for GitHub. Settings preferences are
independent of document history, and changing the theme never rewrites saved
content. Library durability details are in [persistence](persistence.md).

`LibraryController` alone knows whether this window still has its canvas, and decides what
happens to unsaved work when it does not. Workspace only shows that state: it covers the
canvas and keeps the file picker in front of the cover.

`app/app_platform.dart` selects web or native composition at compile time. At startup it
builds one `PlatformServices`: the library and attachment stores, file picking, and, where
they exist, the sync and the share link that the app was opened with. Tests build their own.
Platform-specific workspace events own pointer and visibility subscriptions. On web they
also say when the person returns to the page.

Workspace holds at most one [`Sync`](../../lib/sync/sync.dart) and doesn't know which one.
It creates and starts it after the library has loaded, and keeps it across Settings opens and
canvas switches. If that fails, a notification says so and the canvas opens anyway. A `Sync` has a settings widget. GitHub also has a title action and share
links. `SyncHost` is everything a sync may use: the library, attachments, notifications, the
input block, and the import dialog. A sync follows the open canvas through
`LibraryController`. In each folder a setup file joins the workflow with its settings widget,
so the workflow never imports its UI. CanvasPage and Settings accept generic title actions
and Sync content.

- **Linux** uses the folder mirror, bound to the private support directory. There is no
  native GitHub client or share route.
- **Web** uses GitHub if the build names an HTTPS mediator and a public GitHub App slug.
  `github_browser.dart` reads them and supplies the sign-in callbacks. Hosted builds get both
  from `GITHUB_MEDIATOR_URL` and `GITHUB_APP_SLUG`. The Docker build uses the browser's HTTPS
  origin and loads the public slug from its own origin at startup.

The GitHub feature owns session restoration, repository discovery and validation, baseline
comparison, and GitHub transport and browser navigation. The library stores destinations and
baselines. Installation IDs and credentials remain in memory.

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
  `EditorSession` owns an editing lifetime, `CanvasStore` persists, and
  `DocumentCodec` converts representations. Avoid vague `manager`, `helpers`,
  and `utils` buckets.
- Use ordinary imports for independent components. Reserve `part` for generated
  code or a genuinely inseparable Dart library. Sealed variants may share one
  file. Keep feature widgets with their feature.
