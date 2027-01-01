# Session

The open document and everything a person is doing with it: selection, the open
field, the chosen tool and undo. `EditorSession` is the only writer of the open
document, and holds the layout that says where its elements are.

**Belongs here:** edits and the rules that say when one is allowed, undo
grouping, and turning elements into other elements, such as copies with new IDs.

**Goes elsewhere:**

- Pointer and keyboard handling: `input/`.
- Calculating positions: `geometry/`.
- Text controllers, focus and loaded images: `elements/`.
- Saving: `library/`.
