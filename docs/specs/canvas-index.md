# Canvas index

Status: proposed.

## Scope

The canvas index is a hand-ordered table of contents for one canvas. Users can give selected Text, Code, and Shape elements short labels and use the index to jump to them. Media, pen strokes, and arrows are not indexable.

## Behavior

### Label an element

- The active Text, Code, or Shape element has a single-line **Index** field in its tool options. The field is not shown during shape creation. A shape does not need an on-canvas label to be indexed.
- Index labels never appear on the canvas itself. Editing an index label does not change a block’s content, code title, or shape label.
- Leaving the field applies the draft to the element it was opened for, including when clicking another element or opening the canvas picker. Enter applies the draft when an input method is not composing text. Escape applies the draft and leaves the field. If the next action saves or switches the canvas, the draft is applied first.
- Trim leading and trailing whitespace. An empty result removes the entry. A changed label makes one canvas undo step; typing and reapplying an unchanged label do not.
- Focusing the **Index** field ends active Markdown or shape-label editing without deactivating the element. While the field has focus, normal text shortcuts, including local undo, stay in the field. Canvas Undo and Redo restore the saved label and follow the normal [canvas history rules](interaction-model.md#undo-and-redo).

### Order and nest entries

- A newly labeled element appears at the end of the root list. Renaming an entry leaves its position unchanged. Every row represents a live indexed element; there are no standalone folders.
- As in Explorer, drag a row with the primary mouse button to place it before or after another row. Drop in the center to nest it. Unlike Explorer, every row can accept children. Moving a row moves its subtree. Reject self-drops, moves into a descendant, and moves that would leave the tree unchanged.
- A move changes only the index and is one undo step. It does not change canvas geometry, stacking order, activation, or selection. Canvas edits such as automatic stacking changes do not reorder the index.
- Clearing an index label or deleting an indexed element removes its row. Surviving descendants move up in place to their nearest surviving ancestor, or to the root, in the same relative order. This also applies when a single action removes multiple related elements. Undo restores the previous subtree along with any deleted elements.
- Copying and pasting an indexed element creates an unindexed copy. Cut removes the original and promotes surviving descendants like any other deletion; pasting the cut element does not restore its index entry.

### Open and use the panel

- At viewport widths of 900 logical pixels or more, a muted **Index** icon appears at the bottom-left when the canvas has at least one entry. It opens a compact panel upward from the same corner, with the app’s Glass or Solid styling. The panel is about 240 logical pixels wide and grows with its contents up to the available height. A dismiss button closes it.
- The rows scroll within the panel. Wheel input over the panel does not pan or zoom the canvas, even when the tree cannot scroll farther. The trigger, dismiss button, rows, and branch controls have accessible names and work with keyboard focus and activation.
- A row with children has a chevron. Branches start expanded. Toggling a chevron does not jump or change the saved document. Switching canvases resets the panel and branch state. Removing the last entry closes and hides the panel and trigger. The index does not accept input while canvas input is blocked, including when Find, Explorer, Settings, or another modal is open.

### Jump to an element

- Activating a row centers its element at the current zoom using the same camera behavior as [Find in canvas](find-in-canvas.md#choose-and-jump). Use an immediate jump when reduced motion is on. Recenter at most once after a never-rendered auto-height Markdown block is measured. Ordinary pan or zoom interrupts the jump. Ignore a target that was removed or replaced, even if another element reuses its ID.
- Jumping does not activate, select, edit, or promote the destination, or create an undo step. A pointer jump does not end an active on-canvas editor. If clicking the row takes focus away from a dirty **Index** field, the field saves as usual; that edit is separate from the jump.

### Save and reopen

- Index labels and hierarchy are part of the v9 canvas document, separate from element stacking order. They survive local autosave, ZIP export and import, and GitHub transfers.
- v9 intentionally does not read v8. The app ships with a converted demo that opens from the Demo button. Committed Elseplane Notes canvases are converted separately afterward. Old browser saves and public share links that still point to v8 canvases are unsupported. An unreadable browser library must report its load failure without opening or saving a blank replacement, as required by [browser canvas persistence](browser-canvas-persistence.md).

## Acceptance criteria

- Label Text, Code, and a Shape without an on-canvas label. All three appear at the root without changing their visible content.
- Enter, Escape, and leaving the field each apply a changed label once. Enter during composition does not apply it. Clicking from one shape to another saves the draft to the first shape. Opening Explorer with a dirty field includes the label in the outgoing canvas save.
- Drag rows before, inside, and after other rows. Reject cycles and no-ops. Undo restores the previous tree without changing element stacking. Deleting `A` and `B` together in `A → B → C` promotes `C` in place, and Undo restores both elements and the subtree.
- Copy and paste an indexed block and confirm the copy is unindexed. Reload or export and import a v9 canvas and confirm its index is unchanged.
- Jump to an offscreen block at the current zoom without changing selection or editing. Check keyboard activation, chevrons, blocked input, a short viewport, and dismissal when the last entry is removed.

## Non-goals

No mobile layout, Settings toggle, automatic zoom-to-fit, landing highlight, Find matches on index labels, standalone folders, or runtime v8 migration.
