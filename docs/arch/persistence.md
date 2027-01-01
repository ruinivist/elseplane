# Persistence

## Library ownership

`LibraryController` owns the immutable published library, pending document
revisions, and one persistence queue. `LibraryStore` reads and writes snapshots
without a second mutable library. Workspace passes editor snapshots to the
library and flushes the outgoing file before replacing its editor. Structural
library operations use the same queue.

## Attachment storage

`AttachmentStore` keeps the bytes of one reference at a time and knows nothing
about canvases, folders or documents. The browser version uses the origin-private
file system. The desktop version uses the private `media/` directory, rejects
links along the path and replaces files by renaming a flushed, closed temporary
sibling. SQLite transactions do not include these files. The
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
close checkpoints the viewport and waits for the library queue. If a save
fails, keep the editor live and allow retry. On success end the editor
lifetime and close SQLite.

The native store uses one SQLite metadata row and one versioned JSON record
per canvas ID. Both stores use `LibraryStoreCodec` to validate snapshots and
calculate incremental writes. SQLite commits each write set in a transaction
and rejects unsupported or damaged databases instead of resetting them.
See [ADR 0013](../adr/0013-desktop-sqlite-persistence.md).

Both stores read only the current `CanvasDocument` version. One older canvas, or one
older committed copy, fails the whole load and leaves every record unchanged. Element
colors are saved as a preset name such as `"red"`, or as an ARGB number for an exact
color. Unknown names are rejected.

The browser store uses IndexedDB: one document record per canvas, separate
library metadata, and canvas-only autosaves that write only changed documents.
Library operations that change both records and metadata commit them in one
transaction. [ADR 0007](../adr/0007-store-canvases-individually-in-indexeddb.md)
records the decision, and the [browser canvas persistence specification](../specs/browser-canvas-persistence.md)
defines save and load behavior. Old `localStorage` libraries are not migrated.

Library metadata is at version 2. Other versions are not migrated: loading
reports an error and leaves the saved records unchanged.

### Canvas store

`CanvasStore` is a second way to read and save the same library. Its tests use it;
the app saves through `LibraryStore`. The rules live in `CanvasStore`, and its
web and native versions only supply transactions.

- Opening a canvas stores a new claim for it. A save compares its claim with the
  stored one in the transaction that writes, and writes nothing if they differ.
  The newest window therefore wins, and an old claim never becomes valid again.
- A file change reads the latest list, applies the change and writes the result in
  one transaction. Deleting or replacing a canvas removes the claims of other
  windows on it.
- `LibraryList` holds no canvas contents. One unreadable canvas, or one without its
  committed copy, fails only when that canvas is opened or read. An unreadable list
  fails every function and is never replaced.
- In the browser, claims are records in version 3 of the database. A commit that
  changes claims sends an empty `BroadcastChannel` message, after which other
  windows read their claim again. Session storage remembers the canvas that a
  window opened last. On Linux, claims end with the process.
- Lists use the version 2 metadata format. SQLite databases must have version 2.

### Saving rules

- Every queued write captures file identity, revision, and snapshot. Failed
  writes retain unsaved state; a late write cannot mark newer content saved.
- Failed loading must not silently overwrite unreadable saved data with an
  empty document.
- Workspace owns the open editor session and forwards document-change
  notifications to the library. File switching flushes completed edits before
  replacement without waiting for pending clipboard or upload work; failed
  flushes preserve the open editor for retry. Pending work has no persistence
  guarantee.
- Workspace checkpoints the active view through the same editor and library
  save path as other document values. ZIP exports and GitHub commits use that
  document snapshot. See the [viewport restoration specification](../specs/canvas-viewport-restoration.md).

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
The workspace save queue never waits for publication. The mirror shares
portable encoding with ZIP but processes one file at a time. A manual commit
pins the mirror through index and commit verification. The network push runs
outside the transfer interlock and is never required for application exit.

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

`LibraryController` owns additive import publication through the existing queue.
After complete validation and one collision confirmation outside the queue, it
stores available referenced attachments, stops on the first write failure, and
saves merged metadata once only after all of them are stored. If a name already
holds another file, the new one gets a name made from its contents, which the
imported canvases then use. A failure leaves the library and every stored file
unchanged and may leave unused new files.
Local extras and current selection remain. Import and export sizes, ZIP
integrity, path validation, skips, and UI behavior are specified in the accepted
transfer specification.

The local library snapshot stores the selected GitHub destination. Each canvas
can store one baseline with its account, repository, branch, canvas path and the
document exactly as GitHub has it. That document has its own record beside the
canvas document, so edits and renames do not rewrite it. Loading ignores the
hashes that older baselines hold, and a baseline without a document counts as
none. A missing baseline represents an uncommitted
canvas once a destination is selected. Portable transfers contain no GitHub
metadata.

GitHub compares the path and document content on every document change. Edits
share unchanged elements with the committed document, so this must stay a
direct value comparison without serialization or hashing. It reads no
attachments, because a reference never gets different bytes. GitHub import
publishes baselines with the merged library after attachment writes succeed. Commit records its captured version through the
library queue after the remote branch update is confirmed. A local save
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
