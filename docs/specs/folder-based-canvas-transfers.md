# Folder-based canvas transfers

Status: accepted.

Related accepted decision and design: [ADR 0005](../adr/0005-folder-based-canvas-transfers.md)
and [architecture design](../arch/folder-based-canvas-transfers-design.md).

## PDF attachments

All local image transfer rules below also apply to referenced
[PDFs](interaction-model.md#pdf-viewing). This includes discovery, size limits, missing files, name
clashes, partial failures, folder moves, clipboard and GitHub checkpoints. Preserve PDF bytes without opening them during transfer. Keep
inline Markdown image discovery image-only. Include the title and reading
position in the document snapshot.

## Scope

Folder-based canvas transfers support manual import, export, and GitHub
checkpoints through one root-relative tree format. Local input is a standalone
`.canvas.json` file or ZIP; local exports use ZIP. GitHub repository imports and
checkpoints use the whole repository and the current canvas, respectively.

An export covers either the current canvas or the whole library. A ZIP or
repository import always treats its supplied root as the whole candidate tree;
it never treats a selected subtree as an import scope. A standalone
`.canvas.json` imports as a root canvas. GitHub imports cover the whole repository
and add recognized content to the local library.

## Acceptance criteria

- ZIP and GitHub transfers use one root-relative format and preserve canvas
  hierarchy and valid document content; a standalone `.canvas.json` imports at
  the root. Local imports retain attachment references unless a name already
  holds another file; external media URLs remain unchanged.
- Local ZIP exports retain the download names `canvas.elseplane.zip` and
  `library.elseplane.zip` for current-canvas and whole-library scope,
  respectively, and use the `application/zip` media type.
- Before import writes, validate all paths, entry kinds, exact duplicate paths,
  prefix collisions, local hierarchy conflicts, and [size limits](size-limits.md).
  Paths differing only by case remain distinct. Canvases and the attachments
  they use must pass bounded inflation, declared and actual size checks, and
  checksums. Source read, network, archive, path, and size failures reject the
  candidate before import writes.
- Skip an individual canvas with invalid UTF-8, JSON, or document schema only
  after its path, size, and archive integrity checks pass. Report its path and a
  sanitized reason. Never use a broad parse catch to hide source or size
  failures, and never load skipped document state.
- Check image paths and byte limits without decoding or sniffing image content.
  Store available bytes only for references in valid imported canvases. Unreferenced images and images referenced only by skipped
  canvases do not change local storage. Missing source bytes preserve the saved
  reference and never delete stored bytes.
- Local imports are additive. List all valid canvas-path collisions in one
  confirmation dialog with **Overwrite and import** and **Cancel**. Do not ask per canvas or ask
  separately about images. With no canvas collisions, proceed without a dialog.
  Cancel aborts all import writes. One `TransferImportResult` reports
  skipped canvases, whether metadata was saved, and an optional failure with
  stage, path, and sanitized reason. A write or metadata failure may leave
  unused new files and never changes a stored one.
- A local merge keeps unrelated local content. GitHub commits preserve unrelated
  repository content and publish the document and included images in one commit.
- Repository import and current-canvas checkpoint are separate user-triggered
  operations. Each reads its own fresh head and bounded tree from the selected
  branch. A checkpoint never reuses an import snapshot.
- GitHub App OAuth uses the existing mediator and expiring user access tokens;
  tokens remain in memory and authorization does not depend on a `repo` scope.
  Discovery lists repositories from accessible installations of this app. The
  installation screen controls the GitHub grant, while one searchable setup
  picker sets the single saved `GitHubDestination` for both Import and Commit.
  The installation ID is transient and is not part of saved library metadata.
  After reload, resolve the saved account/repository identity against current
  discovery before enabling transfers. Import and Commit display and use that
  saved choice; neither prompts for another repository or changes the selection.
  Import uses the selected branch and the whole repository. There is no
  separate import URL or destination.
- Selection verifies the account, repository identity, installation membership
  and default branch. Transfers use the branch saved at selection. When refresh
  or reload reveals a changed default branch, require explicit reselection.
  Reject a repository with no default-branch commit. Confirm emptiness with a
  bounded branch query rather than repository size. The user-facing error is: "This
  repository is empty. Add a README on GitHub, then refresh." Empty repositories
  cannot be imported or committed, and no files, branches, or commits are created
  to initialize them.
- A checkpoint rejects tree/object and path-prefix collisions from that fresh
  tree before blob uploads or branch updates. Existing regular output blobs are
  overwritten without content comparison, including shared image paths.
- Missing source images leave references unchanged and existing destination
  bytes intact. Corrupt image bytes are accepted within the byte limits;
  rendering contains decode failures and shows
  a missing or broken image state rather than crashing.
- Transfers remain manual, bounded, and free of credentials or synchronization
  metadata in portable transfers.
- Moving, renaming and duplicating canvases or folders, and pasting into another
  folder, copy no attachments. The reference is the storage key.

## Behavior

### Transfer format

The format is a directory tree whose paths are relative to one explicit root.
Each canvas is a pretty-printed, versioned `CanvasDocument` JSON file named
`<full canvas name>.canvas.json`. The file contains the document JSON directly,
not a wrapper. Its local attachment references stay relative to its parent and point
to sibling files under `attachments/<uuid>.<ext>`.

Keep the existing lowercase version-4 UUID filename and `.png`, `.jpg`, `.gif`,
`.webp`, or `.pdf` extension rules from the accepted
[attachment reference specification](attachment-paths.md). A full transfer path is
that relative reference joined to the canvas's parent path.

```text
Sketch.canvas.json
attachments/59a...-....png
Projects/Map.canvas.json
Projects/attachments/59a...-....png
Projects/Empty folder/                 # retained by ZIP transfers
```

Different parent directories may contain an image with the same UUID path; those
are distinct tree files. A transfer tree contains the full relative paths, not only
basenames. A ZIP is a thin wrapper around this tree. Unzip it once and discover
all `.canvas.json` files recursively. Do not inspect nested ZIP files or strip a
top-level directory as a guessed wrapper.

Library names and transfer paths compare literally and case-sensitively:
`School/Map.canvas.json` and `school/Map.canvas.json` are distinct paths, while
an exact duplicate path is invalid. ZIP preserves the entry spellings, but
extracting it onto a case-insensitive filesystem may fail or collapse
case-distinct paths; this specification defines no alternate export naming mechanism.

The tree preserves empty directories in ZIP transfers. Git trees do not
represent empty directories, so GitHub transfers omit them and do not add marker
files. Portable transfers contain no local file IDs, GitHub destination, access
token, baseline, or pending-write state.

The app stores attachments by reference alone, so folders appear only in trees.
Two folders of a tree can hold different files under one name; import keeps both
and renames one, as described [below](#import-and-local-merge). Missing source
bytes do not delete or replace stored bytes. External media URLs remain untouched.

### Export

Local exports are ZIP archives of the transfer tree. Current-canvas export
downloads as `canvas.elseplane.zip`; whole-library export downloads as
`library.elseplane.zip`. Both use the `application/zip` media type.

- Current-canvas export includes that canvas, its ancestor directories, and
  available image bytes referenced by the document. It does not include sibling
  canvases. Paths remain relative to the full export root.
- Whole-library export includes the full folder hierarchy, every canvas, and
  available referenced image bytes. It retains empty folders. All paths are
  relative to one root even when only one canvas was selected for export.
- Write each canvas as direct `CanvasDocument` JSON. Include each available
  referenced image once per source tree path, with unchanged bytes, without
  image decoding or format sniffing. External media URLs remain untouched.
- If a referenced image is absent, omit its bytes and retain the reference. A
  storage I/O failure is an export failure; it is not treated as a missing file.
  Copy corrupt but available bytes unchanged. Reject unsafe paths and the full
  output when validating it fails, before writing an archive or destination.

### Import and local merge

An import discovers every supported canvas file under the supplied root. A
standalone `.canvas.json` is a root canvas. ZIP and repository inputs are
full-root inputs, not selected-subtree imports. Unrelated regular files are
ignored; unsafe paths and unsupported file kinds such as links or submodules
fail validation. Use ZIP entry paths from the central directory and interpret
them literally after one unzip.

For each supported canvas path, remove exactly one final `.canvas.json` suffix
to get its full library name and parent path. Keep spaces and Unicode spelling;
do not URL-decode or silently sanitize names. Validate all entries, full paths,
exact duplicate paths, path-prefix conflicts, local hierarchy conflicts,
and size limits before asking for confirmation or writing. Every ZIP entry a
canvas uses must also pass bounded inflation and checksum checks. Validate every recognized
image's path and size, but do not decode its bytes. Missing referenced images
are allowed: preserve the reference, use the stored file if there is one,
and otherwise show a missing image.

Decode every supported canvas before writes. Invalid UTF-8, JSON, or document
schema skips only that canvas and adds a `TransferIssue` with its path and a
sanitized reason to `TransferImport.skippedCanvases`. Do not overwrite a local
canvas for a skipped source document. Keep read, network, size, path, and archive
integrity failures outside the document-parser catch: those fail preparation and
cause zero import writes. Unknown document schema versions are skipped.

Only bytes referenced by valid imported documents are eligible for local writes.
Never read other attachments or unrelated regular files. Validate only their
entry paths and kinds, and the declared sizes of attachments. Reserve literal case-sensitive `attachments` and
`.git` folder segments: they cannot become explorer folders. Exclude `.git`
metadata from discovery without treating ordinary Git metadata as an error.

The library import is an additive union:

- Keep local files and folders absent from the candidate. Reuse matching parent
  folders and create new folders and canvases with new local UUIDs. Preserve
  local-only library settings such as the saved GitHub destination; portable
  transfers do not supply those settings or local IDs.
- Compare full paths case-sensitively, matching only exact spelling. List all
  valid same-path canvas collisions in one dialog. Its buttons are **Overwrite
  and import** and **Cancel**. There is no per-canvas question, selective skip, or separate
  image prompt. With no canvas collisions, continue without a dialog. Confirmed
  overwrites replace documents while retaining their file IDs; Cancel aborts
  the entire import with zero writes.
- A file-versus-folder or path-prefix conflict is structural. Stop and report
  its path before overwrite confirmation or writes; do not rename, move, or
  otherwise repair either side automatically.
- Ask for the single overwrite confirmation before any write. Cancel aborts with zero
  import writes. Saves of edits made before the import are not rolled back.
- Merge into the library as it is when the import is saved, so files that were added,
  renamed or moved since the confirmation are kept. Replace only confirmed canvases.
  If another canvas is in the way by then, or a confirmed one has newer work from
  another window, save no metadata and say **Library changed during import**. This is a publication failure, and files already stored remain.
- Store available referenced files in path order before saving metadata. A stored
  reference never gets different bytes. If a name already holds another file,
  store the new one under a name made from its contents, and use that name in the
  imported canvases that refer to it. Equal bytes reuse the stored file, so
  importing the same tree twice gives the same result. A GitHub baseline keeps
  the document as GitHub has it, so a canvas with a new name shows as uncommitted.
- Stop at the first failed write and do not save metadata. If all files are
  stored, save merged metadata once. A failure leaves the library unchanged and
  may leave unused new files. Files that canvases already use never change.
- `TransferImportResult` has `skippedCanvases`, `metadataSaved`, and optional
  `failure`. A failure has a sanitized `reason`, an optional `path`, and a stage
  of preparation, image write, or publication. Publication failures cover a
  canvas that would be replaced without confirmation, or a metadata-save failure.
  The coordinator reports expected preparation errors the same way; it does not turn programmer defects into input
  failures. On cancel, do not apply the merge; keep skipped-canvas issues, with no
  writes, no metadata save, and no failure. Show imported-canvas summaries only
  when `metadataSaved` is true. No automatic retry or rollback is promised.
- Keep the current file ID and do not select an imported canvas. Overwriting the
  current canvas reinitializes only its editor session after the successful
  metadata save, resetting its history and tools. Do not delete old attachments
  or retained history data.
- In the browser, [another window](browser-canvas-persistence.md#several-windows) that
  has a replaced canvas open loads the new content, or keeps its unsaved work in a
  copy. An import that finishes in a window that lost its canvas is kept, and does not
  take that canvas back.
- Each stored attachment is announced, so an image or PDF that was missing on the
  open canvas loads. Keep an unchanged editor and its history.

### Moves and clipboard paste

Attachments are stored by reference, without the canvas folder. Moving or
renaming a canvas or folder therefore changes only the hierarchy. Undo after a
move and a paste that finishes after one still find their files. Export puts the
files beside the canvas's current path.

Pasting into another folder shares the stored files. The internal clipboard JSON
does not embed image bytes, and it is not cross-device clipboard support. Keep
selected-element geometry, generated IDs, undo behavior, and Cut's
delete-after-successful-clipboard-write rule unchanged.

### GitHub checkpoints

GitHub is a manual checkpoint transport, not a linked library. Repository import
and checkpoint are mutually exclusive operations started by separate user
actions. Both display and use the saved `GitHubDestination`; neither prompts for
or changes the repository selection. One searchable setup picker saves an
explicit choice for both actions. Search only filters the current list of
repositories discovered from accessible installations of the configured GitHub
App. GitHub's installation screen controls the grant; the app picker does not
change it. Import uses the selected branch and the whole repository; it
does not accept a separate URL or independently selected destination. Importing
reads one bounded recursive tree at the captured head of the saved branch. It fetches raw bytes for supported files directly from GitHub, with up
to eight reads in flight and one request per distinct blob ID per attempt.
It imports the original canvas and recognized image paths through the shared
source and codec, and applies the same additive local merge above.
Repository deletions never delete local files. Existing non-format files such as
`README` and `.gitignore` are ignored. Import never triggers a checkpoint.

The mediator's existing OAuth flow supplies expiring GitHub App user access
tokens. Access tokens and installation IDs stay in memory; the persisted
destination contains no installation ID. A reload resolves the saved account and
repository against fresh discovery before enabling transfers. No `repo`-scope
gate is used. Restore verifies the account once and uses the same token for
discovery. Concurrent requests share the token fetch and `GET /user` verification.
Reuse the verified token in memory until 60 seconds before expiry. With missing
`expires_in` or 60 seconds or less remaining, use it only for that operation.
Logout and HTTP 401 from either service invalidate it.

An open tab uses the saved destination and current discovery results. Check a
fresh token's account against the destination before accessing the branch.
Transfers do not repeat installation pagination or fetch repository metadata.
GitHub enforces access on each request. Revoked access may fail during transfer.
If the default changes and the saved branch still exists, transfers continue on
that branch until refresh or reload detects the change.

GitHub import reads only the latest head of the saved branch. Importing an earlier
commit or choosing a historical revision is not supported. Import uses the same
local merge operation; it is not a separate replacement mode.

Each transfer reads the branch ref, then requests
`GET /git/trees/{commitSha}?recursive=1` using that exact head. The response
supplies the root tree SHA without a separate commit lookup. Reject truncated
trees and duplicate paths.

For a checkpoint, encode the captured current canvas and publish it with all
included image bytes in one commit. The document path mirrors its full local
parent path and name with `.canvas.json`. Image paths are relative to that
document's parent. Before
uploading blobs, validate the proposed paths against the freshly captured tree:

- An output file may overwrite an existing regular blob without comparing its
  contents. This includes shared image paths, so another remote canvas that
  references a shared path sees the new bytes.
- Reject an output path occupied by a tree, symlink, submodule, or other
  unsupported Git object. Also reject any required directory ancestor occupied
  by a non-directory. Report the conflicting path; do not repair it or show a
  repair flow.
- These structural checks prevent replacing a directory or reserved
  `attachments` file/tree and dropping unrelated files. A structural failure
  happens before blob uploads and never updates the branch. It is not a content
  comparison or conflict-resolution policy.

Reuse matching regular blob SHAs anywhere in the captured tree. Send new UTF-8
`.canvas.json` files as inline `content` in `POST /git/trees`. Upload binary
attachments and invalid UTF-8 as blobs once per distinct byte sequence.
Use the returned root tree SHA as `base_tree`, create one commit parented by
the captured head, and update only the selected branch with force disabled.
Unrelated repository files remain in the tree.
Renaming or moving a local canvas publishes the new path and leaves the old
remote path in place; no delete or cleanup is performed. Local image
writes do not weaken GitHub's one-commit branch update or add local rollback,
remote cleanup, or retry behavior.

The [GitHub sync UX](github-sync-ux.md) records local per-canvas baselines after
confirmed commits and successful imports. These baselines describe transferred
versions and do not affect remote overwrite or conflict rules. A branch race
may reject the commit. An uncertain update leaves the baseline intact and
offers a link to check GitHub. An explicit later submission may create a duplicate
commit. Remote writes are never retried automatically.

Keep the existing GitHub account and repository identity checks, in-memory
session credentials, cookie-enabled mediator separation, sanitized errors,
and finite response and time budgets. Rate limiting stops the active
operation and advises when to retry, without automatic retries or a shared
client cooldown. Portable data never contains credentials.

### Validation and failure boundaries

- Reject absolute paths, empty, `.` or `..` segments, backslashes, control
  characters, exact duplicate paths, file/directory prefix
  conflicts, symbolic links, and unsupported Git objects.
- Preserve names literally and case-sensitively. A structural collision between
  a serialized canvas path and another file or folder fails with its path; do
  not rename either side. Literal folder segments `attachments` and `.git` are
  reserved: reject them when creating, renaming, or moving a library folder and
  in an input tree when applicable. A real library folder with either name
  makes export fail with its path. Exclude `.git` metadata from input discovery;
  ordinary Git metadata is not an error and neither reserved folder becomes an
  explorer folder. Case variants such as `Attachments` remain valid. A canvas
  title may be `attachments` or `.git` when its serialized file path does not
  collide.
- Validate document JSON with the existing `CanvasDocument` decoder. Skip
  malformed or unsupported-schema canvas documents with a path and sanitized
  reason; never construct invalid document state. Validate image paths, archive
  integrity, and byte sizes, but do not decode images as a transfer prerequisite.
  Preserve unresolved image references; do not create a missing-node document
  type. Image upload validation outside transfers is unchanged.
- Apply the [file size limit](size-limits.md) and the 100 MiB GitHub blob limit.
  Do not limit the total size of a transfer. Check declared sizes before
  allocation and actual sizes after reads. Keep existing bounded GitHub
  JSON/tree responses and the [request timeouts](size-limits.md#timeouts). ZIP import
  [unpacks one file at a time](size-limits.md#memory). Other transfers hold their
  files in memory.
- Unsafe paths, unsupported entry kinds, exact duplicate paths,
  local structural conflicts, bad archive integrity, source read or network
  errors, and oversized files reject preparation before confirmation or import
  writes. Invalid document bytes or schema skip only their canvas after those
  checks. Corrupt image content is not decoded or rejected. Image writes and
  metadata saves can fail after some new files are stored. Those files stay
  unused, and files already stored never change.

## Non-goals

There is no background sync, remote deletion propagation, nested-archive
traversal, arbitrary URL download, legacy canvas format import, automatic remote
attachment collision remapping, or portable GitHub metadata. Local imports do
not remove files they stored before a failure.
