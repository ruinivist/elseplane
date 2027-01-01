# Project

The portable file tree that people export, import and sync: a folder of
`.canvas.json` files with their `attachments` folders. This is where a tree is
read, checked and written, as JSON files or as a ZIP.

The path rules live only here. A tree is checked once: when a source is read, or
when an export is built. Code that receives a checked tree doesn't check again.

**Belongs here:** path rules, encoding and decoding, ZIP limits, picking and
saving project files, and the bundled demo project.

**Goes elsewhere:**

- Saved canvases, choosing what to export, merging an import: `library/`.
- What one canvas document contains: `canvas/document/`.
- Talking to GitHub: `sync/github/`. Writing the folder mirror: `sync/publishing/`.
