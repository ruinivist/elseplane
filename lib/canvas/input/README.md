# Input

Turns presses, drags and keys into edits of the session. `CanvasInput` decides
when a gesture starts, ends or is canceled, and whether a command may run now.

**Belongs here:** pointer and keyboard handling for the canvas, and what input
may ask of the measured view. Nothing here draws.

**Goes elsewhere:**

- What an edit does to the document: `session/`.
- Widgets that recognize a press on an element: `widgets/`.
- Previews of unfinished drawings: `elements/`.

Before adding a click, drag, handle or key, read the
[gesture guide](gestures/AGENTS.md).
