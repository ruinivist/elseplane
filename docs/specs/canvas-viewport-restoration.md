# Canvas viewport restoration

Status: accepted

## Behavior

- Store pan and zoom in the canvas document. Browser saves, canvas and library
  ZIP exports, and GitHub commits use the same `viewport` field: `{x, y, scale}`.
  On reload, switch, or document replacement, restore the document's view
  before showing it, without animating or fitting to the content.
- Restore the same canvas coordinate at the viewport's top-left and the same
  zoom (within supported limits). Resizing the window can change how much of
  the canvas is visible.
- New canvases and v10 documents without a `viewport` open at `(0, 0)` and
  100% zoom. The old browser-only views are not migrated. A present field
  requires finite coordinates within ±10^15 and finite, positive zoom.
  Normalize zoom to the supported range when reading the document.
  Importing over a canvas uses the imported view; renaming or moving it
  keeps its view. Navigation alone does not save the temporary first-launch
  blank canvas.
- Save after navigation settles, including motion from inertia and canvas
  jumps. On a canvas switch or when the browser hides the tab, try to save the
  latest view even if motion hasn't settled. Returning to a still-open tab
  does not reposition the canvas. A quick reload or abrupt exit before a
  checkpoint can restore an older view.
- Export and Commit capture the current view without waiting for navigation
  autosave. Navigation after capture cannot change the package being written.
  View changes count toward GitHub's uncommitted-changes marker, but do not
  create undo steps, clear redo, or change the view on undo or redo.
