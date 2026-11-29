# Canvas index implementation

Status: draft.

The [canvas index spec](../specs/canvas-index.md) defines behavior. Follow the accepted [interaction model](../specs/interaction-model.md), [editor lifecycles](../arch/editor-lifecycles.md), [UI ownership](../arch/ui.md), and [persistence](../arch/persistence.md) contracts.

## 1. Store and edit the index

- Add an immutable recursive `CanvasIndexNode` in `lib/canvas/document/` with an element ID, label, and children. Set `CanvasDocument.version` to `9`. Store the ordered root list as `index`, including `[]` for a canvas without entries. Omit a node’s `children` key for leaves. Keep a single strict v9 reader and regenerate the document codec.
- Carry the index through `CanvasDocument.copyWith`, equality, and hashing. Validate the tree when decoding: each node must have a nonblank trimmed label and refer to an existing Text, Code, or Shape element, and IDs must be unique across the tree. Keep document index validation separate from the element-only clipboard decoder.
- `EditorSession` is the only writer. Setting a label updates the existing node in place or appends a root node. Clearing a label and deleting elements use the same ordered prune-and-splice operation. Publish any element removals and index changes in the same snapshot, including the existing arrow detachment behavior.
- `EditorSession` uses the same move rules to check a proposed drop and to perform it. Recheck against the live tree at drop time. Bracket label changes and valid moves as standalone history operations. Queries, unchanged labels, and rejected drops must not finish an operation or clear redo. Keep the clipboard format unchanged.

## 2. Wire the label field and panel

- Put one reusable **Index** field in the active Text, Code, and Shape settings. Keep its draft local to the field and apply it synchronously to the original session and element lifetime, even if activation has already cleared. Use the same path for Enter, Escape, outside presses, and focus loss; repeat calls for the same draft are no-ops. Reuse existing edit completion before switching targets or saving, including the Explorer shortcut. Do not apply from `dispose()` or accept new input in outgoing settings. Keep native text editing and composition handling.
- Place `CanvasIndexPanel` at the bottom-left in `CanvasView` beside the existing viewport-control layout. Use `SurfaceIconButton`, `Surface`, and the existing scroll boundary. Keep panel and branch state local to the session. Read changes from the session and avoid rebuilding the tree for unrelated element edits when the index is unchanged. Use ordinary focusable controls, not Explorer’s modal focus handler.
- Extract the shared drag-row mechanics from Explorer’s `_DropRow` into `lib/ui/common/`: primary-button drag, drop zones, and hover feedback. Give the widget the row content and callbacks for allowed drop positions and accepted moves. Explorer keeps its file/folder policy and existing behavior; the index allows nesting under any row and delegates legality and edits to `EditorSession`. Keep the shared widget free of library and canvas imports. Do not share the tree model, popup, or focus system.

## 3. Share the camera jump

- In `CanvasView`, extract the camera movement and post-layout correction from [Find](../specs/find-in-canvas.md#choose-and-jump). Resolve the live element and current geometry at jump time. Preserve the session and element lifetime checks, reduced motion, unchanged scale, and interruption by pan or zoom.
- At jump start, record whether the target is auto-height Markdown that has not yet been laid out. Use a first-layout flag tied to the element lifetime; the grid’s reported size can still be the registered minimum, so it does not establish that layout happened. Start with Find’s existing bounds and, only for that unmeasured case, reuse Find’s post-frame check to recenter once if the measured center differs. Correct only if the jump reached its destination and is still current. Do not pre-render the block or add a height estimate.
- Keep Find’s dialog, query recheck, and interaction completion in the Find path. Index rows use the camera path directly without calling `endInteraction`. Keep pointer activation from stealing focus from an on-canvas editor. The **Index** field still applies a dirty draft on an outside press.

## 4. Convert the committed canvases once

1. **App first.** Convert the canvas in `assets/demo/canvas.elseplane.zip` with a one-off script outside the repository. Change `version` from `8` to `9` and add `index: []`. Preserve all other document data, paths, archive members, and attachment bytes. Update current-version test fixtures and keep v8 as a negative fixture. Validate the converted ZIP with the v9 import path and use the Demo button in a debug web build to check that the canvas and its image load.
2. Push the verified app change first. App `main` triggers deployment. Check the outgoing commit range and do not include unrelated local commits without approval. The app push does not wait for Notes.
3. **Notes afterward.** Clone `git@github.com:ruinivist/elseplane-notes.git` on `main` into a temporary directory using the configured SSH key. Inventory its tracked canvas documents and run the same one-off conversion. Validate v8 inputs before rewriting, leave valid v9 documents unchanged, and stop on malformed documents or unexpected versions. Compare converted documents with the originals apart from `version` and `index`. Verify that the v9 import sees every inventoried canvas with zero skips and that attachments are unchanged.
4. Commit and push the Notes conversion separately to `main` without force. A Notes failure can be retried without rolling back the app. Do not commit the script or copy private Notes content into the app repository or review artifacts; record counts and validation outcomes.

## Verification

- **Document and storage:** Round-trip empty and nested indexes, check index-only equality and saves, and reject malformed entries, bad references, duplicate IDs, and v8. Verify that one incompatible IndexedDB record reports load failure without changing the saved library. Check v9 ZIP and GitHub transfer paths.
- **Session and clipboard:** Cover label edits, before/inside/after moves, cycle and no-op rejection with redo intact, ordering independent of automatic stacking, batch descendant promotion, Undo/Redo, and unindexed paste after Copy or Cut.
- **Web interaction:** Check Enter, Escape, click-away, local text shortcuts, input method composition, and a save triggered by Explorer. Verify a direct Shape-to-Shape switch saves once to the original shape. Verify Explorer’s own drag-and-drop still works. Check panel focus, blocked input, wheel isolation, short viewports, and session reset. Verify Find and Index jumps at unchanged zoom, including rotated targets, reduced motion, interruption, and stale targets. Check that an unmeasured auto-height block can recenter once and an already-measured block does not recenter.
- Run the architecture and focused Flutter tests, including the affected Chrome widget tests with Chromium, then `flutter analyze` and `make build`. Record the browser checks and both repositories’ conversion and push results.
