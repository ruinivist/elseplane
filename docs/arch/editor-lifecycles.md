# Editor lifecycles

## Ownership and lifetime

```mermaid
classDiagram
    Workspace *-- LibraryController
    Workspace *-- EditorSession
    Workspace *-- CanvasView
    LibraryController o-- CanvasLibrary : file list as last read
    LibraryController o-- CanvasDocument : open canvas, unsaved or saved
    LibraryController --> CanvasStore
    LibraryController --> AttachmentStore
    EditorSession o-- CanvasDocument : current value
    EditorSession *-- EditorHistory
    CanvasDocument *-- CanvasElement
    CanvasView --> EditorSession : reads state / requests edits
    CanvasView *-- MountedElements
    MountedElements *-- ElementResources
    CanvasView *-- LazyCanvasController
    CanvasInput --> EditorSession : edit operations
    CanvasInput *-- ActiveGesture : at most one per press
    CanvasInput *-- DoubleClick
    ActiveGesture <|-- CanvasGesture
    ActiveGesture <|-- WidgetGesture
    CanvasGesture --> CanvasElement : draws new values
```

Composition means lifetime ownership. Snapshot associations share immutable
values and grant no mutation rights.

## Editor and view owners

- **EditorSession:** sole writer of the open document. Own the interaction
  state, tool choice, drawing defaults, and history. Expose named
  operations such as move, resize, arrange, update content, change outline
  membership or hierarchy, draw and fit frames, resolve drops, lock and remove.
  It holds the `CanvasLayout` of the current document, which commands, input,
  clipboard and views ask where things are. CanvasView supplies one measurement,
  the height of the link field, and retains frame name controllers and focus.
  Commit movement and drop together only on release. Cancellation discards drop feedback.
  Geometry algorithms, gesture mechanics, rendering, and durability remain with
  their owners.
- **Interaction state:** one sealed value in EditorSession, either the selected
  IDs or the open text field. An empty selection means neither. The session
  enforces that a nonempty selection only exists in Select. Which object shows
  controls, which one is lifted, and what a command targets are derived from
  this value and never stored. Views receive whether their object is selected,
  shows controls, and which field is open.
- **Commands:** the session decides which selected objects a command applies to.
  Buttons, the group popup, menus and shortcuts call the same commands and add no
  eligibility rules of their own. Each command is one complete undo step. Typing
  and drags use separate edits that leave their step open. `CanvasInput` decides
  whether a command may run now: the canvas is live and no press is held.
- **Document:** immutable elements and collections, stable IDs, saved
  background, back-to-front order, and the outline tree. Outline nodes refer
  to Text and Frame elements by ID and store no labels. Persisted changes go through
  editor operations; removing a block updates its outline in the same snapshot.
- **CanvasView:** owns the grid controller and the object menu for its own
  lifetime, and the input, mounted elements, jumps, clipboard, shortcuts and
  search of each canvas it shows.
- **MountedElements:** projects the document into the grid and owns element
  resources keyed by ID and type, outside lazily culled widgets. Controllers,
  focus nodes, scroll positions, and image streams are resources. One `MountedElement` per element
  holds its resources, shown state, press target and declared size, and is
  retired as a whole. Elements receive resource objects only when needed. Text
  and code scroll controllers retain offsets across detachment; shape editor resources retain their text
  controllers, focus nodes, and scroll positions. Culling does not retire these
  resources. Inline Markdown images load lazily and retain reads and image
  streams keyed by reference with text resources; preview
  widgets only render those resources. A local attachment's reference is its
  storage key and identifies the retained read and cache entry. When
  `Attachments.added` announces a file that was missing, text and media
  resources load it again and keep history and controllers.
  Media resources keep the image source but listen to its stream only until the
  first frame is measured, then save the aspect ratio through the session as
  view state, like the PDF position. The mounted `Image` widget owns decoded
  frames and drives animation, so nothing decodes for a culled block.
  Media resources own the PDF document reference and title controller.
  Visible readers acquire the document and release it on unmount. The saved
  page and fractional offset restore the passage when the reader remounts.
  Undo and redo retain live reading positions for matching IDs and sources.
  Media may also load external HTTPS image sources resolved at use time.
  Raw saved strings remain unchanged. Unsupported or unusable external
  sources remain unresolved and are never requested or opened. Provider metadata
  and thumbnail requests start when visible and retain
  source-keyed runtime results across culling. Source changes, removal, and
  document replacement invalidate them; stale completions are ignored. Menus,
  hover, and picker expansion stay local to presentation.
- **ElementResources:** each element lists its text fields, default first, and
  the shared base opens, focuses and closes them. Subclasses override only what
  differs. The canvas asks an element which field a click opens, if any, without
  knowing its type. The session's open field alone decides whether a field is
  editable. Focus follows it and never opens a field. Focus that waits for a
  frame is dropped if the field closed, the element was replaced or input is
  blocked by then.
- **CanvasPage:** composes page chrome and dialogs. CanvasView retains the grid
  and element resources, and provides its input and `CanvasActions` to the
  chrome it mounts. `CanvasToolOptions` picks the option panel and guards its
  edits. Replacing a session creates fresh input, clipboard,
  and resource lifetimes and applies the incoming document's saved viewport.
- **Workspace:** keeps the open editor and its history when a canvas moves or is
  renamed. The canvas doesn't know its folder, and its pictures stay loaded.
