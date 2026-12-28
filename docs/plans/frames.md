# Implement Frames

Status: active. Implemented locally. Hands-on checks remain open.

## Scope

Implement the [accepted Frames specification](../specs/frames.md) in the
existing flat document. A member keeps its canvas coordinates and a reference
to one frame. Outline order, arrow attachments and temporary selection remain
independent. Keep the current [ownership](../arch/ownership.md),
[editor lifecycles](../arch/editor-lifecycles.md), [UI](../arch/ui.md) and
[persistence](../arch/persistence.md) boundaries. No nesting, clipping,
automatic layout, Find indexing or runtime migration.

## Contract decisions before coding

- [x] Apply the [required contract updates](../specs/frames.md#contract-updates-before-implementation)
  before changing behavior. Reconcile the [interaction model](../specs/interaction-model.md)
  with frames in the single Arrange flow, locks, tools, commands, history and
  clipboard. Update [Outline](../specs/canvas-outline.md),
  [selective glass](../specs/selective-canvas-glass.md), ownership and editor
  lifecycles. Also fix the v10 wording in
  [viewport restoration](../specs/canvas-viewport-restoration.md) and the
  element list in the local [presentation guidance](../../lib/canvas/editor/elements/AGENTS.md).
  Preserve the default viewport when absent.

Keep these distinctions explicit in the contracts and tests.

| Case | Expected result |
| --- | --- |
| Draw or Frame selection | Append the new frame to Outline at the root. Leave existing rows where they are. |
| Paste serialized elements | Add no rows, even after Cut. Keep only relationships within the copied set. Skip placement detection even over the original frame. |
| Blank name | Save the actual name. Show `Untitled` on the tab and `Untitled frame` in Outline. Never save a placeholder. |
| Delete or ungroup a wrapper | Clear surviving members' `frameId`, set `autoFrame: true` even for manual members and defer detection until the next eligible action. An overlapping frame cannot immediately claim them. |
| Remove or ungroup members | Keep the wrapper, clear the selected owners and set `autoFrame: false`. |

The implementation uses these defaults.

- Use the placement point for click-created blocks, including quick text.
  Their saved top-left can be inside while their center is outside. Use centers
  for drag releases and centered insertions. Apply the arrow rule below on
  endpoint release as well as body drop, never on a control-handle edit.
- Treat a member's own lock as a spatial pin. A drawn frame may adopt an
  independently locked, unframed Auto element without moving it. A locked
  owner blocks membership changes, including Auto and wrap. For mixed locks,
  lock all explicit targets unless all are individually locked, then unlock
  all. Use the existing Arrange behavior as-is across all elements (no band
  splitting).
- Disable Frame selection for a selection containing frames. For mixed
  Ungroup, remove selected wrappers first, then detach selected members of
  surviving unlocked frames. Keep independent locks when changing membership.
  Allow explicit wrapper removal even when locked, as for Delete. The frame
  menu omits Cut in the spec, though keyboard Cut remains available.
- Give the header a focusable, named activation action and a separate Rename
  action. Enter or Space on the focused tab activates once. Name in options
  opens the same inline field as Rename. Use the Outline fallback in menus
  and distinguish duplicate labels by position in the list, targeting IDs.
  Check browser interception of Ctrl/Cmd+G and Ctrl/Cmd+Shift+L on web.

## Implementation checklist

Paths below are relative to `lib/canvas/` and `test/canvas/` unless qualified.
Run each stage's portable tests with `flutter test <test-file>` on the VM.

### 1. Document v11 and session invariants

- [x] In `document/canvas_document.dart` set `CanvasDocument.version` to 11.
  Extend the existing parts `canvas_element.dart` and `document_codec.dart`.
  Add strict `frame` dispatch, a nonempty ID, finite body position, minimum
  160 × 120 size, string name and ARGB border color. Forbid rotation, fill,
  `frameId` and `autoFrame` on frames. Default frame `autoArrange` to false
  and reject true so no promotion path can opt a frame in. Check the inherited
  `@JsonKey(defaultValue: true)` on non-frame Auto in the generated reader.
- [x] Add `locked` to every value. Keep `frameId` and `autoFrame` on the six
  non-frame variants only. Omit false locks, absent owners and true membership
  Auto on write. Reject unknown keys, wrong types and explicit null flags.
  Support clearing an owner separately from leaving it unchanged in `copyWith`.
  Cover constructors, Pen and Arrow copy paths, equality, hashing and
  validation. Preserve all three fields in `CanvasView._toCode` and `_toText`.
  Run `dart run build_runner build` and review `document/canvas_document.g.dart`.
- [x] Extend `validateElementRelationships` to enforce unique IDs, then
  resolve each owner against the complete ID map (no frame-prefix band rule).
  Reject missing or non-frame owners. Exclude frames in
  `isArrowAttachmentTarget`. Keep [arrow validation](../specs/arrow-attachments.md)
  for both ends. Share these checks across document decode, clipboard decode
  and prospective session documents. Allow only live, unique Text or Frame
  IDs in `validateOutline` and `setElementInOutline`. Retain bounded decoding
  and `canvasOutlineMaxDepth = 3`.
- [x] In `editor/editor_session.dart`, insert new frames at the back
  (index `0`) and non-frames at the front, preserving internal order, including
  batches. Exclude frames from `promoteAuto`, `_change` promotion and
  `setAutoArrange`. Keep `arrange` using the existing single-stack permutation
  check. Add named operations for draw, wrap, fit, resize, rename, membership
  and lock. Validate live targets before writes.
  Draw and wrap publish the wrapper, memberships and root row together.
  `insert` already closes history, so avoid follow-up edits after insertion.
- [x] Extend `remove` to clear surviving memberships, detach removed arrow
  targets at their last resolved ends and prune Outline descendants in one
  snapshot. Compose both changes on a surviving member arrow. Keep the
  unbracketed `CanvasView._removeIds` path for an entire Eraser sweep. Delete
  uses only explicit IDs, including the strip's single wrapper. Cut has its
  own capture rule in stage 4.
- [x] Extend `geometry/element_geometry.dart` for frame translation and bounds.
  Add `geometry/frame_geometry.dart` for pure body, tab, strip, containment and
  padded-union calculations. Supply layout data from the view. Add
  `CanvasTool.frame` in `editor/editor_history.dart` and `EditorField.frameName`
  with a frame-only edit guard in the session. Keep typed snapshots and
  viewport exclusion. Close prior typing before a real command, finish once
  afterward and preserve redo on rejected or unchanged commands.

**Check** with `document/canvas_document_test.dart`, new
`geometry/frame_geometry_test.dart` and `editor/editor_session_test.dart`.
Cover canonical omissions, malformed values, illegal references,
mixed Outline depths, conversion,
wrapper removal with a surviving arrow, grouped history and redo. Exercise
the codec and session before mounting the new element. Complete exhaustive
view dispatch in stage 2 before running the widget suites.

### 2. Draw, target and stack a hollow frame

- [x] Add `editor/tools/frame_tool.dart` following ShapeTool. Keep only the
  accepted primary pointer and canvas-space draft, normalize reverse drags,
  clear before callback, discard undersized or canceled drafts. Route through
  `editor/canvas_input.dart`. Wire F in `editor/canvas_shortcuts.dart` and the
  tool button in `editor/canvas_page.dart`. Successful placement returns to
  Select and activates the frame in the placement operation. Use the existing
  default canvas color. Keep touch navigation with the grid.
- [x] Add these files under `editor/elements/frame/` following the local
  [element](../../lib/canvas/editor/elements/AGENTS.md) and
  [tool](../../lib/canvas/editor/tools/AGENTS.md) rules.

  | File | Responsibility |
  | --- | --- |
  | `frame_element_view.dart` | Plain unfilled border, tab, lock indicator, drop/selection strokes, resize handle and inline name field. |
  | `frame_preview.dart` | Pointer-transparent drawing preview using the draft and viewport. |
  | `frame_editor_resources.dart` | Retained name controller and focus node using `editor/element_resources.dart`. Synchronize restoration without submitting edits. |
  | `frame_tool_settings.dart` | Active-frame Outline item and Fit to contents controls, wired in stage 4. |

- [x] In `editor/canvas_view.dart` mount one grid child per frame, including
  its 34-unit tab above the saved body. Share the title sizing, typography, and
  editing field with code blocks via `editor/widgets/block_title_tab.dart` and
  `geometry/title_geometry.dart`, while keeping the frame's seamless outline and
  using `simulatedGlass` for the tab fill in Glass mode.
  Measure the single-line label with the rendered style, text scale, padding
  and lock indicator. Clamp width to 76 through body width. Use that same
  rectangle for layout and targeting. Keep the body center for
  membership and jumps, and offset the left strip to the body. Retain
  resources across culling, detach on removal and dispose after unmount.
- [x] Fix oversized children in `infinite_lazy_grid` (`render.dart:459`) by
  changing `constraints.loosen()` to `const BoxConstraints()` so children are
  never capped to the viewport and any child that wrongly tries to expand fails
  immediately instead of clamping silently. Verify existing elements pass layout, culling,
  painting and hits at the far corner of a frame larger than the viewport.
- [x] Update the grid revision in `pubspec.lock` (resolves `2f61b635`).

#### Hit testing

Use four strips centered on the edges, each `7 / viewport.scale` canvas
units wide, plus the actual tab. At minimum zoom a 120-unit body is only
12 screen pixels tall, so two fully inward strips would swallow the center.
Include the outer half-strips in the grid child's bounds and refresh that
padding on zoom. Keep saved geometry, Fit, jumps and glass independent of
hit padding. Let `CanvasBodyGesture` defer to those children.
Keep decoration and previews pointer-transparent. Bypass the full-box
`_CanvasElementHost` AbsorbPointer for frames and gate the individual targets
instead. Otherwise modifier selection and Eraser can hit the entire rectangle.
Keep active resize and overlay controls separate from the body recognizer.

Use the same regions for `CanvasView.hitTest` and filter frame candidates from
`overlappingChildren` in `CanvasView.overlapping` after converting the marquee
to canvas space. Accept a positive strip or tab intersection or full enclosure.
Keep other grid hits in order. Empty interior passes through to lower targets
or canvas marquee, Paste-only secondary click, quick text and Eraser. Extend
the existing quick-text/shape tap tracking to distinguish two presses on the
same live header and enter Rename on the second click. Border, controls,
drags and mixed pairs cancel recognition.
Single clicks activate immediately. Dragging an inactive frame keeps it inactive.

#### Arrange and foreground lift

- [x] Keep the existing single-stack `Arrange` flow unchanged — no `scope`
  change in `infinite_lazy_grid` and no band partitioning in `CanvasView`.
  New frames insert at index `0` with `autoArrange = false` fixed; omit the
  Arrange Auto toggle on frames (and scope it to non-frames in mixed
  selections), moving initial menu focus to the first enabled action when Auto
  is absent.
- [x] Use `_activeElement is FrameElementData ? null : _activeElement?.id` for
  both `foregroundChildId` and effective backdrop order.

#### Selective glass

- [x] Skip `FrameElementData` in `CanvasView._updateBackdropFootprints` so
  frames do not participate in clear-backdrop detection at all. Keep
  `editor/glass_backdrop_bounds.dart` and `GlassBackdropFootprint` unchanged.

**Check** new `editor/tools/frame_tool_test.dart` and
`editor/elements/frame/frame_element_test.dart`, plus the editor's
`canvas_input_test.dart`, `canvas_selection_test.dart`, `canvas_eraser_test.dart`,
`canvas_arrange_test.dart` and `selective_canvas_glass_test.dart`. Test zoom,
blank tab space, empty versus enclosed marquee, overlapping frames, normal
single-stack Arrange with frames, active paint order, and Glass cards inside
frames remaining unaffected by the frame.

### 3. Move, drop and lock

- [x] Derive effective lock in EditorSession from the element's own bit or
  its live owner's bit. Locking a frame never rewrites members' bits.
  Recheck at gesture start, update and commit. Guard session movement, each
  resize, Fit, rotate, arrow point and endpoint writes, and filter Eraser hits
  before removal. Keep ordinary Delete, Cut, Copy, selection, content editing
  and Unlock available. A locked arrow still projects its attached ends from
  moving targets. An inherited lock can only be lifted on the owner.
- [x] Project effective lock into the per-element render state so a parent
  toggle refreshes unchanged members. Hide Move, Rotate and Resize, including
  handles in Text, Code, Media, Shape and Frame views, inline media movement
  and the `ArrowEditor` point overlay. Discard a stale endpoint draft. Keep
  Pen selection-only with menu and keyboard locking. Do not absorb editor
  events or disable text selection.
- [x] Add one session membership resolver for preview and commit. CanvasView
  supplies current measurements and resolved endpoints. Use body centers for
  blocks, stroke bounds for Pen and the two ends for Arrow. Use retained grid
  sizes for natural-height Text, declared estimates when unmeasured, current
  media sizes or placeholders, and Code body geometry excluding its tab.
  Reuse `arrow_anchor_geometry.dart` and `transforms.dart`. For wrap and Fit
  union the best known canvas bounds including rotated corners, Code tabs,
  strokes and projected curves. Pad by 32 on all sides and expand symmetrically
  to the minimum. Disable Fit for empty or locked frames. Fit and resize
  change only the wrapper.
- [x] For each eligible member, scan frames front to back in saved order,
  skipping locked candidates. Choose the first containing body or clear the
  owner if none qualifies. Never release a locked owner's members. Resolve
  non-arrows first, then arrows against the prospective membership map.
  Each end must lie inside the same frame or attach to one of its members.
  Reject bridges between distinct owners even in overlapping bodies. Ignore
  curve bounds. Enabling Auto resolves immediately. Disabling it freezes
  ownership. Move to, Remove and Frame selection set exact owners and
  `autoFrame: false`. Reject changes into or out of locked frames in the
  session as well as the UI.

#### Gesture boundaries

1. **Down.** Keep CanvasInput's pointer, element lifetime and pre-press
   selection. Wait for an accepted translation. No candidate on a click.
   On the first nonzero delta start the existing transform history boundary.
2. **Move.** In `EditorSession.move`, expand the explicit targets once per
   update to the set union with all stored members of targeted frames.
   Filter effective locks, then translate each remaining ID once by
   `screenDelta / viewport.scale`. Keep `moveElement(keepAttachedEndpoints: true)`
   for free ends and handles. Reproject bound ends from live targets.
   Never move or promote an unselected external arrow because a target moved.
   Include offscreen members without querying their layout.
3. **Preview.** Track only directly moved Auto non-frames whose owner is
   outside the moving frame set. Even explicitly selected members travelling
   with their frame are excluded. After geometry sync, resolve each eligible
   drop and expose the distinct candidate IDs as transient border highlights.
   Recompute on relevant layout or lock changes. No membership writes or
   history during preview. Never rescan a moving frame's contents.
4. **Release.** Recheck live IDs, locks and final geometry. For object drags
   finish at the bound recognizer's successful end after its last delta.
   Raw `pointerUp` can precede that callback. Handle the Code preview's own
   up path, Move strip and raw `_ArrowDragGesture` release too. For an endpoint
   draft, commit its final snap first. Apply changed owners in one session
   batch **before** `finishOperation`, with no intermediate history boundary.
   Movement, promotion and drop undo together. Clear all highlights.
5. **Cancel.** Distinguish release from cancellation in
   `widgets/canvas_press.dart`, body callbacks and the strip's `_ElementDrag`,
   which currently ends on both paths. On interruption, blocked input, lost
   target, tool change, restoration or disposal, clear candidates and drafts,
   skip detection and invalidate late callbacks. Finish already published
   movement as today. Canceling an endpoint or drawing draft publishes
   nothing. Resize, rotation, Fit and layout refresh alone never cause drops.

- [x] On a drawn frame's accepted up, adopt only unframed Auto elements
  qualifying for that new body, resolving arrows last. Wrap uses only the
  explicit selection. Apply placement membership before publishing new tool
  elements, quick text, plain/fenced text, links, images and file drops.
  Keep batch insertion atomic. Preserve the serialized paste exception.

**Check** session, input, `editor/canvas_history_test.dart`, Eraser, selection and
`editor/elements/arrow/arrow_element_test.dart`. Exercise enter/cross/leave,
frontmost unlocked choice, separate candidates in a group, cancel and stale
release, Auto off/on, one-step undo/redo, frame plus selected child, pinned
members, locked source and destination, unmeasured and culled members,
internal, remote and bridging arrows, endpoint cancellation, and no adoption
on resize or frame motion. Verify editing and deliberate removal still work.

### 4. Clipboard, controls and Outline

- [x] In `editor/canvas_clipboard.dart` set `canvasClipboardVersion` to 5.
  Expand copied and cut frames to their stored members, deduplicate in document
  order and capture lifetimes before awaiting. Clear external owners before
  encoding, even for arrows. Retain `autoFrame`. Capture resolved ends and
  strip external bindings as today. Only after a successful Cut write remove
  the captured surviving lifetimes in one operation. Never expand again after
  the wait. Keep [async edit rules](../adr/0001-cancel-unfinished-pastes.md).
- [x] Validate v5, source directory, elements and internal references
  before attachment I/O. Reject v4 and malformed marked payloads without text
  fallback. Allocate all UUIDs first, remap owners and arrow targets together,
  clear every lock and apply the existing paste offset once. Preserve
  cross-directory attachment handling. Insert frames at the back and non-frames
  at the front, select inactive copies and add no Outline rows. A lone member
  cannot rejoin its original on paste.
- [x] Add Lock/Unlock to `editor/widgets/element_transform_controls.dart`
  beside Move, Arrange and Delete. Keep Rotate only where supported. Update
  the four-button height and portal sizing for the actual visible controls.
  Show inherited lock as pinned by the owner. Bind the four frame options in
  CanvasPage through the existing ToolOptions slot with no duplicate Lock.
  Route Fit and Rename through CanvasView where measurements and focus live.
  Add the panel to `editor/previews/tool_settings_preview.dart`. Reuse
  `widgets/canvas_toolbar.dart` and `widgets/canvas_chrome.dart` responsive
  layout and verify wrapping with the extra button.
- [x] Extend CanvasView's existing context menu with the
  [per-target actions](../specs/frames.md#controls-and-options-no-duplication).
  Offer Frame selection for loose elements, Frame → Auto, Move to and Remove
  for non-frames, and Rename, Fit and Ungroup for wrappers. List every frame
  by name and disable locked destinations and transfers out of locked owners.
  Preserve captured targets, clipboard availability, conversion, Arrange and
  empty Paste-only routing. Recheck live targets when dispatching.
- [x] In CanvasShortcuts dispatch Ctrl/Cmd+G, Ctrl/Cmd+Shift+G and
  Ctrl/Cmd+Shift+L once on key-down. Use captured menu targets when applicable,
  otherwise selection then active ID. Keep the strip scoped to the active
  element for Lock and Delete.
  Keep focused fields, modal routes and menus in control. Plain F leaves
  Ctrl/Cmd+F for Find.
- [x] Wire name editing through the session's logical field grouping,
  CanvasView focus lookup, editing/clipboard guards and retained resources.
  Recheck lifetime before requesting focus after mount. Keep native selection,
  paste and local undo. Enter outside IME composition, Escape or click-away
  finishes without reverting. Restore canvas focus on keyboard completion.
- [x] In `editor/widgets/canvas_outline_panel.dart` replace the Text-only
  row filter with live label dispatch. Reuse the same row, feedback, focus
  and drag rules without an icon or automatic nesting. Use `_jumpFromOutline`
  and `_jumpToElement` with frame body center, reduced motion, interruption
  and stale-target checks. Keep the panel open, zoom, selection, activation,
  editing, order and history unchanged.

**Check** `editor/canvas_clipboard_test.dart`, `canvas_shortcuts_test.dart`,
`canvas_outline_panel_test.dart`, `element_resources_test.dart`, frame tests
and `editor/widgets/` suites. Include failed and delayed Cut, malformed
fragments before byte access, both mappings on one arrow, repeated unlocked
pastes, IME, keyboard and semantics activation, cull/restore, panel labels,
reordering, stale jumps and descendant promotion. Confirm frame names neither
generate attachment reads nor appear in Find. `attachment_references.dart`
already reads only Text and Media. `editor/canvas_search_client.dart` filters
to Text, Code and Shape and handles other values with a default branch.

### 5. Rollout and verification

- [x] Update the v10 test descriptions and assertions to v11 (no migration or
  legacy handling) in `test/canvas/document/canvas_document_test.dart` and v4
  clipboard descriptions and rejection cases. The bundled
  `assets/demo/canvas.elseplane.zip` and `docs/examples/what-is-all-this-about/what-is-all-this-about.canvas.json`
  are v10; bump them to v11 (no legacy reader) and update the literal 10 in
  `test/library/debug/demo_asset_content_test.dart` so Demo import and tests
  stay green. Back up existing work before upgrading. Use disposable stores for
  incompatibility tests.
- [x] Round-trip v11 with members, locks, Outline, arrows, viewport and media
  through IndexedDB, SQLite, ZIP and GitHub transfer tests. Check shared-link
  decode and Linux mirror output. Reject v10 on load without replacing data.
  Verify imports report invalid canvases as skipped and preserve valid
  siblings under the [transfer rules](../specs/folder-based-canvas-transfers.md).
  Leave storage schemas, transfer containers and attachment paths intact.
- [x] Recheck the updated contracts against the [acceptance criteria](../specs/frames.md#acceptance-criteria).
  Run the following from the project root. Keep any new browser-only cases
  in separate files with `@TestOn('browser')` above `library;`.

  ```sh
  flutter analyze
  make test-vm
  CHROME_EXECUTABLE=/usr/bin/chromium flutter test --platform chrome \
    test/library/library_store_web_test.dart test/app/shared_canvas_test.dart \
    test/library/transfer/canvas_project_files_web_test.dart \
    test/canvas/editor/elements/text/text_element_web_test.dart \
    test/canvas/editor/elements/media/media_element_web_test.dart
  make build
  flutter build linux --debug
  ```

- [ ] Launch Linux with `flutter run -d linux`. On web and Linux draw and wrap, edit and navigate, drag across
  overlapping frames at several zooms, lock, erase, undo, paste and reopen.
  Check narrow chrome, large frames, culled text and actual shortcut delivery.
  Follow the [Linux first-build checks](linux-desktop.md#first-build-checks)
  including close/restart with disposable data, failed-save retry and whole
  library export. Respect the [hands-on checkpoint](linux-desktop.md#hands-on-checkpoint).
  Record results and outstanding checks before marking the plan complete.

## Automated results

Elseplane analysis passed. All 1,039 VM tests and 17 focused Chrome tests
passed, as did the Wasm web and Linux debug builds. The grid passed 118
tests. Its analyzer reported five existing `prefer_initializing_formals`
infos. No existing element expanded to infinity. Switching between tool
controls exposed a height overflow, fixed by letting the outgoing and incoming
controls keep their natural sizes. The temporary override was removed and
`pubspec.lock` now resolves `infinite_lazy_grid` at `2f61b635`.
