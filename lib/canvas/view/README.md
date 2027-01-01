# View

Puts the open canvas on screen: draws the document on the grid, and holds its
toolbar, menus, outline, Find dialog and clipboard.

**Belongs here:** what needs the mounted canvas or combines several element
types. Most of what differs between types is in `element_types.dart`, in switches
that name every type.

**Goes elsewhere:**

- How one type looks: `elements/`.
- Controls that elements use too: `widgets/`.
- Rules about edits: `session/`. Calculations: `geometry/`.
- The page around the canvas, with the title, Settings and dialogs: `app/`.
