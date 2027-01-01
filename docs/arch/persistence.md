# Persistence

## Library ownership

`LibraryController` holds the one document that may be unsaved: the open canvas.
It also keeps the file list as this window last read it. Everything else is read
from `CanvasStore` when it is needed, so the file list never carries canvas
contents. Workspace passes each new document to the controller, and the controller
saves the open canvas before it opens another one or runs a file action.

## Attachment storage

`AttachmentStore` keeps the bytes of one reference at a time and knows nothing
about canvases, folders or documents. The browser version uses the origin-private
file system. The desktop version uses the private `media/` directory, rejects
links along the path and replaces files by renaming a flushed, closed temporary
sibling. SQLite transactions do not include these files. A shared canvas uses
[`GitHubShareAttachments`](../../lib/sync/github/github_share_attachments.dart), which downloads a
file the first time it is read and keeps it in memory until the page closes. The
[attachment reference specification](../specs/attachment-paths.md) defines
validation, size checks and failures.

`Attachments` stores and reads files by the document's reference,
`attachments/<uuid>.<ext>`, and is the only caller of `AttachmentStore`. A
reference never gets different bytes. The canvas's folder plays no part, so moving,
renaming or duplicating canvases and folders copies nothing. Folders appear only
in an exported tree, a GitHub tree or the folder mirror, where each canvas's files
sit in an `attachments` folder beside it. The
[transfer specification](../specs/folder-based-canvas-transfers.md) defines how
import handles two files with one name, and
[ADR 0017](../adr/0017-store-attachments-by-reference.md) records the decision.

## Saving

Linux startup takes an exclusive file lock in the application support
directory before opening `library.sqlite3` and `media/`. Keep the lock until
process exit so attachment writes cannot overlap another writer. A normal
close checkpoints the viewport and saves the open canvas. If a save fails, keep
the editor live and allow retry. On success end the editor lifetime and close
SQLite, which waits for running transactions.

### Canvas store

`CanvasStore` holds the rules for reading and saving. Its web and native versions
only supply transactions, and every function of the store is one of them.
[ADR 0018](../adr/0018-newest-window-saves-a-canvas.md) records why claims decide who
may save.

- Opening a canvas stores a new claim for it. A save compares its claim with the
  stored one in the transaction that writes, and writes nothing if they differ.
  The newest window therefore wins, and an old claim never becomes valid again.
- A file change reads the latest list, applies the change and writes the result in
  one transaction. Deleting or replacing a canvas removes every claim on it. A
  window that replaces its own canvas opens it again in the same change.
- Each canvas has one record for its document and, with a GitHub baseline, one for
  the document as GitHub has it. An edit writes only its own document, and a file
  action only the list and the contents it changes.
- One unreadable canvas fails only when that canvas is opened or read, so an export
  of the whole library and the mirror fail too. If it is the one to open at the start,
  another readable canvas opens, or a new empty one beside them, and a warning names
  it. It can be deleted or replaced. An unreadable list fails every function and is
  never replaced.
- Chromium keeps large values in files of their own. If one is lost, every transaction
  that reads it fails as a whole. So the document as GitHub has it is read in a
  transaction of its own, and a failed read of all canvases is repeated one by one.
