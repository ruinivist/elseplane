# Frames

Status: accepted. Selection wording here follows
[Selecting and typing](interaction-model.md#selecting-and-typing).

## Scope

Flat named frames organize related canvas elements into movable units that can
be locked against accidental movement and navigated from the
[canvas outline](canvas-outline.md). For example, a sorting-algorithm canvas
can place each algorithm's explanation, code block, complexity note, and
diagram inside its own frame.

Invisible persistent groups and nested frames are out of scope. **Frame** is
the single grouping concept in v1.

## Behavior

### Visual style and header

- A frame is a flat, non-rotating rectangle (`FrameElementData`) with a plain
  border in a preset or custom color and **no fill**, matching a shape with no fill.
  New frames, and the preview while drawing one, use the Default preset. The
  color follows the canvas [Appearance](interaction-model.md#appearance) rules.
- Its title header is a rounded tab flush with the top-left corner, sharing the
  [block title tab](../../lib/canvas/editor/widgets/block_title_tab.dart)
  (`34px` tall, `minWidth: 76`, `maxWidth: frame.width`, `Untitled` placeholder
  when blank) with code blocks for sizing, typography, and editing. Its
  seamless border matches the frame's border (frame color, accent and `2px` when
  drop-highlighted, no tab-bottom seam), and its tab
  fill uses the fixed opaque `simulatedGlass` color in Glass mode (`surface` in
  Solid mode) with no live blur or backdrop detection.
- Single-clicking the header or border selects the frame without starting
  name editing. Double-clicking the header (or choosing **Rename**) edits the
  name inline (`EditorField.frameName`). Enter commits unless IME composition is
  active; Escape finishes editing. Both leave the frame selected. Blank names
  stay valid and display as `Untitled` in Outline.
- Dragging a frame header or border moves the frame and its members.

### Hit testing, marquee selection, and resizing

- The frame **interior is hit-test transparent**: clicking empty space inside a
  frame starts marquee selection, right-clicking opens the empty-canvas Paste
  menu, double-clicking creates quick text inside the frame, and Eraser drags
  over empty interior space do not hit the frame.
- Only the header tab and the border target the frame for clicks, drags, context
  menus, and Eraser. The border uses the shared
  [click margin](interaction-model.md#clicks) on both sides.
- `CanvasView.overlapping` must not select a frame solely because a marquee
  rectangle overlaps its empty interior; match header/border intersection (or
  full enclosure).
- Resizing a frame changes only the frame's `position` and `size`; it never
  moves or scales members. Enforce a minimum size (for example, `160 × 120`).
- **Fit to contents** expands or shrinks the frame around its members' best
  known bounds plus uniform padding (for example, `32` canvas pixels). It is
  disabled when the frame is empty.

### Controls and options (no duplication)

- **Left transform strip (`ElementTransformControls`):** Move, Arrange,
  **Lock / Unlock**, and Delete.
- **Top-right tool options (`ToolOptions`):** **Outline item** toggle,
  **Fit to contents** and the frame's color.
- **Context menu:**
  - Loose selection: **Frame selection** (`Ctrl/Cmd+G`), **Frame** submenu
    (`Auto` toggle + `Move to` / `Remove from frame`), **Lock**
    (`Ctrl/Cmd+Shift+L`), **Arrange**, **Delete**. The
    [group popup](interaction-model.md#commands) offers the shared commands too.
  - Frame: **Rename**, **Cut**, **Copy**, **Paste**, **Fit to contents**, **Lock**
    (`Ctrl/Cmd+Shift+L`), **Arrange**, **Ungroup** (`Ctrl/Cmd+Shift+G`),
    **Delete**.
  - Frame member: **Cut**, **Copy**, **Paste**, **Frame** submenu (`Auto`
    toggle + `Remove from frame` + `Move to` listing every frame by name),
    **Lock** (`Ctrl/Cmd+Shift+L`), **Arrange**, **Delete**.

### Membership (`autoFrame`, mirroring `autoArrange`)

Every non-frame element stores two fields:

- `frameId: String?` — the owning frame ID, or `null`.
- `autoFrame: bool` — defaults to `true`, matching `autoArrange`.

| State | Behavior |
| --- | --- |
| **`autoFrame = true` (default)** | On drag release (pointer-up), if the element's center lands inside a frame, `frameId` is set to the frontmost containing frame; if outside all frames, `frameId` is cleared. While dragging, highlight the candidate frame border so the user sees the result before releasing. Passing across a frame mid-drag does nothing. |
| **New frame drawn** | On pointer-up, adopts unframed `autoFrame: true` elements whose center lies inside the new frame. Elements already belonging to another frame or with `autoFrame: false` stay untouched. |
| **Explicit action** (`Frame selection`, `Move to` frame, `Remove from frame`) | Applies the exact `frameId` chosen and sets **`autoFrame = false`**. Dragging the element afterward does not silently re-attach or detach it. |
| **Enabling `Auto`** | Immediately snaps `frameId` to the frontmost frame containing the element's center (mirroring enabling `Auto` in Arrange). |

Additional membership rules:

- **Resizing a frame** changes only frame bounds; it does not silently adopt or
  detach members.
- **Moving a frame** reads stored `frameId` values directly and never
  re-runs spatial detection on its own members (so offscreen and culled blocks
  always move reliably, and dragging one frame over another never steals its
  children).
- **Arrows:** do not use curved bounding-box centers. Under `autoFrame: true`,
  an arrow belongs to a frame when both endpoints are inside or attached to
  members of that frame; dragging a free arrow checks both endpoints; an arrow
  bridging two frames stays unframed (`frameId = null`).
- **Locked frames:** do not accept or lose members via auto drop (drop
  highlight stays off). Explicit `Move to` / `Remove from frame` is disabled
  when adding to or removing from a locked frame (unlock the frame first).
- **Creating inside a frame:** new blocks (including quick-text double-click)
  start with `autoFrame: true`, so they join the containing frame on placement.

### Moving frames and arrow attachments

- Dragging an unlocked frame translates the frame and every member with
  `element.frameId == frame.id` by the same canvas delta
  (`screenDelta / viewport.scale`) as one undo step.
- **Single-translation guarantee:** when a frame and some of its members are
  both in `selectedIds`, compute the moving set as
  `selectedIds ∪ {m | m.frameId ∈ selectedFrames}` and translate each element
  exactly once.
- **Arrow attachments** follow [arrow attachments](arrow-attachments.md):
  - A member arrow translates its free endpoints and Bézier control handles
    once while attached endpoints follow their targets automatically (zero
    drift when both targets move with the frame; pinned remote end when one
    target is outside).
  - An unframed arrow attached to a frame member stays unframed: only the
    attached endpoint follows the moving member; its free endpoint and curve
    handles stay put.
  - Arrows cannot attach to a frame itself in v1.
- Moving a single member inside a frame moves only that member.

### Locking

- Add `locked: bool` (default `false`) to `CanvasElementData` for all element
  types, including frames.
- **Lock** (left transform strip button, context menu, or `Ctrl/Cmd+Shift+L`)
  prevents accidental spatial changes:
  - Blocks dragging/moving, resizing, rotating, arrow endpoint/control drag,
    and Eraser removal.
  - Text, code, shape labels, titles and names stay editable; **Copy**,
    **Delete**, **Cut**, and **Unlock** remain available.
  - Locking a frame pins both the frame and its members: neither the frame nor
    its members can be moved, resized, rotated, arrow-point-dragged, or erased
    until the frame is unlocked.
  - On a mixed drag (an unlocked frame containing a locked member, or a marquee
    selection with locked and unlocked items), unlocked items move and locked
    items stay pinned.
  - If an unlocked block moves while a **locked** arrow is attached to it, the
    attached endpoint still follows the block geometry per
    [arrow attachments](arrow-attachments.md); lock the target block to keep
    the endpoint fixed.
- Locked frames show a subtle lock indicator on the header tab. The buttons of a
  locked element replace Move, Rotate, and Resize handles with Lock/Unlock.
- Members of a locked frame cannot be locked on their own, but a lock they
  already have can be removed. The [command rules](interaction-model.md#commands)
  apply wherever Lock is offered.

### Stacking order and selective glass

- **Usual Arrange flow:** frames live in the same single back-to-front element
  list and use the existing Arrange flow (no separate frame band and no changes
  to `infinite_lazy_grid`'s `arrangedOrder`).
- **Back default, no promotion, no foreground lift:** new frames insert at the
  back (index `0`) with `autoArrange = false` fixed (never promoted on click or
  drag). The temporary lift while typing skips frames, so renaming a frame never
  paints it above its members. Because frames have
  no fill, manually bringing a frame forward only crosses its thin border and
  header tab over a block edge.
- **Selective canvas glass:** frames do **not** participate in clear-backdrop
  detection at all (skip `FrameElementData` in `_updateBackdropFootprints`).
  Glass cards inside a frame keep their opaque-fill optimization when nothing
  else sits behind them.

### Outline navigation

Extend [canvas outline](canvas-outline.md) to allow `FrameElementData` IDs
alongside `TextElementData` IDs:

- Frames have an **Outline item** toggle in their top-right options panel,
  **enabled by default** when a new frame is created (via the Frame tool or
  **Frame selection**).
- Frame rows render identically to Text block rows — **no special frame icon**.
  Labels track `frame.name` live (falling back to `Untitled` when blank).
- Text blocks inside a frame may be nested under that frame node in Outline
  (within the existing `canvasOutlineMaxDepth = 3` limit) or ordered freely.
- Activating a frame row mirrors Text blocks in
  [canvas outline](canvas-outline.md#jump-to-a-block): it keeps the panel open
  and centers the frame at the current zoom (reusing `_jumpToElement`,
  including reduced motion, interruption by pan or zoom, and stale-target
  checks). It does not select, edit, or promote the frame, create an
  undo step, or change zoom.

### Deletion, clipboard, and undo/redo

- **Deleting a frame:** deletes **only the frame wrapper** and clears `frameId`
  on its members (leaving them in place with `autoFrame: true`). Deleting via
  the frame's own Delete button never deletes members. Contents are deleted
  together with the frame only when they are explicitly selected too (for
  example, via marquee select). Removing a frame also removes its Outline entry
  and promotes surviving Outline descendants in place.
- **Delete and Cut differ on purpose.** Delete removes only the frame, while Cut
  takes its contents too. *Why:* the owner prefers Delete to remove just the frame,
  because that is easier to handle, and asked for this difference to be recorded as
  intentional. *Why (review):* Cut has to take the contents, or Paste could not
  bring them back.
- **Ungroup** (`Ctrl/Cmd+Shift+G`):
  - On a frame: removes the frame wrapper and clears `frameId` on its members
    (keeping `autoFrame: true`).
  - On selected non-frame members: clears `frameId` and sets `autoFrame: false`
    so they stay excluded from the frame until re-added or **Auto** is enabled.
- **Copy / Cut / Paste:**
  - Copying or cutting a frame captures the frame and all of its members. On
    paste, generate fresh UUIDs, remap internal `frameId` values to the new
    frame, and remap internal `ArrowAttachment` targets.
  - Copying a single member without its frame clears `frameId` on paste so it
    never attaches to the original frame.
  - Pasted copies come in unlocked (`locked: false`). Only the new frame is
    selected, not its copied members.
  - Pasting a copied frame does not add it to Outline automatically (matching
    [canvas outline](canvas-outline.md)).
- **Duplicate** (Ctrl/Cmd+D or Alt/Option-drag) follows the same rules as
  Copy and Paste. A frame includes all members, even individually locked ones.
  All copies are unlocked and receive fresh IDs. Internal arrow ends connect
  to the copied targets. Other ends become free at their displayed positions
  before translation. Neither frames nor Text blocks are added to Outline.
  Copies keep their Auto settings and relative order within the new frames
  and the new non-frame elements.
  - The keyboard shortcut can duplicate locked objects.
  - Its copies follow the same drop rules as an Alt-drag, so a copy joins the
    frame it lands on.
  - A drag cannot start on a locked object or a member of a locked frame.
    Skip locked objects in a mixed selection when choosing drag targets,
    then expand each included frame to its full contents.
  - A member copied without its frame starts unframed. On drag release,
    normal Auto drop rules apply. Members moving with a copied frame keep
    their new owner.
- **Undo and redo:** Group (**Frame selection**), Ungroup, Frame drag with
  contents, drop-time `frameId` changes, explicit `Move to` / `Remove from
  frame` / `Auto` toggles, Resize, Fit to contents, Rename, Lock/Unlock, and
  Outline moves each form one undoable operation and follow
  [interaction-model.md](interaction-model.md#undo-and-redo).

### Shortcuts and toolbar

Currently used plain tool keys in `CanvasShortcuts.toolKeys`: `T, C, M, S, P, E, A`.
`Ctrl/Cmd+F` opens Find. New bindings:

- `F` — Frame tool (drag to draw an empty frame).
- `Ctrl/Cmd+G` — Frame selection.
- `Ctrl/Cmd+Shift+G` — Ungroup frame or remove selected members from frame.
- `Ctrl/Cmd+Shift+L` — Toggle Lock on the selection.

## Data model and persistence

- Accept only the current document version, with strict JSON validation. Apply
  defaults for missing frame fields.
- Add `FrameElementData` (`type: 'frame'`): `id`, `type`, `position`, `size`,
  `name`, border `color` (a preset name or an exact color), `locked` (default `false`, omitted when
  `false`), and `autoArrange` (default `false`).
- Add to non-frame `CanvasElementData` variants:
  - `frameId: String?` (omitted when `null`; forbidden on `FrameElementData`).
  - `autoFrame: bool` (default `true`, omitted when `true`).
- Add `locked: bool` (default `false`, omitted when `false`) to
  `CanvasElementData`.
- Validation (`validateElementRelationships` / `validateOutline`):
  - Every non-null `frameId` references a live `FrameElementData`.
  - Outline nodes reference a live `TextElementData` or `FrameElementData`, at
    most once, with depth at most `canvasOutlineMaxDepth` (3).
- ZIP export/import and GitHub transfers carry the current document JSON directly with no
  container or attachment-path changes.

## Contract updates before implementation

- [Interaction model](interaction-model.md): frame interaction states,
  `autoFrame`, shortcuts, `autoArrange = false` default, locking, and
  delete/clipboard rules.
- [Canvas outline](canvas-outline.md): `FrameElementData` entries with default
  opt-in, no frame icon, and the existing center-at-current-zoom jump behavior.
- [Selective canvas glass](selective-canvas-glass.md): note that frames do not
  participate in clear-backdrop detection.
- [Ownership](../arch/ownership.md) and
  [Editor lifecycles](../arch/editor-lifecycles.md): document `frame/` element
  presentation and frame/lock operations.

## Acceptance criteria

- Draw a frame with `F` or wrap elements with `Ctrl/Cmd+G`: it uses a plain
  unfilled border and a flush top-left code-block-style tab, appears in Outline
  by default with no special icon, and can be hidden via **Outline item**.
- Drop an `autoFrame: true` element with its center inside an unlocked frame:
  the border highlights during drag and it joins on release in one undo step;
  dragging its center out detaches it. Passing over a frame mid-drag does not
  change membership.
- Choose **Remove from frame** or **Move to** on a member: `autoFrame` flips to
  `false` and subsequent drags no longer re-attach or detach it. Re-enabling
  **Auto** snaps `frameId` to the frontmost containing frame.
- Drag a frame header: the frame and every member (including culled/offscreen
  members and internal arrows) translate exactly once in one undo step; arrows
  to outside blocks keep their remote ends pinned.
- Marquee-select and double-click quick text inside a frame's empty interior
  without grabbing or erasing the frame; Glass cards inside an unfilled frame
  keep opaque-fill glass when otherwise clear.
- Selecting, renaming or dragging a frame never paints it above its members.
- Click the frame's Delete button: only the frame is removed and members stay
  in place with `frameId` cleared. Marquee-select frame + members and press
  Delete: all selected items are removed together.
- Lock a frame or element via the left strip or `Ctrl/Cmd+Shift+L`: move,
  resize, rotate, arrow-point drag, and Eraser are blocked (for a locked frame,
  its members are pinned too), Copy and text editing remain available, and
  **Lock** is not duplicated in top-right tool options.
- Lock a single member inside an unlocked frame and drag the frame header: the
  frame and unlocked members move while the locked member stays pinned.
- Click a frame row in Outline: Outline stays open and centers the frame at
  the current zoom without selecting, editing, or promoting it.
- Copy and paste a frame with members and internal arrows: fresh IDs, remapped
  `frameId` and arrow bindings, unlocked on paste, no links to originals.
- Transfer a canvas with frames via ZIP and GitHub and verify that its contents
  are preserved.

## Non-goals

- Invisible persistent groups or drill-in editing.
- Nested frames.
- Frame fill backgrounds, scaling members on resize, or clipping child overflow.
- Auto-layout (flex/grid snapping inside frames).
- Cross-canvas frames or templates.
