# Store each attachment once, by its reference

Status: accepted; implemented

Date: 2027-01-01

## Context

Documents refer to a picture or PDF as `attachments/<uuid>.<ext>`. The name is
unique by itself. [ADR 0006](0006-path-aware-attachment-store.md) also made the
canvas's folder part of the storage key, so the same file had a different
identity in each folder. Moving, renaming and pasting had to copy files, the
open canvas had to know its folder, and Undo after a move could miss a picture.
Imports could also replace bytes that other canvases used.

## Decision

The reference in the document is the storage key. Folders appear only when an
exported tree, a GitHub tree or the folder mirror is read or written. The tree
format of [ADR 0005](0005-folder-based-canvas-transfers.md) stays the same.

- **A reference never gets different bytes.** `Attachments` is the only caller of
  the platform store's `write`, and writes to one reference run one at a time.
- **Name clashes keep both files.** An import that brings other bytes for a used
  name stores them under a name made from their SHA-256, shaped like any other
  UUID. Only the imported canvases that use the file get the new name. Importing
  twice gives the same result.
- **Nothing deletes attachments.** Undo, the clipboard and other canvases may
  still use them.
- **A GitHub baseline is the document exactly as GitHub has it.** A reference
  never gets different bytes, so the uncommitted-changes marker compares paths and
  documents, and reads no files. It therefore can't tell that a picture
  was missing when the canvas was committed and arrived later. After a name clash
  the canvas differs from GitHub and shows `*`.

## Alternatives

- **Keep the folder in the key:** every move and paste needs copies, conflict
  checks and a way to tell open canvases that bytes changed.
- **Stop an import on a name clash:** the person can't fix the clash in the app.
- **Number the new names:** each repeated import would add another copy.
- **Name every file by its full hash:** it would change the reference format, and
  only clashes need a name made from the contents.

## Consequences

Moving, renaming, duplicating and pasting copy no files. A failed import can
leave unused files but never changes one in use. Unused files take up space until
something removes them.

Files that were stored under a folder are not found and show as missing. There is
no migration.

## Supersedes

[ADR 0006](0006-path-aware-attachment-store.md), and the parts of
[ADR 0005](0005-folder-based-canvas-transfers.md) about storage keys, replacing
shared images on import, copying files for moves and pastes, and the clipboard's
`sourceDirectory`. Also the cleanup of unpublished attachments in
[ADR 0001](0001-cancel-unfinished-pastes.md).
