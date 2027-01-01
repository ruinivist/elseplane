# Architecture map

Status: snapshot of the code on 2027-01-01

This page shows how the code is wired today, so we can discuss a cleaner design.
It is not the contract. The rules live in [Architecture](arch/README.md) and
[ownership](arch/ownership.md). Where the two differ, this page shows the code
and [section 9](#9-where-the-boundaries-blur) lists the difference.

Read it top to bottom the first time. Each section zooms in one step.

1. [The whole app](#1-the-whole-app)
2. [What lives how long](#2-what-lives-how-long)
3. [The saved data](#3-the-saved-data)
4. [Inside the canvas](#4-inside-the-canvas)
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

An arrow means "imports". Everything that draws UI also imports `theme/` and `ui/common/`; those
arrows are left out.

```mermaid
flowchart TB
  app["<b>app/</b><br/>startup, Workspace, platform choice"]:::app
  editor["<b>canvas/</b><br/>session, input, elements, view<br/>everything about the open canvas"]:::view
  github["<b>github/</b><br/>web sync, share links"]:::logic
  publishing["<b>publishing/</b><br/>Linux folder mirror and Git"]:::logic
  library["<b>library/</b><br/>files, folders, saving"]:::logic
  project["<b>project/</b><br/>portable file tree, JSON and ZIP"]:::logic
  settings["<b>settings/</b><br/>settings dialog"]:::view
  geometry["<b>canvas/geometry/</b><br/>bounds, paths, hit tests"]:::logic
  document["<b>canvas/document/</b><br/>saved canvas values and JSON"]:::data
  attachments["<b>attachments/</b><br/>image and PDF bytes"]:::io

  app --> editor
  app --> github
  app --> publishing
  app --> settings
  app --> library
  github --> library
  publishing --> library
  library --> project
  editor --> geometry
  editor --> document
  editor --> attachments
  geometry --> document
  project --> document
  project --> attachments
  settings --> document
  document -->|"path check only"| attachments

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

`app`, `github`, `publishing` and `library` also import `document`, `project` and
`attachments` directly. Those arrows are left out too.

| Folder | Lines | Job | Start reading at |
| --- | ---: | --- | --- |
| `app/` | 1,500 | Creates everything, connects the features and lays out the page | [workspace.dart](../lib/app/workspace.dart) |
| `canvas/`, other than the next two | 13,700 | Shows and edits one open canvas | [editor_session.dart](../lib/canvas/session/editor_session.dart) |
| `canvas/document/` | 2,000 | Defines what a saved canvas contains | [canvas_document.dart](../lib/canvas/document/canvas_document.dart) |
| `canvas/geometry/` | 800 | Pure math on document values | [canvas_layout.dart](../lib/canvas/geometry/canvas_layout.dart) |
| `project/` | 700 | Reads and writes the portable file tree | [canvas_transfer.dart](../lib/project/canvas_transfer.dart) |
| `library/` | 2,300 | Owns the file tree and saves it | [library_controller.dart](../lib/library/library_controller.dart) |
| `attachments/` | 400 | Stores media bytes by reference | [attachments.dart](../lib/attachments/attachments.dart) |
| `github/` | 2,500 | Commits, imports and share links on web | [github_sync.dart](../lib/github/github_sync.dart) |
| `publishing/` | 1,400 | Mirrors the library to a folder and Git on Linux | [publisher_native.dart](../lib/publishing/publisher_native.dart) |
| `settings/` | 700 | Settings dialog and theme choice | [settings_dialog.dart](../lib/settings/settings_dialog.dart) |
| `ui/common/`, `theme/` | 3,800 | Shared widgets and colors | [theme.dart](../lib/theme/theme.dart) |

Lines are handwritten code, rounded. The open canvas is about 40% of the app.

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
    stores["CanvasStore, AttachmentStore<br/>web or native version"]:::io
  end

  subgraph WS["One workspace"]
    workspace["<b>Workspace</b><br/>connects editor, library and sync"]:::app
    libctl["<b>LibraryController</b><br/>open canvas, its unsaved work, file actions"]:::logic
    ghsync["GitHubSync<br/>web, when configured"]:::logic
    pub["NativePublisher<br/>Linux"]:::logic
    notes["NotificationController"]:::logic
    page["CanvasPage<br/>title, toolbar, options, dialogs"]:::view
    cover["CanvasCover<br/>while another window has the canvas"]:::view
    view["<b>CanvasView</b><br/>draws the canvas"]:::view
    grid["LazyCanvasController<br/>pan, zoom, culling"]:::view
    menu["ObjectMenuController<br/>the open context menu"]:::view
  end

  subgraph CANVAS["One open canvas"]
    session["<b>EditorSession</b><br/>document, selection or open field, tool"]:::logic
    history["EditorHistory<br/>50 undo steps"]:::logic
    input["CanvasInput<br/>pointer gestures"]:::logic
    gesture["Active gesture<br/>one per press"]:::logic
    keys["CanvasShortcuts"]:::logic
    clip["CanvasClipboard"]:::logic
    search["CanvasSearchClient<br/>background worker"]:::logic
    jumps["CanvasJumps<br/>moves the view to an element"]:::logic
    mounted["MountedElements<br/>the document on the grid"]:::view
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
  workspace --> cover
  workspace --> session
  page --> view
  view --> grid
  view --> menu
  view --> input
  view --> keys
  view --> clip
  view --> search
  view --> jumps
  view --> mounted
  mounted --> res
  input --> gesture
  session --> history

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

- `Workspace` creates the `EditorSession`, but `CanvasView` creates the input,
  shortcut, clipboard, search and jump objects and the mounted elements around it.
- `Workspace` provides the session, library, sync, attachment store and
  notifications to the widgets below it. `CanvasView` provides
  `CanvasInput`, the grid controller and the object menu.
  Widgets look these up instead of receiving them as parameters. Provider does
  not own anything: each creator still disposes what it made.
- Elements scrolled out of view lose their widgets. `ElementResources` live
  outside those widgets, so text cursors, scroll positions and images survive.
- A GitHub share link opens [`SharedCanvas`](../lib/app/shared_canvas.dart)
  instead of `Workspace`. It reuses `CanvasPage` but provides its own session,
  notifications and attachment store, and never touches the saved library. Its
  store, [`GitHubShareAttachments`](../lib/github/github_share_attachments.dart),
  downloads each file on first read and keeps it in memory.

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
  class LibraryEntry {
    name
    isFolder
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

  CanvasLibrary *-- "many" LibraryEntry
  LibraryEntry .. CanvasDocument : stored under the entry's id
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

- `CanvasLibrary` is only the file list. `CanvasStore` keeps each document in a record
  of its own, and the app holds just the open one.
- Elements sit in one flat list. Frames, arrows and the outline point at other
  elements by ID, never by nesting.
- Functions in `outline_edits.dart` work out a changed outline. `EditorSession` commits it.
- Media elements hold a URL or an `attachments/<id>` path. The bytes are stored
  separately, under that same path. A path never gets different bytes.
- The library stores GitHub details: the chosen repository, and where each canvas was
  last committed (`githubBaseline`). The committed document has a record of its own.

## 4. Inside the canvas

Solid arrows are imports. Dashed red arrows point back up: callbacks that
`CanvasView` passes down, so the logic can ask the view to do things. To keep the
lines readable, arrows that skip a layer are left out: `canvas_view.dart` also
imports the input, session, search, geometry and document files directly.

```mermaid
flowchart TB
  subgraph SHELL["view/"]
    parts["canvas_tool_options.dart<br/>canvas_draft_layers.dart<br/>arrow_handles.dart"]:::view
    view["<b>canvas_view.dart</b><br/>700 lines, 28 project imports"]:::view
    mounted["mounted_elements.dart<br/>elements, click margins, controls, glass"]:::view
    menu["object_menu.dart<br/>context menu and Arrange"]:::view
    jumps["canvas_jumps.dart<br/>moves the view to an element"]:::logic
    types["element_types.dart<br/>what differs between types"]:::view
    panels["toolbar, outline, zoom,<br/>Find dialog, group popup"]:::view
    clip["canvas_clipboard.dart<br/>copy, paste, file drops<br/>canvas_clipboard_payload.dart<br/>format of copied elements"]:::logic
  end

  subgraph PARTS["Element UI"]
    elements["<b>elements/</b><br/>text, code, media, shape, pen, arrow, frame<br/>view, resources and options for each"]:::view
    resbase["element_resources.dart<br/>base class, opens and closes fields"]:::logic
    widgets["<b>widgets/</b><br/>presses, rings, title tabs, option parts"]:::view
  end

  subgraph LOGIC["Logic"]
    keys["<b>input/</b> canvas_shortcuts.dart<br/>keyboard"]:::logic
    input["<b>input/</b> canvas_input.dart<br/>pointers and gestures"]:::logic
    gestures["<b>input/gestures/</b><br/>draw, select, erase, pan"]:::logic
    search["<b>search/</b> canvas_search_client.dart"]:::logic
    session["<b>session/</b> editor_session.dart<br/>only writer of the document"]:::logic
    history["<b>session/</b> editor_history.dart"]:::logic
  end

  subgraph VALUES["Values and math"]
    geometry["geometry/"]:::logic
    document["document/"]:::data
  end

  view --> panels
  view --> parts
  parts --> elements
  view --> elements
  view --> mounted
  view --> menu
  view --> jumps
  mounted --> types
  mounted --> menu
  menu --> clip
  types --> elements
  view --> widgets
  view --> keys
  view --> clip
  panels --> widgets
  panels --> input
  panels --> search
  elements --> widgets
  elements --> resbase
  elements --> input
  widgets --> input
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

  keys -.->|"14 callbacks"| view
  input -.->|"7 callbacks"| view
  clip -.->|"10 callbacks"| view

  linkStyle 31,32,33 stroke:#dc2626,stroke-width:2px
  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

`CanvasPage` in `app/` sits above all of this. It adds the title, the Settings
button and the dialogs. Imports flow one way: view, element UI, logic, values. The
callbacks are what tie the layers back together.

### What CanvasView does today

| Job | Rough lines |
| --- | ---: |
| Create, connect and replace what one open canvas needs | 200 |
| Compose the grid, overlays, menu and chrome | 140 |
| Route drops, clipboard events and keys | 90 |
| Open Find and start jumps | 60 |
| Measure the viewport for input | 45 |
| Place the group popup | 45 |
| Move keyboard focus | 30 |

The rest is construction and small adapters. The menu, mounted elements, arrow handles and jumps
have files of their own. Only jumps take callbacks from the view, two of them.

## 5. How an edit happens

### Ways in

Every change ends in `EditorSession`, but there are six routes to it.

```mermaid
flowchart LR
  pointer(["Pointer"]) --> input["CanvasInput"]:::logic
  input --> gestures["Drawing gestures"]:::logic
  gestures -->|"new shape, arrow, stroke or frame"| view["CanvasView"]:::view
  input -->|"move, select, erase, undo"| session

  keyboard(["Keyboard"]) --> keys["CanvasShortcuts"]:::logic
  keys -->|"undo, tools"| input
  keys -->|"arrange, delete, duplicate, frame, lock"| session

  menu(["Context menu"]) --> actions["ObjectMenu"]:::view
  actions -->|"cut, copy, paste"| clip
  actions --> session
  view --> session["<b>EditorSession</b>"]:::logic

  typing(["Typing in a block"]) --> res["Element resources<br/>text controllers"]:::view
  res -->|"setMarkdown, setCodeSource"| session

  panels(["Option panels"]) --> options["CanvasToolOptions"]:::view
  options --> session
  toolbar(["Toolbar"]) --> input

  paste(["Copy, paste, file drop"]) --> clip["CanvasClipboard"]:::logic
  clip --> session
  clip -->|"media bytes"| att[("Attachments")]:::io

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

Commands on the current selection are methods of `EditorSession`, which also says
what each may apply to. Buttons, the group popup, the menu and shortcuts call them
once `CanvasInput.canRunCommand` allows it. Undo and tools are in `CanvasInput`,
and copy, cut and paste are in `CanvasClipboard`.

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
  doc --> ws["Workspace<br/>passes it to the library"]:::app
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
  participant D as CanvasStore

  User->>W: press
  W->>I: pointerDown (starts an object gesture)
  loop each pointer move
    User->>W: drag
    W->>I: moveTo(pointer position)
    I->>S: move(ids, canvas delta)
    S->>S: build a new CanvasDocument
    S-->>V: any change
    V->>V: update grid position, redraw changed elements
    S-->>A: documentChanges
    A->>L: update (restarts a 300 ms timer)
  end
  User->>W: release
  W->>I: finish
  I->>S: drop (join or leave a frame)
  I->>S: finishOperation (one undo step)
  Note over L: 300 ms without edits
  L->>D: saveDocument(claim, document)
```

Typing follows the same path from `EditorSession` onward. It starts at the
block's text controller instead of `CanvasInput`.

## 6. Saving

Canvas documents and media bytes are stored separately. Each has one writer:
`LibraryController` and `Attachments`. Only the open canvas can be unsaved.

```mermaid
flowchart TB
  ws["Workspace"]:::app -->|"update"| lib["<b>LibraryController</b><br/>the open canvas"]:::logic
  picker["CanvasFilePicker<br/>create, rename, move, delete"]:::view --> lib

  lib -->|"document, or a change to the list"| store["CanvasStore<br/>claims, and the rules for reading and saving"]:::logic
  store --> idb["IndexedDbCanvasStore"]:::io --> idbd[("Browser IndexedDB")]:::io
  store --> sql["SqliteCanvasStore"]:::io --> sqld[("library.sqlite3")]:::io

  lib -->|"imports"| files{{"Attachments<br/>by reference, never changes bytes"}}:::logic
  clip["CanvasClipboard<br/>paste and drop"]:::logic --> files
  text["Text editor<br/>paste image"]:::view --> files
  media["Media block<br/>pick or paste file"]:::view --> files
  files --> att{{"AttachmentStore"}}:::io
  att --> opfs["PlatformAttachmentStore"]:::io --> opfsd[("Browser private files")]:::io
  att --> disk["FileAttachmentStore"]:::io --> filesd[("media/ folder")]:::io

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

- [`app_platform.dart`](../lib/app/app_platform.dart) picks the web or native
  version at compile time. The rest of the app sees only the two contracts.
- [`CanvasStore`](../lib/library/canvas_store.dart) keeps one claim per open canvas,
  so that only the newest window can save it. A file action changes the latest list in
  one transaction.
- After a message from another window, on focus and when the picker opens, the controller
  looks at the list and its claim again. If another window has the canvas or deleted it,
  unsaved work continues as a copy. Without unsaved work, `Workspace` shows `CanvasCover`
  until the canvas is free again. See [several windows](arch/persistence.md#several-windows).
- A failed save is tried again every 5 seconds. Opening another canvas, every file
  action and closing first save the open canvas, and stop if that fails.
- Pan and zoom changes wait 300 ms in `Workspace`, then go through
  `EditorSession.setViewport` and save like any edit.
- `Attachments` announces every file it stores. The canvas then loads pictures
  that were missing, and the publisher looks again.

| | Web | Linux |
| --- | --- | --- |
| Library | IndexedDB | SQLite, behind a process lock |
| Media | Browser private file system | `media/` folder |
| Sync | `GitHubSync` through the GitHub API | `NativePublisher` through a folder and the `git` command |
| Share links | Yes | No |

## 7. Import, export and sync

ZIP files, GitHub and the Linux mirror share one format, defined in
[canvas_transfer.dart](../lib/project/canvas_transfer.dart). Its path rules are in
[portable_paths.dart](../lib/project/portable_paths.dart).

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

Transfers may overlap. `LibraryController` merges each change into the latest list, so
files, import and export work during a commit. `GitHubSync` and `NativePublisher` each run
one operation at a time. `Workspace` blocks the canvas only while an import is stored, and
while it saves before closing or signing in.

## 8. What one element type touches

Shape is the example. Its own folder has five files, and ten files outside the
folder name `ShapeElementData` directly.

```mermaid
flowchart LR
  shape(("Shape"))
  shape --> own["<b>elements/shape/</b><br/>view, resources, options, preview, labels"]:::view

  shape --> value["canvas_element.dart<br/>fields, equality, validation"]:::data
  shape --> doc["canvas_document.dart<br/>can arrows attach, can the outline list it?"]:::data

  shape --> attachments["attachment_references.dart<br/>images in the label"]:::logic
  shape --> geo["element_geometry.dart<br/>move, resize, bounds"]:::logic
  shape --> gesture["shape_gesture.dart<br/>drag to create"]:::logic
  shape --> session["editor_session.dart<br/>setMarkdown, resize, rotate"]:::logic
  shape --> input["canvas_input.dart<br/>passes new shapes on"]:::logic
  shape --> search["canvas_search_client.dart<br/>label text"]:::logic

  shape --> view["element_types.dart<br/>resources, widget, presses, controls, glass"]:::view
  shape --> page["canvas_tool_options.dart<br/>options for new and selected shapes"]:::view

  classDef app fill:#ede9fe,stroke:#7c3aed,color:#1f1147
  classDef view fill:#dbeafe,stroke:#2563eb,color:#0b1f4d
  classDef logic fill:#dcfce7,stroke:#16a34a,color:#052e16
  classDef data fill:#fef3c7,stroke:#d97706,color:#451a03
  classDef io fill:#e5e7eb,stroke:#4b5563,color:#111827
```

Each type is named in 9 to 15 files outside its folder. Many are switches that list every type, so
the compiler points to them when a type is added. Some spread is healthy, because saved data and
widgets should be separate. In the view, what differs between types sits in
[element_types.dart](../lib/canvas/view/element_types.dart).

## 9. Where the boundaries blur

These are observations to discuss, not decisions. The largest come first.

| # | What the code does today | Question for us |
| --- | --- | --- |
| 1 | `CanvasView` passes about 30 callbacks to input, shortcuts and clipboard. | Which of them can input and the clipboard ask for directly? |
| 2 | Each element type is handled in 9 to 15 files outside its folder. | What should an element folder own, and what must stay central? |
| 3 | Import has two flows. `Workspace` runs file imports. `GitHubSync` runs its own steps and calls back into `Workspace`. Both word the result messages separately. | Can one import flow serve both, outside `Workspace`? |
| 4 | The `Publisher` contract returns a settings widget, so `publisher_native.dart` and its settings file import each other. | Should publishing expose state and let the UI sit on top? |
| 5 | `publishing/` has no row in the [ownership table](arch/ownership.md#allowed-dependencies). | What may it depend on? |

The [editor modularity research](research/editor-input-and-command-modularity.md)
goes deeper on items 1 and 2 and suggests small steps.

### What already works

Any new design should keep these:

- `EditorSession` is the only writer of the open document.
- Saved values are immutable and know nothing about widgets or storage.
- Storage sits behind two small contracts, so web and Linux share everything
  above them.
- [One test](../test/architecture/import_boundaries_test.dart) lists which folder may
  import which.
