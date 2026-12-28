# PDF viewing in Media

Implemented for [web and Linux](../specs/interaction-model.md#pdf-viewing).
The Code title and left transform controls belong to the block. The active
reader keeps navigation and zoom inside the top-right corner as pages scroll.

```text
          [ Research notes               ]
 [move]   +--------------------------------------------+
 [rotate] |             [ < 5 / 15 > | - 100% + | fit ]|
 [layers] |                                            |
 [lock]   |   Page content scrolls under the controls  |
 [delete] |                                            |
          +-------------------------------------------/+
```

## Rendering and storage

[Media](../../lib/canvas/editor/elements/media/pdf_reader.dart) uses the MIT-licensed
`pdfrx` package (3.9.1) to render local bytes with PDFium. The web build ships
the worker and WebAssembly module with the app. Linux bundles the native
library. Deploy the full build output on each platform. Reading needs no
external viewer or document service.

The [attachment store](../specs/attachment-paths.md) retains the original file.
Picker and drop imports check the 10 MiB limit and reject unreadable or
encrypted documents. [Transfers](../specs/folder-based-canvas-transfers.md)
preserve available bytes without rendering them. A missing file leaves its
reference and reading state intact.

Canvas schema v12 adds the PDF title, viewport height, page, fractional offset
and zoom. The reader also accepts v10 and v11 canvases. The existing Media
width and rotation still apply. Each block keeps its own reading position
through [autosave](../arch/persistence.md) and unrelated undo or redo.

## Verification

- VM tests cover mixed page sizes, wheel handoff, zoom, resize, title editing,
  autosave, undo, duplicate views, invalid input, same-key attachment recovery,
  mixed drops and nested ZIP transfers.
- Focused Chromium tests cover browser attachment storage and Media input.
  In the web release, a 12-page PDF opened locally. Page jumps, scrolling,
  zooming, title editing, rotation and resizing worked. Reloading restored
  the same passage and geometry.
- The Linux release opened a saved, rotated PDF in an isolated library at
  page 6, a fractional offset and 125% zoom. Native file picker and desktop
  drag-and-drop still need a hands-on check for the
  [desktop support matrix](../specs/desktop-support.md).