- **Gestures:** CanvasInput creates one object per press and drops it when the
  press ends or is canceled, so no drag state outlives its drag. Drawing gestures
  produce element values, frame bounds or raw pen samples. They do not mount
  widgets or save documents. CanvasView passes the results on, and EditorSession
  places them in frames and commits them. See [ADR 0016](../adr/0016-one-gesture-per-press.md).

## Restoration and history

- Reconcile surviving IDs and types; update changed content without recreating
  unrelated controllers or restarting unchanged image loads. Removal detaches
  target resources immediately; dispose resources after consumers detach. File
  switching and document replacement start a fresh editor lifetime. Shape
  resources synchronize from restored saved labels without submitting a new
  edit.
- Retain the last 50 completed documents. JSON does not
  participate in ordinary history capture or comparison. Explicit operation
  boundaries group drags, resizes, rotations, strokes, and option changes.
  Text, code, shape-label and frame-name changes group by logical editor field; ending
  editing or starting another document operation closes the group, while
  temporary browser focus loss does not. Autosave timing is independent of
  history grouping. Viewport checkpoints are excluded from history; restoring
  content preserves the current view.
- Tools and drawing defaults are not part of history. Choosing a tool finishes the
  open operation, such as typing, and keeps Redo. A press on the options panel is one
  operation, whatever its slider or color field reports in between.
- An image, PDF or font that finishes loading is recorded beneath the open operation
  through `EditorSession.applyLoaded`, so it neither ends nor splits it.
- Auto promotion belongs to the interaction that caused it; manual arrangement
  changes order and Auto settings together. No-ops preserve redo and leave the open operation
  alone; new edits clear redo. Focused editors retain local text undo.
- Every undo and redo clears the interaction state; pending edits to surviving
  targets may still complete. Canceling a drag with Escape drops the unfinished
  operation: it restores the last completed document, keeps the viewport and live
  media state, returns the previous selection and leaves history unchanged. An open
  field stays open when the drag was in the options panel. Other
  interruptions finish the operation with the result so far.
  Rendering lift is temporary; saved order changes only through editor
  operations.

## Input, coordinates, and asynchronous edits

- Element widgets recognize the tap and drag that start on them and hit test
  their own shape. A box around each mounted element gives thin lines their
  [click margin](../specs/interaction-model.md#clicks): it passes a near miss on to
  the closest point of the line. CanvasInput carries out what reaches beyond the widget:
  selection, group movement, duplication, frame drops and undo grouping.
- CanvasInput owns pointer arbitration and explicit gesture transitions. It ends
  a canvas gesture on release, but keeps a widget's press until the widget's
  recognizer finishes it or the next press replaces it.
- A widget that contains a text field reports presses inside it. CanvasInput
  ends typing when any other accepted press becomes a click or drag, before that
  drag can start a transform. A press alone changes no interaction state.
- CanvasInput follows Ctrl and Cmd presses itself, from press to release, because
  elements ignore pointer input while the modifier is held.
- DoubleClick recognizes two clicks on the same target without delaying the
  first. The pressed widget passes the action with its press, CanvasInput passes
  "add text" for empty canvas, and CanvasInput decides when a double-click may
  happen. It is the one input state that lasts from one press to the next.
- CanvasShortcuts gives menus and focused editors priority; CanvasClipboard
  owns canvas clipboard interpretation and edit workflows. Input supplies
  lifetime-bound element and control callbacks. Canceled or interrupted pointer
  gestures cannot restart while their original pointers remain held.
- Marquee and Alt-drag keep their pending result in the gesture and set the
  selection once, on release. A dragged arrow end stays in the gesture too, and
  changes the document on release. ObjectMenuController owns the open menu, and
  MountedElements hit tests the elements. EditorSession commits group order and
  Auto changes together. Menus read the
  live selection and close when it changes.
- The grid owns ordinary touch navigation through Flutter's gesture
  recognizer. It has no takeover or touch-ownership callback contract. Finger
  input must not independently start Plane's custom canvas edits while the
  grid handles touch navigation. Ordinary touch on native controls and editors
  remains best effort. Supported input behavior is defined in the
  [interaction model](../specs/interaction-model.md).
- Name coordinate spaces explicitly (`screenPosition`, `canvasPosition`,
  `localDelta`), convert at boundaries, and share transform calculations. The
  document is authoritative for geometry and order, `CanvasLayout` calculates
  positions from it, and the grid owns viewport state.
- Async clipboard and upload edits follow the
  [asynchronous edit decision](../adr/0001-cancel-unfinished-pastes.md).
  Field, selection, tool, focus, and history changes do not cancel them; they
  apply to the live selection or original surviving target. Session end and
  target removal or disposal still prevent writes. An upload checks its target
  before storing the file; one that was already being stored stays, unused. Navigation
  saves the open canvas without
  waiting for pending clipboard reads or uploads; pending work has no persistence
  guarantee. Moving the canvas does not affect pending image work. Media
  metadata and thumbnail completions retain their separate
  source and document lifetime checks, and image display loads track source
  identity independently.

## Code wrapping constraint

Code blocks keep wrapping fixed off and scroll long lines horizontally.
`re_editor` 0.10.0 changes wrapped-line scroll position after a lazily culled
editor remounts, even when its scroll controller retains its offset; its public
API has no scroll snapshot/restore contract. Do not enable wrapping until that
restoration defect is fixed. The dependency remains unchanged.
