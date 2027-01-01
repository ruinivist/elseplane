# Attachment references

Status: accepted

Related accepted decision: [ADR 0017](../adr/0017-store-attachments-by-reference.md).

## Scope

This specification covers the references that documents use for local pictures and
PDFs, and how the platform stores keep their bytes. The
[folder-based transfer specification](folder-based-canvas-transfers.md) covers
exported trees, imports and name clashes.

## References

```text
attachments/<uuid-v4>.<png|jpg|gif|webp|pdf>
```

UUIDs and extensions are lowercase. The reference is also the storage key,
whatever folder a canvas is in. Only Media may use PDF references. Inline Markdown
images accept pictures only.

Match the whole reference literally. Do not trim, normalize or URL-decode it, and
do not change external media sources.

## Behavior

### `Attachments`

The app stores and reads files through
[`Attachments`](../../lib/attachments/attachments.dart), the only caller of the
platform stores.

- A reference never gets different bytes. Writes to one reference run one at a time,
  also when several browser windows store it.
- Storing equal bytes again writes nothing.
- Storing other bytes under a used reference gives them a new one made from their
  contents. The caller uses the returned reference.
- An empty file counts as missing, because a failed browser write can leave one.
- Each stored file is announced, so a picture or PDF that was missing loads.
- Nothing deletes files.

### Platform stores

[`AttachmentStore`](../../lib/attachments/attachment_store.dart) writes the bytes
of one reference, or reads them if they exist. It knows nothing about canvases,
folders or documents, and does not decode images.

- Both operations reject anything but a reference before touching storage.
- Reading returns `null` only for a missing file. Permission, size and other
  errors propagate. Reading creates no folders.
- The [file size limit](size-limits.md) applies before a write creates anything,
  before a read loads the file, and again to the bytes read.
- A write succeeds only after its file closes. A failure propagates after a
  best-effort cleanup.
- The browser keeps files in an `attachments` folder of its private file system.
- Desktop keeps them in `media/attachments/`. It rejects links along the path, and
  writes a temporary file that then replaces the destination.

These are rules for one file. There is no transaction across files.

### Trees

In an exported tree, a GitHub tree or the folder mirror, a file sits below the
folder of its canvas. A picture of a canvas in `School` is at
`School/attachments/<uuid>.png`. `transferImagePaths` in
[`canvas_transfer.dart`](../../lib/project/canvas_transfer.dart) builds these
paths, and [`portable_paths.dart`](../../lib/project/portable_paths.dart) checks
them.

## Acceptance criteria

- Pictures and PDFs read back unchanged after a restart.
- A reference with a folder, an unsafe path or an unknown file type is rejected
  before any storage access.
- Two different files with one name are both kept.
- Moving or renaming a canvas or folder writes no attachments.
- A failed or oversized write is never reported as stored.
