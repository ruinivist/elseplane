# Root-relative attachment paths

Status: accepted (storage foundation only)

Related accepted decision: [ADR 0006](../adr/0006-path-aware-attachment-store.md).
The accepted [document and media decision](../adr/0002-separate-documents-and-media.md),
[persistence contract](../arch/persistence.md), and
[interaction model](interaction-model.md) define caller and import behavior.
The accepted [folder-based transfer specification](folder-based-canvas-transfers.md)
defines import, export and name clashes. This
specification remains limited to the byte-store foundation.

For [PDF viewing](interaction-model.md#pdf-viewing), web and Linux accept
lowercase `.pdf` in both grammars below. The same
[file size limit](size-limits.md) applies. Only Media may use PDF references. Inline
Markdown images retain their image-only allowlist.

## Scope

This specification covers the paths that the byte-only `AttachmentStore` accepts
and how it keeps files in the browser's Origin Private File System (OPFS). Import
and export behavior is defined by the accepted
[folder-based transfer specification](folder-based-canvas-transfers.md).

Storage and validation live in
[`attachment_reference.dart`](../../lib/attachments/attachment_reference.dart),
[`attachment_store.dart`](../../lib/attachments/attachment_store.dart),
[`attachment_store_web.dart`](../../lib/attachments/attachment_store_web.dart),
and [`image_import.dart`](../../lib/attachments/image_import.dart).

The storage key grammar is:

```text
(<safe canvas-directory-segment>/)*attachments/<uuid-v4>.<png|jpg|gif|webp|pdf>
```

The prefix may be empty, so existing root keys such as
`attachments/123e4567-e89b-42d3-a456-426614174000.png` remain valid and keep
their current location. `School/attachments/123e4567-e89b-42d3-a456-426614174000.png`
and `Work/attachments/123e4567-e89b-42d3-a456-426614174000.png` are different
keys even though their leaf filenames match. Use lowercase version-4 UUIDs and lowercase extensions.

## Behavior

### Addressing and ownership

`AttachmentStore` remains a byte-storage boundary with the same operations:
`write(String path, Uint8List bytes)`, `read(String path)`,
`readIfExists(String path)`, and `delete(String path)`. It receives a complete
root-relative key. It does not know the active canvas, inspect library or editor
models, infer a containing directory, rewrite document JSON, or translate a key
to another filename. The key is not an operating-system absolute path or a URL.

Saved media continues to use its current canvas-relative reference, for
example `attachments/123e4567-e89b-42d3-a456-426614174000.png`. A root-level
canvas uses that same string as its storage key. Trees use the canvas folder as
well; see [callers](#callers).

### Reference recognition and resolution

`isCanvasAttachmentReference(value)` recognizes the existing relative
`attachments/<uuid-v4>.<png|jpg|gif|webp|pdf>` reference pattern, separately from
full storage-key validation. `validateAttachmentPath(rootRelativePath)`
validates a complete root-relative storage key against the grammar above.
`resolveAttachmentPath(canvasDirectory, reference)` is a pure operation: it
validates the reference and parent segments, joins them with `/`, then validates
the complete key. An empty parent leaves the reference unchanged; `School` plus
the example reference resolves to
`School/attachments/123e4567-e89b-42d3-a456-426614174000.png`. References from
canvases in the same parent resolve to the same key; different parents resolve
them to different keys. The Workspace/library owner supplies the parent from
the canvas file's path, not global active-canvas state.

Do not broaden relative-reference recognition in a way that changes URI
classification, Markdown discovery, or external media handling. Do not trim,
normalize, or URL-decode stored paths or rewrite external media sources as part
of storage resolution.

Directory spelling is literal, including spaces, Unicode spelling, and case.
OPFS key and library name identity are case-sensitive; exact duplicate sibling
names remain a library-owned rejection policy. Do not create basename fallbacks,
aliases, hashes, generated replacement names, or a persisted filename map.

### Validation and browser storage

Validate the entire key before any storage I/O. Reject empty or absolute paths,
leading or trailing separators, duplicate separators, empty, `.` or `..`
segments, backslashes, control characters including NUL, drive prefixes, and
URL-looking schemes or authorities. The final `attachments` directory and
existing UUID filename and format rules are required. Do not URL-decode: encoded
text is literal, not a traversal instruction. Harmless percent signs in
otherwise valid directory names need not be rejected. Never follow links or
allow traversal outside the OPFS origin root.

The web implementation traverses validated directory segments from
`navigator.storage.getDirectory()` and reaches the `attachments` directory and
file beneath that root. Writes create only the required parent directories.
Reads and deletes do not create directories. This uses OPFS.

Every operation validates the full key before touching OPFS. A malformed key
must fail before root lookup or directory creation. `read` reports a missing
file as an error. `readIfExists` returns `null` only for a genuine missing file;
invalid paths, permissions, corrupt storage, size violations, and other I/O
errors propagate. `delete` is idempotent for a missing file and removes only
the exact leaf. It never recursively deletes directories or tries a basename
fallback. Empty parent directories may remain.

The [file size limit](size-limits.md) applies at the byte-store boundary as well as image import validation: reject an oversized write before creating
directories, check file metadata before reading its bytes, and check the actual
read length afterward. Keep image decoding and format validation at the
existing consuming import or upload boundary; the byte store does not add an
image decoder.

A write replaces bytes at exactly the supplied key and succeeds only after the
browser writable closes. On write or close failure, abort the per-file writer
on a best-effort basis and propagate the original failure. Do not report an
empty successful read or successful write after failure. This defines no
store-wide transaction, crash rollback, or concurrent-writer guarantee.

### Callers

Callers store and read attachments through
[`Attachments`](../../lib/attachments/attachments.dart) with the document's
reference as the key, whatever folder the canvas is in. `Attachments` is the only
caller of the store's `write`, and a reference never gets different bytes. Only
[exported trees](folder-based-canvas-transfers.md), GitHub trees and the folder
mirror place a file under its canvas's folder.

## Acceptance criteria

- The same leaf filename under two canvas directories reads, writes, and deletes
  independently; a root-level existing key still reads at its original path.
- Storage round-trips bytes at the exact supplied filename without renaming,
  flattening, or persisting a mapping.
- `resolveAttachmentPath(canvasDirectory, reference)` returns the root key for
  an empty parent, the nested key for a nested parent, the same key for
  references from canvases in one parent, and different keys for the same
  reference in different parents.
- All four store operations reject each invalid path before any OPFS lookup or
  mutation. A write creates only required parents; read and delete create none.
- `read` rejects a missing file; `readIfExists` returns `null` only for a
  missing file and propagates other failures. Delete removes only its exact
  file and tolerates its absence.
- Oversized writes fail before directory creation. Reads check declared size
  before buffering and actual size afterward. A failed write propagates its
  error and is not reported as success.

## Non-goals

This specification does not change image formats or filenames, document schema,
portable relative references, or define import publication, library
case-conflict rules, canvas-move semantics, cross-folder clipboard semantics,
remote transfer behavior, or external media sources. It does not
introduce transactions, versioning, journals, pointer indirection, sync,
filename mappings, or a generic storage-provider framework.
