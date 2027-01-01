# View

Puts the open canvas on screen: draws the document on the grid, and holds its
toolbar, menus, outline, Find dialog and clipboard.

`CanvasView` creates what one open canvas needs and connects it. Each job has its
own file: `MountedElements` shows the document on the grid, `ObjectMenu` is the
context menu, and `CanvasJumps` moves the view for Find and the outline. Widgets
find the session, input, grid and menu through Provider.

**Belongs here:** what needs the mounted canvas or combines several element
types. Most of what differs between types is in `element_types.dart`, in switches
that name every type.

**Goes elsewhere:**

- How one type looks: `elements/`.
- Controls that elements use too: `widgets/`.
- Rules about edits: `session/`. Calculations: `geometry/`.
- The page around the canvas, with the title, Settings and dialogs: `app/`.
