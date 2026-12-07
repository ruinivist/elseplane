# Restore canvas view on reopen

Status: superseded by [document-based viewport restoration](../specs/canvas-viewport-restoration.md).

## Scope

Implement the [viewport specification](../specs/canvas-viewport-restoration.md)
for web. No document schema, library database, transfer format, or dependency
changes.

## Design

- **CanvasView** owns live geometry. Pass the active canvas ID, initial view,
  and a change callback from Workspace through CanvasPage. Observe grid
  notifications but emit only when `(offset, scale)` changes, not on content
  layout or repaint. On first mount and a change of canvas ID, seed the
  controller before rendering that canvas. Use the existing nonanimated grid
  APIs: if pan changes, use `scrollBy` to move through the origin at 100% so
  a distant outgoing position cannot round off the incoming offset. Change
  zoom with `updateScalebyDelta` anchored at the viewport's top-left. Seed
  before subscribing, then use the result as the comparison baseline. Stop
  outgoing motion even if both positions are identical. A new editor session
  for the same ID does not reseed the grid.
- **Workspace** owns the save lifecycle. Read a canvas's saved view once
  before opening it. Keep only the latest changed view in memory and restart
  one trailing **300 ms debounce**. The timer, `visibilitychange` to hidden,
  and `_replaceEditor` on an actual ID change all call the same flush.
  Flush before changing `_fileId`; reject callbacks from an obsolete canvas
  lifetime. Write only changed views for canvases still in the durable
  library. Do not add a `pagehide` fallback or add viewport saves to the
  document save barrier.
  Remove the browser listener and cancel the timer on disposal.
- **Browser boundary**: Store `{x, y, scale}` as one small, namespaced
  `localStorage` record per stable library canvas ID, using the existing web
  dependency. Reads and writes are synchronous so a lifecycle flush can
  finish within the browser event callback. Decode defensively: reject
  malformed records, coordinates outside the grid's usable numeric range,
  and nonfinite or nonpositive zoom. Clamp valid zoom to the grid limits. Treat
  storage access errors as a cache miss on read or a missed checkpoint on
  write; do not spin on failure or use document-save error handling.

Saving only on gesture end misses wheel input, inertia, and animated jumps.
Saving every viewport update puts synchronous storage on the navigation path.
Debounce plus lifecycle flushes covers all of these without saving every
frame. Saving in canvas JSON would turn navigation into a document edit and
carry a personal view into transfers.

## Steps and verification

1. Add the browser read/write boundary and wire the Workspace debounce and
   lifecycle flushes. Test malformed data, unavailable storage, one write per
   burst, unchanged views, and a switch before the debounce expires. Check
   that a rejected switch leaves the current view alone.
2. Wire CanvasPage and CanvasView. Test separate views for two canvases, the
   default for an unseen canvas, and view preservation across rename, move,
   and same-ID editor replacement, including while a view save is pending.
   Verify viewport-only activity causes no document save or GitHub dirty marker.
3. Run focused Chrome tests, `flutter analyze`, and `make build`. In
   Chromium, verify reload after settling, then hide the tab before the
   debounce expires and return without repositioning. Check that a wheel pan
   or animated jump restores its final position after settling, and that the
   first visible frame uses the restored view.
