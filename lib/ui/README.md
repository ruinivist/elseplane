# UI

Controls that know nothing about canvases, files or sync, such as menus,
dialogs, sliders, notifications and the title field.

**Belongs here:** a control any feature could use, and its preview. It gets its
data and callbacks from the caller.

**Goes elsewhere:**

- Canvas controls: `canvas/widgets/`.
- The file picker and file tree: `library/widgets/`.
- Colors, text styles and icons: `theme/`.

Read the [UI guide](AGENTS.md) before adding or changing one.
