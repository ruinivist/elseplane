# Find in canvas

Status: accepted; implemented on web. The [canvas consistency plan](../plans/canvas-consistency.md) lists accepted rules that are not built yet.

## Scope

Find helps you return to a block when you remember its text but not its location. It searches the live, open canvas, including blocks outside the viewport or behind other objects. It does not search other canvases, images, links, PDF pages, arrows, or pen strokes.

## Behavior

### Open and dismiss

- Press Ctrl+F on Windows or Linux, or Cmd+F on macOS, to open a centered **Find in canvas** panel. When the shortcut opens Find, it does not also open browser Find. A held shortcut does not open a second panel.
- Use the Explorer's Glass or Solid surface, clear backdrop, and scale transition. The search field starts empty and focused. Keep the field visible and let the results scroll in short windows. The field and result rows have accessible names, and the current result and search status are exposed to assistive technology.
- Find works from a block editor. Opening finishes the current interaction using the canvas's normal edit completion rules, including applying a focused media URL draft. It does not wait for a save or cancel pending clipboard or image work. An already open menu or modal takes priority, and Find cannot open while canvas input is blocked.
- While Find is open, the panel owns input. Escape or clicking outside dismisses it without jumping or passing the event through. Use normal dialog focus and dismissal behavior; do not reopen the block editor. If the canvas changes, discard results from the old session.

### Match and rank

- Search Markdown source, code titles and source, shape labels, frame names, and PDF titles. Trim whitespace at the ends of the query, then match the remaining phrase literally and without regard to case. Keep internal whitespace and punctuation significant. Match within one field, not across a code title and its body.
- Search Markdown as written. For example, `ship today` does not match `ship **today**`. A literal link destination can match. Search returns blocks, not individual occurrences.
- Return one row per matching block. Show its type (**Markdown**, **Code**, **Shape**, **Frame**, or **PDF**), a short plain-text excerpt around its first match, and the code title when present. A frame or PDF row shows its name once, without an excerpt. Prefer the title match when both code fields match. Keep the original spelling in excerpts; do not render snippets as Markdown or executable content.
- Sort nearest first by distance between the block's center and the viewport center captured when Find opened, in canvas coordinates. Use the best layout bounds already known; do not render offscreen blocks to rank them. Break ties in document order, back to front. All matches remain reachable, including the farthest.
- The results reflect live edits, additions, removals, and undo or redo. Show a prompt for an empty query, **Preparing search…** if the index is not ready for the current document, and **No matches** only after a complete search returns nothing. While a new query is pending against a ready index, keep any previous rows visible but inactive. Do not present them as matches for the new query.
- Build and query the index off the UI thread so canvas input and typing stay responsive. If the search worker fails, show **Search unavailable** rather than running the search on the UI thread. The canvas remains usable.

### Choose and jump

- When results appear for a new query, highlight the first result. Up and Down move the highlight one row without wrapping and scroll it into view. When results update for the same query, retain the highlighted block if it still matches; otherwise highlight the first available row.
- Enter or a click on a result chooses the block and closes Find. Enter with no results does nothing. While an input method editor is composing text, it gets Enter, Escape, and navigation keys before the results do.
- Animate the viewport so the chosen block is centered at landing, **at exactly the current zoom**. Do not move the camera again if the block changes size later, for example when an image loads. With reduced motion, center without animation. Typing and highlighting do not move the viewport. After a jump begins, ordinary pan or zoom can interrupt it.
- A jump does not select, edit, or promote the target. Search leaves the canvas selection and tool intact. Aside from normal completion of an interaction already in progress, Find does not edit canvas content or create an undo step. A jump saves only the view, following [viewport restoration](canvas-viewport-restoration.md).
- If the chosen block is no longer present, no longer matches, or belongs to a replaced session, ignore the jump. Never jump to a different block that reuses the same ID.

## Acceptance criteria

- Search for the same phrase in a Markdown block, a code title and body, a shape label, a frame name, and a PDF title. See five typed rows, ordered by distance, with only one row for the code block.
- Open Find before the initial index is ready, type a phrase, and see complete results without retyping. After a paste, edit, removal, or restoration, the next results reflect the current document, not a previous canvas or revision.
- If the worker cannot start or stops responding with results because of a worker error, Find reports **Search unavailable**, never **No matches**. Dismiss Find and continue using the canvas.
- At an overview zoom, choose a matching offscreen block with Enter. The block lands at the viewport center, the zoom is unchanged, and canvas undo, selection, and stacking are untouched.
- Dismiss Find with Escape and with an outside click. Neither moves the camera or routes the event into the canvas.

## Non-goals

No library-wide search, fuzzy search, rendered-Markdown search, find-and-replace, match-in-editor highlighting, or automatic zoom. Find does not persist an index, keep query history, or send text off-device.
