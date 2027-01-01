# Session

The open document and everything a person is doing with it: selection, the open
field, the chosen tool and undo. `EditorSession` is the only writer of the open
document, and holds the layout that says where its elements are.

**Belongs here:** edits and the rules that say when one is allowed, undo
grouping, building new elements, and turning elements into others, such as copies
with new IDs.

Edits come in two kinds:

- **Commands** such as `addText`, `delete`, `arrange` and `duplicate` are one complete undo
  step. Call them directly, without `finishOperation`.
- **Open edits** leave the undo step open until `finishOperation`. They are for
  typing and for drags: `move`, `resize`, `rotate`, `erase`, `insertDragCopies`
  and the text setters.

**Goes elsewhere:**

- Pointer and keyboard handling: `input/`.
- Calculating positions: `geometry/`.
- Text controllers, focus and loaded images: `elements/`.
- Saving: `library/`.
