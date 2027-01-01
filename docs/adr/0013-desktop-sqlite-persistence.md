# Use SQLite for desktop library persistence

Status: accepted for desktop; implementation pending

Date: 2026-12-20

[ADR 0018](0018-newest-window-saves-a-canvas.md) superseded the revision checks on
2027-01-01. Both platforms now share the rules for reading and saving in
`CanvasStore`, and supply only its transactions.

## Context

The [browser store](0007-store-canvases-individually-in-indexeddb.md) keeps
metadata separate from versioned canvas documents. Editing one canvas does
not rewrite the library. Structural changes can update several records in
one transaction. Desktop needs the same guarantees without IndexedDB or
the browser's Origin Private File System.

Users may eventually want to browse an exported copy in a file manager.
External edits to that copy must never determine what Elseplane loads.

## Decision

SQLite is the authoritative desktop store for library metadata and canvas
documents. Store each document as versioned JSON keyed by stable canvas ID.
Keep names, folder relationships, order and last selection in metadata.
Commit related metadata and document changes in one transaction. Do not
write a whole-library JSON file or maintain a parallel filesystem manifest.

Store attachment bytes in application-managed files using the existing
[attachment references](../specs/attachment-paths.md) as keys. Keep preferences separate.
The app selects implementations of `LibraryStore` and `AttachmentStore`.
The controller retains its save queue and revision checks. Web continues
to use IndexedDB and OPFS.

Local saves do not depend on GitHub or a mirror. If enabled in a future
release, a mirror publishes **one way**, from saved documents and attachment
files to a user-selected directory. Its layout matches the unpacked
[whole-library ZIP](../specs/folder-based-canvas-transfers.md), including
empty folders and parent-relative images. Never read changes back as edits
or use the mirror for startup recovery. A failed publication cannot undo
or invalidate a local save. Manual import remains a separate user action.

## Alternatives

- **Portable directory as the authoritative library:** convenient for browsing,
  but replacing one file atomically cannot commit a multi-canvas change.
  Elseplane would have to coordinate recovery across files and reconcile a
  separate search index. One-way publication does not require this.
- **One JSON snapshot:** simple to replace, but every autosave would serialize
  unrelated canvases, reversing the improvement in ADR 0007.

## Consequences

Desktop builds need a SQLite runtime. A complete backup needs both the
database and attachment files. Database rollback cannot undo image writes;
the [transfer failure rules](../specs/folder-based-canvas-transfers.md) still
apply. Use the portable export for interchange rather than copying a live
database.

SQLite can later update an FTS5 index in the same transaction as a document.
That requires extracting searchable text and verifying FTS5 availability.
Neither indexing nor mirroring is part of the [first Linux release](../specs/desktop-support.md).
