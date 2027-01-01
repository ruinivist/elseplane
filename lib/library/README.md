# Library

The saved canvases and folders. It keeps the file tree, saves the open canvas,
and merges imported files into the tree.

**Belongs here:** names, moves and deletes, the open canvas and its unsaved
work, which window may save a canvas, storage on web and desktop, choosing what an export contains, and the
file picker and the import dialog.

**Goes elsewhere:**

- Reading, checking and writing the exported files: `project/`.
- Picture and PDF storage: `attachments/`.
- Editing the open canvas: `canvas/session/`.
- Talking to GitHub: `sync/github/`. The library only remembers the chosen
  repository and what was last committed.
