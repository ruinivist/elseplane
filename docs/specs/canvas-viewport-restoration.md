# Canvas viewport restoration

Status: accepted

## Behavior

- Remember each local canvas's pan and zoom in the current browser. On reload
  or when returning to a canvas, restore its last saved view before showing
  it, without animating or fitting to the content.
- Restore the same canvas coordinate at the viewport's top-left and the same
  zoom (within supported limits). Resizing the window can change how much of
  the canvas is visible.
- With no usable saved view, open at offset `(0, 0)` and 100% zoom. Newly
  created or imported canvases start there. Renaming, moving, or overwriting
  an existing canvas in place keeps its view. Panning or zooming the temporary
  blank canvas on first launch does not save that canvas or its view.
- Save after navigation settles, including motion from inertia and canvas
  jumps. On a canvas switch or when the browser hides the tab, try to save the
  latest view even if motion hasn't settled. Returning to a still-open tab
  does not reposition the canvas. A quick reload or abrupt exit before a
  checkpoint can restore an older view.
- Remembering a view does not change the canvas document, undo history,
  exported files, or GitHub commit status. Views do not travel across browsers
  or devices. Missing, invalid, or unavailable view storage never blocks
  opening, editing, or switching canvases.
