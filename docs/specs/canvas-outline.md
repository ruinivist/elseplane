# Canvas outline

Status: accepted.

## Scope

Outline is a hand-ordered table of contents for one canvas. Users can include Text blocks and jump to them. Other element types cannot be outline entries.

## Behavior

### Include and label a Text block

- Active Text blocks have a **Show in outline** switch in their tool options. Turning it on appends the block to the root list. Turning it off removes its entry and promotes surviving descendants in place.
- Changing the switch closes Markdown editing without deactivating the block, like the other Text options. Finish the typing undo group first so one Undo reverses the switch without undoing the text. Membership does not change the block’s content, styling, geometry, or stacking order.
- Derive the label from the first nonblank Markdown line (LF, CRLF, or CR). Before trimming, check for a simple ATX heading: up to three leading spaces, then one to six opening hashes followed by a space, tab, or end of line. Only for a heading, strip the opening hashes and any trailing run of hashes preceded by whitespace. Trim the resulting label and leave inline Markdown as written. If the result is empty, or there is no nonblank line, use `Untitled`. Do not scan later lines for a replacement.
- For example, `# C#` becomes `C#`, `# Issue #42` becomes `Issue #42`, `# ###` becomes `Untitled`, and plain `Topic ###` stays `Topic ###`.
- Editing a block updates its label live without moving its row. Long labels use one line with a trailing ellipsis in the panel and drag preview.

### Order and nest entries

- Drag a row with the primary mouse button. Drop before or after another row, or drop in its center to append as its last child. Moving a row moves its subtree.
- Allow at most three levels: root, child, and grandchild. Reject self-drops, drops into a descendant, drops that would put any node below level three, and drops that leave the tree unchanged. An accepted drop inside a collapsed parent expands it; rejected drops leave collapse state and redo history intact.
- An accepted move is one undo step and changes only the outline. It does not move or reorder blocks on the canvas, change activation or selection, or end an active editor. Changes to canvas stacking order do not reorder the outline.
- Removing membership or deleting an outlined block, including with the Eraser or Cut, promotes surviving descendants in place to the nearest surviving ancestor or to the root. Relative order is preserved even when one action removes several related blocks. In `A → B → C`, erasing only `A` promotes `B → C`; deleting both `A` and `B` promotes `C`. Undo restores the original subtree and any deleted blocks.
- Undo and Redo follow the usual [document restoration rules](interaction-model.md#undo-and-redo), including clearing activation, selection, and editing. Pasting a copy or cut block does not add it to the outline.

### Open and use the panel

- At viewport widths of at least 900 logical pixels, a muted **Outline** icon appears in the lower left when the canvas has an entry. It opens a non-modal Glass or Solid panel above that corner, about 240 logical pixels wide. The panel fits below the top chrome without overlapping the title or notifications. If there is no room for the header, do not open the panel until it fits.
- Only the rows scroll; keep the header and **Close outline** button visible. Wheel input over the panel does not pan or zoom the canvas, even at the scroll boundaries.
- Give the panel, **Open outline** and **Close outline** buttons, rows, and branch buttons accessible names. All controls support keyboard focus and activation. Keyboard or assistive activation moves focus into the panel on open and back to the trigger on close. Pointer actions do not take focus from an active editor. If a focused panel disappears with the last entry, return focus to the canvas, without opening an editor.
- Escape does not close Outline. It does nothing while focus is inside the panel; other surfaces retain their normal Escape handling when they own focus.
- Branches start expanded. **Expand** and **Collapse** change only presentation state and do not jump. Forget a branch’s collapse state when it loses all children, even while the panel is closed. Switching canvases resets the panel and branch state. Removing the last entry closes the panel and hides the trigger.
- Ignore Outline input while canvas input is blocked, including when Find, Explorer, Settings, or a modal route is open. Blocking during a drag must not leave a drop highlight or allow the release to change the outline, expand a branch, or add an undo entry.

### Jump to a block

- Activating a row keeps the panel open and centers the block at the current zoom. Reuse the camera behavior from [Find in canvas](find-in-canvas.md#choose-and-jump), including reduced motion, interruption by pan or zoom, and stale-target checks. Allow one post-layout recenter for a previously unmeasured auto-height Markdown block.
- Jumping does not activate, select, edit, or promote the destination, create an undo step, or explicitly end the active editor. Normal viewport culling still applies when a jump takes an editor offscreen.

### Save and reopen

- Store the hierarchy as `outline` in the v10 canvas document, independently of stacking order. Each node contains a required string `elementId` and optional `children`. Every ID refers to a live Text block and appears at most once. Reject unknown node keys, null lists, and nodes below level three. Omit empty `outline` and `children` lists on save; accept explicit `[]` on read, including on a level-three leaf.
- The outline survives autosave, ZIP export and import, and GitHub transfers. Transfer containers and attachment paths are unchanged.
- Read only v10. Older documents follow the existing unsupported-schema handling; there is no migration or fallback reader. If an incompatible document prevents the browser library from loading, show the existing load failure without opening or saving a blank replacement, as required by [browser canvas persistence](browser-canvas-persistence.md).

## Non-goals

Mobile layout, a Settings toggle, keyboard drag reordering, custom labels, standalone folders, zoom-to-fit, a landing highlight, and runtime migration.