- In the browser, records are in IndexedDB. Claims are records in version 3 of the
  database. A commit that changes claims sends an empty `BroadcastChannel` message,
  after which other windows [look again](#several-windows). Session storage
  remembers the canvas that a window opened last.
- On Linux, records are in SQLite and claims end with the process. An unsupported
  or damaged database is refused instead of reset. See
  [ADR 0013](../adr/0013-desktop-sqlite-persistence.md).

The list is at version 2 and SQLite databases at version 2. Other versions are not
migrated: loading reports an error and leaves the records unchanged. The same holds
for a canvas that does not have the current `CanvasDocument` version. Element colors
are saved as a preset name such as `"red"`, or as an ARGB number for an exact color.
Unknown names are rejected. Old `localStorage` libraries are not migrated.

### Saving rules

- The open canvas is saved 0.3 seconds after the last edit, when the page is hidden,
  before every file action and on close. A save ends only when nothing is unsaved,
  including edits made while it ran.
- A failed save keeps the document and tries again after 5 seconds, or earlier when
  there is a new edit.
- Saves, file actions, opening a canvas and looking again run one at a time. They are
  the only thing that orders transfers: files, import and export work during a commit.
- A link field passes its text on only when it ends. Closing, signing in, importing,
  exporting, committing and losing the canvas end it first. An autosave leaves it open.
- Exports and commits take the open canvas as it is, so they work while saving fails.
- Closing on Linux is refused with a message while an import or export is stored, or while
  Git stages and commits files. It does not wait for a push.
- A file action that fails changes nothing. Opening another canvas keeps the current
  one if either step fails.
- The first canvas is stored with the first edit or file action. Moving around it
  before that stores nothing, but its view is kept and stored with it.
- Failed loading never overwrites unreadable saved data with an empty document.
- Workspace owns the open editor session and forwards document-change notifications
  to the library. It replaces the session only when the library holds another
  document than the editor, so Undo and the selection survive every other file
  action. Nothing waits for pending clipboard or upload work, which has no
  persistence guarantee.
- Workspace checkpoints the active view through the same editor and library
  save path as other document values. ZIP exports and GitHub commits use that
  document. See the [viewport restoration specification](../specs/canvas-viewport-restoration.md).

### Several windows

Only the claim in storage decides which window has a canvas. A message from another
window, focus, a return from the browser's back/forward cache and opening the file
picker only tell `LibraryController` to look again, and any of them may be missing.
Looking reads the file list and the claim, never a canvas that did not change. On
Linux only the picker and imports look.

- **The list changed:** the title, picker and GitHub state follow. The document as
  GitHub has it is read again only when its baseline changed.
- **The canvas is lost with unsaved work:** the open field ends first. The work then
  becomes a new canvas beside the original, named “Plan copy”, or at the top level if
  the folder is gone. It is stored like a first canvas and has its own Undo. A
  notification names it. A moved view alone is not unsaved work.
- **The canvas is lost with everything saved:** the controller's state becomes `taken`
  or `deleted`, and Workspace covers the canvas. A covered window ignores edits, saves
  nothing and cannot commit to GitHub.
- **The canvas is free again,** because the other window moved on or replaced it with an
  import: this window opens it again, unless another one is faster. It says so if the
  content was replaced.

Opening a covered canvas again keeps the editor and its Undo if the stored content is
what the editor shows. File actions check the latest list, and the picker shows why one
was refused. Deleting a folder is refused if it holds something that was not in the list
when the person confirmed. An import that finishes in a covered window is kept, but does
not take its canvas back. An import asks again if another window saved newer work in a
canvas that it would replace, and a commit stops if the canvas changed while its dialog was open.

Known limits:

- Closing the other window does not uncover this one.
- Messages announce only changes of claims. A rename or a GitHub commit in another
  window shows at the next look.
- A repeated commit to the same branch and path does not change the list, so the other
  window shows the canvas as changed until it opens it again.

### View position

For [PDF viewing](../specs/interaction-model.md#pdf-viewing), update the
reading position as the user scrolls. The existing autosave delay groups
these changes. A file switch or export captures the latest position even
while scrolling. Reading creates no history entries. PDF bytes stay in the
attachment store.

## Linux publishing

The optional [mirror](../specs/native-git-publishing.md) observes the durable
library and looks again when a missing attachment is added. The publisher keeps
per-file digests,
interrupted writes and pending push information in private `publishing.json`.
Saving never waits for publication. The mirror shares
portable encoding with ZIP but processes one file at a time. A manual commit
pins the mirror through index and commit verification. The app waits for it before it
closes, but never for the network push.

## Folder-based transfers

The accepted [transfer specification](../specs/folder-based-canvas-transfers.md)
and [ADR 0005](../adr/0005-folder-based-canvas-transfers.md) define local and
GitHub transfer formats, validation, and failure behavior. Portable trees contain
direct versioned `CanvasDocument` JSON and referenced attachment bytes at
canvas-parent-relative paths; document references stay relative and media bytes
remain separate. ZIP is a container, not a document format. Base64 JSON canvas
transfers remain unsupported. Remote media persists only its source URL and
geometry; provider metadata and thumbnails remain runtime-only. See the accepted
[media link cards decision](../adr/0003-media-link-cards-without-embeds.md).

`applyImport` merges imports into the library through `LibraryController.change`. After
all checks and the confirmation, it stores available referenced attachments, stops on
the first write failure, and only then writes the merged list and canvases in one
change. That change runs `planImport` again on the latest list and refuses to replace a canvas
that was not confirmed. If a name already
holds another file, the new one gets a name made from its contents, which the
imported canvases then use. A failure leaves the library and every stored file
unchanged and may leave unused new files.
Local extras and current selection remain. Import and export sizes, ZIP
integrity, path validation, skips, and UI behavior are specified in the accepted
transfer specification.

The library stores the selected GitHub destination. Each canvas
can store one baseline with its account, repository, branch, canvas path and the
document exactly as GitHub has it. That document has its own record beside the
canvas document, so edits and renames do not rewrite it. Loading ignores the
hashes that older baselines hold, and a canvas whose baseline has no readable
document counts as changed. A missing baseline represents an uncommitted
canvas once a destination is selected. Portable transfers contain no GitHub
metadata.

GitHub compares the path and document content on every document change. Edits
share unchanged elements with the committed document, so this must stay a
direct value comparison without serialization or hashing. It reads no
attachments, because a reference never gets different bytes. GitHub import
publishes baselines with the merged library after attachment writes succeed. Commit records its captured version after the remote branch update is confirmed. A local save
failure leaves the previous baseline and reports the remote success and local
failure together. An uncertain remote update leaves the baseline intact.
Installation discovery and credentials stay in memory. Every transfer
revalidates its destination and the current default branch.

Media source strings are raw user content, not a transfer validation boundary.
Clipboard, project, and library decoding preserve them without URL
normalization or source rejection. At runtime, the editor resolves a trimmed
copy for loading or opening, defaulting bare addresses and protocol-relative
addresses to HTTPS; unsupported or unusable sources remain unresolved and are
never requested or opened. Canvas-relative attachment-reference discovery and
upload image validation remain unchanged; transfer archive validation and
publication follow the accepted transfer specification.

Preserve path, byte-size, archive-entry, image-upload, and
attachment-reference validation. Validate external structure and
attachment data at the boundary. User-facing transfer behavior is specified in
the [interaction model](../specs/interaction-model.md).
