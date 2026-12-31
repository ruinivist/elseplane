# Persistence

## Library ownership

`LibraryController` owns the immutable published library, pending document
revisions, and one persistence queue. `LibraryStore` reads and writes snapshots
without a second mutable library. Workspace passes editor snapshots to the
library and flushes the outgoing file before replacing its editor. Structural
library operations use the same queue.

## Attachment storage

The native store resolves the same keys beneath the private `media/` directory.
It rejects links along the key path and replaces files by renaming a flushed,
closed temporary sibling. SQLite transactions do not include these files.

`AttachmentStore` owns bytes only. It validates complete root-relative keys and
does not inspect canvas, library, or editor state or rewrite document
references. The web implementation stores files under the browser's OPFS origin
root. The [file size limit](../specs/size-limits.md) applies to writes before directory creation and to reads
before buffering, with a second check of the actual read length. `read` fails
for a missing file; `readIfExists` returns `null` only for genuine absence.
Deletes affect only the exact file and tolerate absence. A write succeeds only
after its writer closes; failures propagate after a best-effort abort. See the
accepted [attachment path specification](../specs/attachment-paths.md) for path
validation and operation details.

Canvas-relative references remain unchanged. Owners derive a full storage key
from the canvas parent and relative reference, capture it before asynchronous
work, and use that key consistently for reads, writes, cleanup, and resource
identity. Root-level keys remain valid for root canvases. The accepted
[transfer specification](../specs/folder-based-canvas-transfers.md) defines
caller behavior and import publication; remaining integration and verification
are tracked in the [active plan](../plans/folder-based-canvas-transfers.md).

## Saving

Linux startup takes an exclusive file lock in the application support
directory before opening `library.sqlite3` and `media/`. Keep the lock until
process exit so attachment cleanup cannot overlap another writer. A normal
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
library and changed attachment keys. The publisher keeps per-file digests,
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
writes available referenced attachments to exact full keys, stops on the first
write failure, and saves merged metadata once only after all attachment writes
succeed. Failure can leave attachment bytes changed while the previously published
library remains unchanged; no rollback or multi-file atomicity is promised.
Local extras and current selection remain. Import and export sizes, ZIP
integrity, path validation, skips, and UI behavior are specified in the accepted
transfer specification.

The local library snapshot stores the selected GitHub destination. Each canvas
can store one baseline with its account, repository, branch, canvas path,
committed document, and hashes of the referenced attachment bytes present in
the transfer. The committed document has its own record beside the canvas
document, so edits and renames do not rewrite it. Baselines saved before this
held only a document hash. Loading replaces a hash that still matches with the
document; otherwise the canvas stays uncommitted until its next commit or
import. A missing baseline represents an uncommitted
canvas once a destination is selected. Portable transfers contain no GitHub
metadata.

GitHub compares the path and document content on every document change. Edits
share unchanged elements with the committed document, so this must stay a
direct value comparison without serialization or hashing. Attachments are read
once per baseline and again only when their bytes change. A new baseline or
changed bytes discard a comparison still in progress. GitHub import publishes baselines with the merged library after
attachment writes succeed. Commit records its captured version through the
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
Storage-key validation follows the accepted
[attachment path specification](../specs/attachment-paths.md).

Preserve path, byte-size, archive-entry, image-upload, and
attachment-reference validation. Import may overwrite referenced bytes at an
exact shared key as specified by ADR 0005; move and clipboard-copy operations
use their separate non-overwriting policy. Validate external structure and
attachment data at the boundary. User-facing transfer behavior is specified in
the [interaction model](../specs/interaction-model.md).
