# Canvas outline

Status: accepted.

## Scope

Outline is a hand-ordered table of contents for one canvas. Users can include Text blocks and frames and jump to them. Other element types cannot be outline entries.

## Behavior

Drawn and wrapped frames append a root row by default. **Outline item** toggles membership. Use the live plain name or `Untitled` with no special icon. Jump to the body center at current zoom. Frame membership never determines nesting.

### Include and label a Text block

- Text blocks have an **Outline item** switch in their tool options. Turning it on appends the block to the root list. Turning it off removes its entry and promotes surviving descendants in place.
- Changing the switch keeps typing open, like [every formatting option](interaction-model.md#typing). Finish the typing undo group first so one Undo reverses the switch without undoing the text. Membership does not change the block’s content, styling, geometry, or stacking order.
- Derive the label from the first nonblank Markdown line (LF, CRLF, or CR). Parse that line on its own. If Markdown recognizes it as an ATX heading, use the heading text. Otherwise, use the line as inline Markdown. Use the trimmed plain text, including image alt text. If the result is empty, or there is no nonblank line, use `Untitled`.
- For example, `# _Features?_` becomes `Features?`, `# C#` becomes `C#`, `# Issue #42` becomes `Issue #42`, `# ###` becomes `Untitled`, and plain `Topic ###` stays `Topic ###`.
- Editing a block updates its label live without moving its row. Long labels use one line with a trailing ellipsis in the panel and drag preview.

### Order and nest entries

- Drag a row with the primary mouse button. Drop before or after another row, or drop in its center to append as its last child. Moving a row moves its subtree.
- Allow at most three levels: root, child, and grandchild. Reject self-drops, drops into a descendant, drops that would put any node below level three, and drops that leave the tree unchanged. An accepted drop inside a collapsed parent expands it; rejected drops leave collapse state and redo history intact.
- An accepted move is one undo step and changes only the outline. It does not move or reorder blocks on the canvas, change the selection, or end typing. Changes to canvas stacking order do not reorder the outline.
- Removing membership or deleting an outlined block, including with the Eraser or Cut, promotes surviving descendants in place to the nearest surviving ancestor or to the root. Relative order is preserved even when one action removes several related blocks. In `A → B → C`, erasing only `A` promotes `B → C`; deleting both `A` and `B` promotes `C`. Undo restores the original subtree and any deleted blocks.
- **Convert to code** removes each converted Text block from the outline and promotes surviving descendants in place. One Undo restores both the Text blocks and the original hierarchy. Converting Code to Text does not add an outline entry.
- Undo and Redo follow the usual [document restoration rules](interaction-model.md#undo-and-redo), including clearing the selection and ending typing. Pasting a copy or cut block does not add it to the outline.

### Open and use the panel

- When the canvas has an entry, the viewport is at least 900 logical pixels wide, and the header fits below the top chrome, show the **Outline** panel open by default without moving focus. The non-modal Glass or Solid panel is about 240 logical pixels wide, sits in the lower left, and does not overlap the title or notifications. When any of those conditions are unmet, hide both the panel and its trigger.
- Closing the panel replaces it with an **Open outline** button while those conditions are met. Keep the panel closed until explicitly reopened, the canvas changes, or the outline becomes empty. The next time an empty outline gets an entry, show it open by default when it fits.
- Rows look like those in Explorer: the branch arrow comes first, each level indents by 16 pixels, and hovering colors the full row. Blocking the canvas does not change how the panel looks.
- Only the rows scroll; keep the header and **Close outline** button visible. Wheel input over the panel does not pan or zoom the canvas, even at the scroll boundaries.
- Give the panel, **Open outline** and **Close outline** buttons, rows, and branch buttons accessible names. All controls support keyboard focus and activation. Keyboard or assistive activation moves focus into the panel on open and back to the trigger on close. Pointer actions do not take focus from an active editor. If a focused panel disappears with the last entry, return focus to the canvas, without opening an editor.
- Escape does not close Outline. It does nothing while focus is inside the panel; other surfaces retain their normal Escape handling when they own focus.
- Branches start expanded. **Expand** and **Collapse** change only presentation state and do not jump. Forget a branch’s collapse state when it loses all children, even while the panel is closed. Switching canvases resets the panel and branch state. Removing the last entry closes the panel and hides the trigger.
- Ignore Outline input while canvas input is blocked, including when Find, Explorer, Settings, or a modal route is open. Blocking during a drag must not leave a drop highlight or allow the release to change the outline, expand a branch, or add an undo entry.

### Jump to a block

- Activating a row keeps the panel open and centers the block at the current zoom. Reuse the camera behavior from [Find in canvas](find-in-canvas.md#choose-and-jump), including reduced motion, interruption by pan or zoom, and stale-target checks.
- Jumping does not select, edit, or promote the destination, create an undo step, or explicitly end typing. Normal viewport culling still applies when a jump takes an editor offscreen.

### Save and reopen

- Store the hierarchy as `outline` in the canvas document (since v11), independently of stacking order. Each node contains a required string `elementId` and optional `children`. Every ID refers to a live Text block or frame and appears at most once. Reject unknown node keys, null lists, and nodes below level three. Omit empty `outline` and `children` lists on save; accept explicit `[]` on read, including on a level-three leaf.
- The outline survives autosave, ZIP export and import, and GitHub transfers. Transfer containers and attachment paths are unchanged.
- Read and save only the current document version. Reject older and future versions. If an incompatible document prevents the browser library from loading, show the existing load failure without opening or saving a blank replacement, as required by [browser canvas persistence](browser-canvas-persistence.md).

## Non-goals

Mobile layout, a Settings toggle, keyboard drag reordering, custom labels, standalone folders, zoom-to-fit, a landing highlight, and runtime migration.
