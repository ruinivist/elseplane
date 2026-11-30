# Canvas outline implementation

Status: active.

## Scope

Implement the [Canvas Outline specification](../specs/canvas-outline.md). Follow the accepted [interaction model](../specs/interaction-model.md), [editor lifecycles](../arch/editor-lifecycles.md), [UI ownership](../arch/ui.md), and [persistence](../arch/persistence.md) contracts. Keep a single document format without a compatibility reader or migration.

## Document and editor

1. Store immutable `CanvasOutlineNode` values in `lib/canvas/document/canvas_document.dart`. Store `outline` separately from `elements`, include it in equality and history, and keep the same immutable list when it has not changed. Set `CanvasDocument.version` to `10` and regenerate `canvas_document.g.dart`.
2. Keep the document codec strict. Decode the outline with bounded descent, counting nodes rather than list containers. Check each node’s exact keys, required string `elementId`, and optional non-null list `children`. Share one depth limit across decoding, in-memory validation, and move validation; enforce unique IDs and live Text targets. Omit empty lists on write and accept them on read. Use the existing version rejection and failure paths for browser storage, ZIP, GitHub import, and public links. Do not add a special case for old data.
3. Keep `EditorSession` the sole writer, with `isElementInOutline`, `setElementInOutline`, `canMoveOutlineNode`, and `moveOutlineNode`. Define drop positions in the editor without a UI dependency. Use the same validation for drop preview and commit. `moveOutlineNode` returns whether it committed so the panel expands a collapsed target only after a real inside drop.
4. Reuse the ordered prune-and-splice operation for toggling off and removing blocks, including Eraser and Cut. Publish the outline and element removal in the same snapshot. Bracket accepted membership changes and moves as separate history operations; do not finish a history operation for a rejected or unchanged request. Do not change the clipboard format.

## Text options and panel

1. Add **Show in outline** using `LabeledSwitch` in `TextToolSettings`. On activation, check the live active target, close the Markdown editor using the existing Text option behavior, and request membership from the session. The widget does not add its own undo boundaries.
2. Key `CanvasOutlinePanel` by session so switching canvases resets listeners, focus, and collapse state. Build rows from the current tree and the live Text values; derive the label with a small pure helper. Match the heading opener without consuming the separator before checking for optional closing hashes. Leave non-headings alone; do not add a Markdown parser. Prune collapse state when parents disappear or lose their children, including while closed.
3. Pass the panel through `CanvasView.chromeBuilder` to a lower-left slot in `CanvasChrome`. Let chrome constrain its height below the title and notifications. Keep the header outside the scrollable rows, with the existing pointer scroll boundary covering the panel. Keep the existing tree-row primitive and Explorer behavior. Constrain the Outline drag feedback to a single ellipsized line within the panel width.
4. Use the existing text-field tap region to preserve editor focus on pointer interactions. Transfer focus on keyboard or assistive activation after the destination mounts. Keep **Close outline** as the dismiss control. While focus is inside Outline, keep Escape out of the global canvas shortcut without dismissing the panel; preserve menu and modal priority.
5. Check both the live canvas input gate and the current modal route for Outline input. Recheck at drop dispatch and jump; do not rely on a rebuild to cancel an in-flight interaction. Clear drag hover when disabled and reject subsequent hover and release callbacks while disabled. Reuse the shared CanvasView camera jump and its existing target lifetime and post-layout checks.

## Rollout

- Ship the bundled `assets/demo/canvas.elseplane.zip` in v10 with no outline entries. Preserve other document data, member paths, and attachment bytes. Validate the ZIP through normal import and open it with the Demo button.
- Inventory the Elseplane Notes canvases and inspect their versions before conversion. Prepare the v10 files separately and coordinate publication with the app deployment so the interval of incompatible imports is short. Verify the converted set imports with zero skips and unchanged attachment bytes. No conversion script or legacy handling ships with the app.

## Verification

- **Document and storage:** Round-trip absent, empty, and nested outlines. Accept explicit `children: []` at level three and reject a real fourth level and malformed, unknown, null, duplicate, and non-Text entries. Check outline-only changes save. Verify generic unsupported-version handling, including an incompatible IndexedDB record that reports a load failure and leaves the saved library untouched. Check ZIP, GitHub import, and public link decoding.
- **Labels:** Verify the examples in the spec, a CRLF or CR document with leading blank lines, and an empty heading followed by nonblank text.
- **Session:** Verify Undo reverses the toggle before undoing preceding typing. Check move history, rejected and unchanged requests preserving redo, subtree depth validation, batch deletion and Eraser promotion, Undo and Redo, and paste without membership after Copy or Cut.
- **Panel and web:** Verify live labels, preserved editor focus on pointer clicks, keyboard focus handoff, Close and Escape behavior, collapse reset on canvas switch and when a parent loses its children, and expansion only on accepted inside drops. Block an in-progress drop before release. Verify wheel containment at both edges, Close visibility in a short viewport with overflowing rows, and dismissal on last removal. Jump to an offscreen block at the current zoom without activating it or closing the panel. Check that Explorer drag behavior is unchanged.
- Run focused unit and Chrome widget tests, `flutter analyze`, and `make build`.
