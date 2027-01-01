# Architecture map

Status: snapshot of the code on 2026-12-28 after the
[Provider migration](adr/0015-provider-for-shared-widget-state.md)

This page shows how the code is wired today, so we can discuss a cleaner design.
It is not the contract. The rules live in [Architecture](arch/README.md) and
[ownership](arch/ownership.md). Where the two differ, this page shows the code
and [section 9](#9-where-the-boundaries-blur) lists the difference.

Read it top to bottom the first time. Each section zooms in one step.

1. [The whole app](#1-the-whole-app)
2. [What lives how long](#2-what-lives-how-long)
3. [The saved data](#3-the-saved-data)
4. [Inside the editor](#4-inside-the-editor)
5. [How an edit happens](#5-how-an-edit-happens)
6. [Saving](#6-saving)
7. [Import, export and sync](#7-import-export-and-sync)
8. [What one element type touches](#8-what-one-element-type-touches)
9. [Where the boundaries blur](#9-where-the-boundaries-blur)

**Colors mean the same thing in every flowchart:**

```mermaid
flowchart LR
  a[App wiring]:::app
  v[UI: widgets and dialogs]:::view
  l[Logic: state and rules]:::logic
  d[Saved values]:::data
  s[Storage and network]:::io
  a ~~~ v ~~~ l ~~~ d ~~~ s
  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

## 1. The whole app

An arrow means "imports". Red dashed arrows are the editor reaching into other
features. Everything that draws UI also imports `theme/` and `ui/common/`; those
arrows are left out.

```mermaid
flowchart TB
  app["<b>app/</b><br/>startup, Workspace, platform choice"]:::app
  editor["<b>canvas/editor/</b><br/>everything about the open canvas"]:::view
  github["<b>github/</b><br/>web sync, share links"]:::logic
  publishing["<b>publishing/</b><br/>Linux folder mirror and Git"]:::logic
  library["<b>library/</b><br/>files, folders, save queue, transfers"]:::logic
  settings["<b>settings/</b><br/>settings dialog"]:::view
  geometry["<b>canvas/geometry/</b><br/>bounds, paths, hit tests"]:::logic
  document["<b>canvas/document/</b><br/>saved canvas values and JSON"]:::data
  attachments["<b>attachments/</b><br/>image and PDF bytes"]:::io

  app --> editor
  app --> github
  app --> publishing
  app --> library
  github --> library
  publishing --> library
  editor --> geometry
  editor --> document
  editor --> attachments
  geometry --> document
  library --> document
  library --> attachments
  settings --> document
  document -->|"path check only"| attachments
  editor -.->|"SettingsDialog"| settings
  editor -.->|"CanvasTitle"| library

  linkStyle 14,15 stroke:#dc2626,stroke-width:2px
  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

`app`, `github` and `publishing` also import `document` and `attachments`
directly. Those arrows are left out too. So is one small shared helper,
[attachment_references.dart](../lib/canvas/attachment_references.dart), which
sits directly in `canvas/`.

| Folder | Lines | Job | Start reading at |
| --- | ---: | --- | --- |
| `app/` | 1,200 | Creates everything and connects the features | [workspace.dart](../lib/app/workspace.dart) |
| `canvas/editor/` | 15,300 | Shows and edits one open canvas | [editor_session.dart](../lib/canvas/editor/editor_session.dart) |
| `canvas/document/` | 1,700 | Defines what a saved canvas contains | [canvas_document.dart](../lib/canvas/document/canvas_document.dart) |
| `canvas/geometry/` | 600 | Pure math on document values | [element_geometry.dart](../lib/canvas/geometry/element_geometry.dart) |
| `library/` | 3,500 | Owns the file tree and saves it | [library_controller.dart](../lib/library/library_controller.dart) |
| `attachments/` | 500 | Reads and writes media bytes | [attachment_store.dart](../lib/attachments/attachment_store.dart) |
| `github/` | 3,100 | Commits, imports and share links on web | [github_sync.dart](../lib/github/github_sync.dart) |
| `publishing/` | 1,400 | Mirrors the library to a folder and Git on Linux | [publisher_native.dart](../lib/publishing/publisher_native.dart) |
| `settings/` | 700 | Settings dialog and theme choice | [settings_dialog.dart](../lib/settings/settings_dialog.dart) |
| `ui/common/`, `theme/` | 3,800 | Shared widgets and colors | [theme.dart](../lib/theme/theme.dart) |

Lines are handwritten code, rounded. The editor is about 40% of the app.

## 2. What lives how long

An arrow means "creates or owns". The boxes group objects by lifetime, which
explains much of the wiring: switching canvases replaces the whole inner group
while `Workspace` and `CanvasView` stay.

```mermaid
flowchart TB
  subgraph APP["Whole app run"]
    main["main.dart"]:::app
    root["ElseplaneApp"]:::app
    look["AppearanceController<br/>theme"]:::logic
    stores["LibraryStore, AttachmentStore<br/>web or native version"]:::io
  end

  subgraph WS["One workspace"]
    workspace["<b>Workspace</b><br/>connects editor, library and sync"]:::app
    libctl["<b>LibraryController</b><br/>file tree and save queue"]:::logic
    ghsync["GitHubSync<br/>web, when configured"]:::logic
    pub["NativePublisher<br/>Linux"]:::logic
    notes["NotificationController"]:::logic
    page["CanvasPage<br/>title, toolbar, options, dialogs"]:::view
    view["<b>CanvasView</b><br/>draws the canvas"]:::view
    grid["LazyCanvasController<br/>pan, zoom, culling"]:::view
  end

  subgraph CANVAS["One open canvas"]
    session["<b>EditorSession</b><br/>document, selection or open field, tool"]:::logic
    history["EditorHistory<br/>50 undo steps"]:::logic
    input["CanvasInput<br/>pointer gestures"]:::logic
    gesture["Active gesture<br/>one per press"]:::logic
    keys["CanvasShortcuts"]:::logic
    clip["CanvasClipboard"]:::logic
    search["CanvasSearchClient<br/>background worker"]:::logic
    res["ElementResources<br/>one per element, except arrows<br/>text controllers, focus, images"]:::view
  end

  main --> root
  main --> stores
  root --> look
  root --> workspace
  workspace --> libctl
  workspace --> ghsync
  workspace --> pub
  workspace --> notes
  workspace --> page
  workspace --> session
  page --> view
  view --> grid
  view --> input
  view --> keys
  view --> clip
  view --> search
  view --> res
  input --> gesture
  session --> history

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

- `Workspace` creates the `EditorSession`, but `CanvasView` creates the input,
  shortcut, clipboard and search objects around it.
- `Workspace` provides the session, library, sync, attachment store and
  notifications to the widgets below it. `CanvasView` provides `CanvasInput`.
  Widgets look these up instead of receiving them as parameters. Provider does
  not own anything: each creator still disposes what it made.
- Elements scrolled out of view lose their widgets. `ElementResources` live
  outside those widgets, so text cursors, scroll positions and images survive.
- A GitHub share link opens [`SharedCanvas`](../lib/app/shared_canvas.dart)
  instead of `Workspace`. It reuses `CanvasPage` but provides its own session,
  notifications and in-memory attachment store, and never touches the saved
  library.

## 3. The saved data

All of these are immutable. An edit makes a new `CanvasDocument` and reuses the
elements that did not change.

```mermaid
classDiagram
  direction TB
  class CanvasLibrary {
    files
    currentId
    githubDestination
  }
  class CanvasFile {
    name
    parentId
    githubBaseline
  }
  class CanvasDocument {
    version
    background
    viewport
  }
  class CanvasOutlineNode {
    elementId
    children
  }
  class CanvasElementData {
    <<sealed>>
    id
    locked
    autoArrange
  }
  class FrameElementData {
    name
    position, size
  }
  class FrameMemberData {
    <<sealed>>
    frameId
    autoFrame
  }
  class ArrowElementData {
    start, controls, end
    startAttachment
    endAttachment
  }

  CanvasLibrary *-- "many" CanvasFile
  CanvasFile *-- "0..1" CanvasDocument : a folder has none
  CanvasDocument *-- "many, back to front" CanvasElementData
  CanvasDocument *-- "many" CanvasOutlineNode
  CanvasElementData <|-- FrameElementData
  CanvasElementData <|-- FrameMemberData
  FrameMemberData <|-- TextElementData
  FrameMemberData <|-- CodeElementData
  FrameMemberData <|-- MediaElementData
  FrameMemberData <|-- ShapeElementData
  FrameMemberData <|-- PenElementData
  FrameMemberData <|-- ArrowElementData
  FrameMemberData ..> FrameElementData : by frameId
  ArrowElementData ..> CanvasElementData : attached by id
```

- Elements sit in one flat list. Frames, arrows and the outline point at other
  elements by ID, never by nesting.
- Media elements hold a URL or an `attachments/<id>` path. The bytes are stored
  separately.
- The library stores GitHub details: the chosen repository, plus the last
  committed version of each canvas (`githubBaseline`).

## 4. Inside the editor

Solid arrows are imports. Dashed red arrows are callbacks that `CanvasView`
passes down, so the logic can ask the view to do things. To keep the lines
readable, arrows that skip a layer are left out: `canvas_view.dart` also imports
the input, session, search, geometry and document files directly.

```mermaid
flowchart TB
  subgraph SHELL["View shell"]
    page["canvas_page.dart<br/>chrome and dialogs"]:::view
    parts["canvas_tool_options.dart<br/>canvas_draft_layers.dart"]:::view
    view["<b>canvas_view.dart</b><br/>2,500 lines, 48 project imports"]:::view
  end

  subgraph PARTS["Element UI"]
    elements["<b>elements/</b><br/>text, code, media, shape, pen, arrow, frame<br/>view, resources and options for each"]:::view
    widgets["<b>widgets/</b><br/>toolbar, outline, find, handles, zoom"]:::view
  end

  subgraph LOGIC["Editor logic"]
    keys["canvas_shortcuts.dart<br/>keyboard"]:::logic
    input["canvas_input.dart<br/>pointers and gestures"]:::logic
    gestures["<b>gestures/</b><br/>draw, select, erase, pan"]:::logic
    clip["canvas_clipboard.dart<br/>copy, paste, file drops"]:::logic
    search["canvas_search_client.dart"]:::logic
    resbase["element_resources.dart<br/>base class, opens and closes fields"]:::logic
    session["<b>editor_session.dart</b><br/>only writer of the document"]:::logic
    history["editor_history.dart"]:::logic
  end

  subgraph VALUES["Values and math"]
    geometry["canvas/geometry/"]:::logic
    document["canvas/document/"]:::data
  end

  page --> view
  page --> widgets
  page --> parts
  view --> parts
  parts --> elements
  view --> elements
  view --> widgets
  view --> keys
  view --> clip
  elements --> widgets
  elements --> resbase
  elements --> input
  widgets --> input
  widgets --> search
  keys --> input
  input --> gestures
  input --> session
  gestures --> session
  clip --> session
  search --> session
  resbase --> session
  session --> history
  session --> geometry
  geometry --> document

  keys -.->|"20 callbacks"| view
  input -.->|"17 callbacks"| view
  clip -.->|"14 callbacks"| view

  linkStyle 24,25,26 stroke:#dc2626,stroke-width:2px
  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

The imports already flow one way: view shell, element UI, logic, values. The
folders hide this, because the `editor/` root holds both the view shell and the
logic. The callbacks are what tie the layers back together.

### What CanvasView does today

| Job | Rough lines |
| --- | ---: |
| Mount and draw elements, controls and tool previews | 540 |
| Build context menus and run ordering commands | 325 |
| Create and connect input, clipboard, shortcuts and search | 210 |
| Work out arrow attachment, snapping and endpoint edits | 200 |
| Rank find results and jump to elements | 155 |
| Create blocks and convert between text and code | 95 |
| Decide which glass cards can skip blur | 80 |
| Move keyboard focus and end editing | 50 |

The rest is transforms, frame commands, drops, lifecycle and small adapters.

## 5. How an edit happens

### Ways in

Every change ends in `EditorSession`, but there are six routes to it.

```mermaid
flowchart LR
  pointer(["Pointer"]) --> input["CanvasInput"]:::logic
  input --> gestures["Drawing gestures"]:::logic
  gestures -->|"new shape, arrow, stroke or frame"| view["CanvasView"]:::view
  input -->|"move, select, erase, duplicate, undo"| session

  keyboard(["Keyboard"]) --> keys["CanvasShortcuts"]:::logic
  keys -->|"undo, tools, duplicate"| input
  keys -->|"arrange, delete, frame, lock"| view

  menu(["Context menu"]) --> view
  view --> session["<b>EditorSession</b>"]:::logic

  typing(["Typing in a block"]) --> res["Element resources<br/>text controllers"]:::view
  res -->|"setMarkdown, setCodeSource"| session

  panels(["Option panels"]) --> options["CanvasToolOptions"]:::view
  options --> session
  toolbar(["Toolbar"]) --> input

  paste(["Copy, paste, file drop"]) --> clip["CanvasClipboard"]:::logic
  clip --> session
  clip -->|"media bytes"| att[("AttachmentStore")]:::io

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

Commands on the current selection have no single home. Duplicate and undo are in
`CanvasInput`, arrange, delete and frame are in `CanvasView`, and copy and paste
are in `CanvasClipboard`. What a command may apply to does have one home:
`EditorSession` answers it for the buttons, group popup, menu and shortcuts.

### Signals out

`EditorSession` has four separate signals. Widgets listen to the first through
Provider's `select`, which rebuilds them only when the value they show changes.

```mermaid
flowchart LR
  session["<b>EditorSession</b>"]:::logic
  session --> any{{"any change"}}
  session --> doc{{"documentChanges"}}
  session --> op{{"operationFinished"}}
  session --> tool{{"toolListenable"}}

  any -->|"select"| chrome["Toolbar, option panels, outline,<br/>menu, cursors, transform controls"]:::view
  any --> view["CanvasView<br/>updates grid and element states"]:::view
  any --> res["ElementResources<br/>refresh text and images"]:::view
  any --> input["CanvasInput<br/>cancels stale gestures"]:::logic
  doc --> ws["Workspace<br/>queues a save"]:::app
  doc --> search["CanvasSearchClient"]:::logic
  op --> input
  tool --> hosts["Element hosts<br/>block clicks while drawing"]:::view

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

No signal rebuilds `CanvasPage` or `CanvasView` as a whole. In a test with 13
shapes, one step of a drag rebuilds 21 widgets: the dragged shape and the grid
layer around it.

### Example: drag a block

```mermaid
sequenceDiagram
  actor User
  participant W as Element widget
  participant I as CanvasInput
  participant S as EditorSession
  participant V as CanvasView
  participant A as Workspace
  participant L as LibraryController
  participant D as LibraryStore

  User->>W: press
  W->>I: pointerDown (starts an object gesture)
  loop each pointer move
    User->>W: drag
    W->>I: move(delta)
    I->>S: move(ids, canvas delta)
    S->>S: build a new CanvasDocument
    S-->>V: any change
    V->>V: update grid position, redraw changed elements
    S-->>A: documentChanges
    A->>L: updateDocument (restarts a 300 ms timer)
  end
  User->>W: release
  W->>I: finish
  I->>V: onDrop (join or leave a frame)
  V->>S: applyDrop
  I->>S: finishOperation (one undo step)
  Note over L: 300 ms without edits
  L->>D: save(next, previous)
```

Typing follows the same path from `EditorSession` onward. It starts at the
block's text controller instead of `CanvasInput`.

## 6. Saving

Canvas documents and media bytes are stored separately. Documents have one
writer. Media bytes have several.

```mermaid
flowchart TB
  ws["Workspace"]:::app -->|"updateDocument"| lib["<b>LibraryController</b><br/>one save queue"]:::logic
  picker["CanvasFilePicker<br/>create, rename, move, delete"]:::view --> lib

  lib --> store{{"LibraryStore"}}:::io
  store --> idb["IndexedDbLibraryStore"]:::io --> idbd[("Browser IndexedDB")]:::io
  store --> sql["SqliteLibraryStore"]:::io --> sqld[("library.sqlite3")]:::io
  codec["LibraryStoreCodec<br/>works out which records changed"]:::logic
  idb --> codec
  sql --> codec

  lib -->|"imports, folder moves"| att{{"AttachmentStore"}}:::io
  clip["CanvasClipboard<br/>paste and drop"]:::logic --> att
  text["Text editor<br/>paste image"]:::view --> att
  media["Media block<br/>pick or paste file"]:::view --> att
  att --> opfs["PlatformAttachmentStore"]:::io --> opfsd[("Browser private files")]:::io
  att --> files["FileAttachmentStore"]:::io --> filesd[("media/ folder")]:::io

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

- [`app_platform.dart`](../lib/app/app_platform.dart) picks the web or native
  version at compile time. The rest of the app sees only the two contracts.
- Pan and zoom changes wait 300 ms in `Workspace`, then go through
  `EditorSession.setViewport` and save like any edit.
- When `LibraryController` changes media bytes, `Workspace` tells the canvas,
  GitHub and the publisher. When `CanvasClipboard` copies bytes between folders,
  only the canvas is told.

| | Web | Linux |
| --- | --- | --- |
| Library | IndexedDB | SQLite, behind a process lock |
| Media | Browser private file system | `media/` folder |
| Sync | `GitHubSync` through the GitHub API | `NativePublisher` through a folder and the `git` command |
| Share links | Yes | No |

## 7. Import, export and sync

ZIP files, GitHub and the Linux mirror share one format, defined in
[canvas_transfer.dart](../lib/library/transfer/canvas_transfer.dart).

### Coming in

```mermaid
flowchart TB
  zip(["ZIP or .canvas.json"]) --> src
  repo(["GitHub repository"]) --> api["GitHubApi"]:::io --> src
  src{{"TransferSource"}}:::io --> decode["decodeTransfer<br/>check everything"]:::logic
  decode --> preview["previewTransferImport<br/>find overwrites"]:::logic
  preview --> askfile["Workspace<br/>file confirm and result dialogs"]:::app
  preview --> askgh["GitHubSync and<br/>GitHub import dialog"]:::view
  askfile --> apply["LibraryController.importTransfer<br/>media first, then library"]:::logic
  askgh -->|"back through Workspace"| apply
  apply -->|"open canvas was replaced"| newed["Workspace creates<br/>a new EditorSession"]:::app

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

### Going out

```mermaid
flowchart LR
  lib["LibraryController"]:::logic --> encode["encodeTransfer<br/>whole tree in memory"]:::logic
  encode --> zip(["ZIP download"])
  encode --> commit["GitHubSync.commit"]:::logic --> api["GitHubApi"]:::io --> gh(["GitHub branch"])
  lib --> mirror["MirrorSource<br/>one file at a time"]:::logic --> folder["Mirror<br/>folder on disk"]:::io
  folder --> git["GitRepository<br/>commit and push"]:::io --> remote(["Git remote"])

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

`Workspace` holds one transfer lock. File transfers, GitHub and the publisher all
take it through callbacks, so two transfers cannot overlap.

## 8. What one element type touches

Shape is the example. Its own folder has five files, and ten files outside the
folder name `ShapeElementData` directly.

```mermaid
flowchart LR
  shape(("Shape"))
  shape --> own["<b>elements/shape/</b><br/>view, resources, options, preview, labels"]:::view

  shape --> value["canvas_element.dart<br/>fields, equality, validation"]:::data
  shape --> doc["canvas_document.dart<br/>can arrows attach?"]:::data

  shape --> attachments["attachment_references.dart<br/>images in the label"]:::logic
  shape --> geo["element_geometry.dart<br/>move, resize, bounds"]:::logic
  shape --> gesture["shape_gesture.dart<br/>drag to create"]:::logic
  shape --> session["editor_session.dart<br/>setMarkdown, resize, rotate"]:::logic
  shape --> input["canvas_input.dart<br/>passes new shapes on"]:::logic
  shape --> search["canvas_search_client.dart<br/>label text"]:::logic

  shape --> view["canvas_view.dart<br/>resources, widget, bounds, glass"]:::view
  shape --> page["canvas_tool_options.dart<br/>options for new and selected shapes"]:::view

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

Arrow touches 11 files outside its folder, Text 10, Media 10, Code 9, Frame 9 and
Pen 7. Some spread is healthy, because saved data and widgets should be
separate. `canvas_view.dart` stands out: 88 of its lines name a specific type.

## 9. Where the boundaries blur

These are observations to discuss, not decisions. The largest come first.

| # | What the code does today | Question for us |
| --- | --- | --- |
| 1 | `CanvasView` is the hub. It draws, wires, builds menus, places arrows, ranks search results and converts blocks. | Which jobs can become plain logic with no widget? |
| 2 | `CanvasView` passes 51 callbacks to input, shortcuts and clipboard. | Would a small "layout queries" object plus a "commands" object replace most of them? |
| 3 | Selection commands are spread over `CanvasView`, `CanvasInput` and `CanvasClipboard`. | Should menus and shortcuts call one shared place? |
| 4 | Each element type is handled in 7 to 11 files outside its folder. | What should an element folder own, and what must stay central? |
| 5 | The `editor/` root mixes view and logic files, so its folders import each other in a loop. | Split the root into logic and view folders? No handwritten file there is in an import loop. |
| 6 | Import has two flows. `Workspace` runs file imports. `GitHubSync` runs its own steps and calls back into `Workspace`. Both word the result messages separately. | Can one import flow serve both, outside `Workspace`? |
| 7 | Four places in the app write media bytes, and they do not all send the same change notice. | Should one owner write media and announce it? |
| 8 | The editor imports from other features: `canvas_page.dart` uses `SettingsDialog`, and `canvas_page.dart` and `canvas_chrome.dart` use `CanvasTitle`. The ownership table mentions Title and Settings but does not list either folder as an allowed import. | Should `Workspace` pass these in, as it already does for sync settings? |
| 9 | `canvas_library.dart` and `canvas_transfer.dart` import each other. | Move the shared path rules below both? |
| 10 | The `Publisher` contract returns a settings widget, so `publisher_native.dart` and its settings file import each other. | Should publishing expose state and let the UI sit on top? |
| 11 | `publishing/` and `settings/` have no row in the [ownership table](arch/ownership.md#allowed-dependencies). | What may each depend on? |

The [editor modularity research](research/editor-input-and-command-modularity.md)
goes deeper on items 1 to 4 and suggests small steps.

### What already works

Any new design should keep these:

- `EditorSession` is the only writer of the open document.
- Saved values are immutable and know nothing about widgets or storage.
- Storage sits behind two small contracts, so web and Linux share everything
  above them.
- [One test](../test/architecture/import_boundaries_test.dart) lists which folder may
  import which, and today's exceptions.
