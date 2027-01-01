# GitHub shareable links

Status: draft

Related [ADR 0012](../adr/0012-github-raw-shareable-links.md) and [implementation plan](../plans/github-shareable-links.md).

## Scope

One link opens one canvas published in a public GitHub repository. Anyone can open it without signing in, edit a temporary copy in the normal editor, and download that copy as a ZIP.

Private or internal repository sharing, pinned links, folder sharing, saving a copy to the library, and backend changes are out of scope.

## Behavior

### Copy a link

- In the normal workspace, show **Copy link** in each canvas file’s Explorer context menu. Keep it visible but disabled when GitHub is disconnected, the selected repository cannot be verified as public, or the canvas has no confirmed published baseline for the selected account, repository, and default branch. Evaluate the file whose menu is open, not just the active canvas.
- Copy the URL using the selected default branch and the path from that canvas’s published baseline. Unpublished edits, including a rename or move, do not disable the action or change the copied URL. Copying does not publish anything or show a success pop-up.
- The same link picks up published changes at that branch and path, subject to GitHub caching. A rename or move does not retarget existing links.

### Open a link

- Use `/s/gh/<owner>/<repo>/<canvas-path>?branch=<branch>`, for example `https://elseplane.ruiny.de/s/gh/owner/repo/Guides/Demo.canvas.json?branch=main`. Require exactly one nonempty `branch` query value. Encode the branch as a query value (`chore/tab-ref` becomes `chore%2Ftab-ref`) and encode each canvas path segment separately. Decode once and preserve literal spelling, including spaces, Unicode, `#`, and `?`.
- Validate the browser-normalized URL using the existing GitHub name and branch rules and canvas transfer path rules. Reject a decoded separator within a canvas path segment. Fetch the exact resulting path, including when the browser has already resolved dot segments. If GitHub does not have that file, show **Not found**; do not search other paths.
- Handle shared routes before starting the local workspace, without interfering with the existing `?github=complete` callback. Fetch the document without credentials from `raw.githubusercontent.com` and validate it with the existing canvas decoder. Open the editor as soon as the document is ready; fetch its distinct referenced sibling images with at most eight requests in flight. The branch may advance between requests; [ADR 0012](../adr/0012-github-raw-shareable-links.md) records the trade-off.
- Use the normal editor and show the canvas name without a status label. The document, edits, and attachment bytes stay in memory. Do not load the local library, autosave, write to persistent attachment storage, or start GitHub sync for this session. Editing does not change the GitHub original. External media keeps normal editor behavior.
- Explorer shows only the temporary canvas, without a folder or saved canvases. Its footer has one action, **Open my library**, with the note **Temporary edits aren’t saved.** The action discards the temporary session, returns to `/`, and opens the normal workspace. Refreshing or leaving the shared page also discards edits. Do not create a folder or merge anything into the library.

### Download a ZIP

- Offer the usual current-canvas download, `canvas.elseplane.zip`, using the temporary snapshot at the time of export, including edits and newly added local images. Downloading does not save anything to the library.
- For images referenced by that snapshot, only a confirmed `404` counts as a missing remote image. Preserve its reference and omit its bytes. The export waits for images that are still downloading. If one fails, nothing is downloaded, Settings shows the error, and the canvas offers the manual retry.
- The canvas stays usable during an export, but a second export can't start until it ends. Leaving ends it without a message.

### Validation and failures

- Use bounded streaming reads: apply the [document, file and shared canvas limits](size-limits.md), counting concurrent reads. Apply the [download timeout](size-limits.md#timeouts) per request. Reject redirects and never send authorization or cookies to the raw host.
- For a failed document load, show a sanitized error, **Retry**, and **Open my library**. Distinguish not found, rate limits, invalid document or limit failures, and network or timeout errors.
- A missing image shows a placeholder. For other attachment failures, keep the editor usable, stop starting new attachment reads for that attempt, and offer one manual retry for all failed or unscheduled images. Retried images appear without reopening the canvas. Do not retry automatically.
- Cancel share requests on exit. Ignore late results from a canceled or replaced session. A late remote image must not overwrite an attachment added by the editor.

## Acceptance criteria

- A signed-out browser opens one editable canvas directly from a valid share link. Refresh resets it. Viewing, editing, exporting, and leaving do not add to or change the saved library.
- **Copy link** is disabled without a matching published baseline or a connected public repository. An unpublished rename still copies the old published path. Publishing new content at the same path keeps the URL unchanged.
- A ZIP contains the current edits and available referenced images. A genuine missing image does not block download. A pending one delays it, and a failed one stops it.
