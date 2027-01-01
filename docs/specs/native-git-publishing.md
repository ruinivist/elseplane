# Desktop folder mirror and Git publishing

Status: implemented on Linux. macOS and Windows remain targets, not enabled.
See [ADR 0014](../adr/0014-native-git-publishing.md).

## Behavior

### Choose a destination

In **Settings → Sync**, offer **Off** (default), **Folder** and **Git
repository**. Configure one destination for the whole local library.
Publishing controls live here only. Do not add a canvas-title marker or
hover action.

| Choice | Select | Result |
| --- | --- | --- |
| Folder | Existing local directory | Mirror to `<directory>/Elseplane/`. No Git checks. |
| Git repository | Root of an existing non-bare working tree | Mirror to `<repository>/Elseplane/` and enable manual publishing. |

Show the resolved output path and explain that **all canvases and referenced
local attachments** (images and [PDFs](interaction-model.md#pdf-viewing)) will be copied there, including future additions. Confirm
before writing. For Git, show the current branch, remote name and target
branch. Explain that Git may run repository hooks and use system credentials.
Never display embedded credentials. Canceling setup leaves the previous
configuration and both directories unchanged.

Require an absent or empty `Elseplane/` on first use. Never adopt a populated
tree without its saved ownership records. Reject a destination overlapping
private app data, another active output or Git metadata. Do not initialize,
clone or change repository configuration. Require an attached branch with
a single unambiguous remote upstream for Git setup. Report other setups
as unsupported rather than guessing where to push. Explain missing prerequisites
and offer plain folder publishing instead.

Remember the destination across launches. Pause on a missing or replaced
destination; do not recreate a missing parent or write through a changed
link. Changing or disabling publishing stops writes to the old destination
and leaves its contents and Git history intact. Do not switch destinations
mid-operation. Reconnecting the same destination requires the same checks
as resuming it.

### Mirror saved work

Refresh on setup, successful library load and durable changes to exported
content. Switching canvases alone does not trigger a scan. Never publish
the temporary first canvas, pending edits or failed document changes.
In both modes, also refresh when an attachment that the saved library refers to
was missing and is stored, even if a related metadata save failed. Keep
reporting the save failure.
Coalesce saves while a refresh runs. Local saving
does not wait for copying, Git or the network. Resume unfinished work on
the next launch without automatically committing or pushing.

The contents of `Elseplane/` match the unpacked [whole-library
export](folder-based-canvas-transfers.md#export), for example:

```text
Elseplane/
  Home.canvas.json
  Projects/
    Sketch.canvas.json
    attachments/<uuid>.png
    Empty/
```

Keep the hierarchy, empty directories, literal names and relative attachment
references. Apply export's path, missing-attachment, read-error and
[file size](size-limits.md) rules. Do not add placeholders
for empty directories in Git. Do not copy unreferenced media, local IDs,
preferences, publishing records or
database files. A mirror is a portable export, not a full application backup.

Automatic refresh may only replace or remove output that still matches
what Elseplane wrote.
Create new paths without clobbering existing entries. On rename, move or
deletion, write replacements before removing stale files. Remove only owned
empty directories. Leave everything outside `Elseplane/` alone.

If a file was edited, added or removed externally, pause mirroring and
Git publishing. Show the affected paths and offer **Open folder**,
**Overwrite mirror** or **Not now**. Opening the folder or dismissing the
warning leaves publishing paused. Allow **Retry** after manual reconciliation
or **Change destination**.

Before overwriting, list the files that will be replaced, restored or
deleted, including external additions. Require confirmation for that exact
set of changes inside the configured `Elseplane/` directory. If the files
change again, stop and ask again. Rebuild from saved data without committing
or pushing. This permission applies only once and never bypasses path safety
or initial ownership checks.

Treat unsafe links, special files, nested repositories, unrepresentable
names and paths
that alias on the destination filesystem as errors. A name created after
setup that the destination cannot represent still saves locally. Pause
mirroring until the user renames it or changes destination.
No watcher runs: check on refresh and again before committing.

Show **Updating**, **Up to date**, or **Needs attention** in Settings.
Notify once when publication stalls, distinguishing “Saved locally” from
a failed local save. Reset the warning after success, explicit retry or
destination change, not on each autosave. A partial refresh is not up to date.
Retry must finish safe changes or report a conflict without losing external work.

### Commit and push

1. **Commit & Push** ends the open field and finishes pending local saves,
   including the viewport, then waits for the corresponding mirror refresh. Stop on
   failure. If the library changes while the mirror refreshes, stop and ask the
   user to review the latest version. Later saves belong to the next publication.
2. Show the destination, branch, changed paths including deletions, and an
   editable message, initially `Update Elseplane library`. Require a nonblank
   message for a new commit. Warn that a push also publishes earlier unpushed
   commits on this branch. Allow cancellation before staging or publishing.
3. Recheck the preview before acting. If the branch, upstream, commit,
   index or output changed, stop and refresh rather than publishing a
   different result. Require a clean index and no conflicts or Git operation
   in progress. Unstaged changes outside the mirror can stay. Never stage
   or commit them. Do not bypass ignore rules or silently omit ignored output.
4. Commit the verified index and check the resulting commit before pushing.
   If a hook adds unreviewed changes, block publication while the rejected
   commit remains in outgoing history, including after restart.
   If Git changes the previewed bytes through line-ending conversion or a
   filter, stop and explain the mismatch. Push the exact verified commit
   to the displayed upstream branch. Never force, push tags, or update other
   branches. With no changes and no pending commits, report **Nothing to
   publish**. With only outgoing commits, offer **Push** without an empty commit.
5. Show success only after Git confirms the push. If the commit fails, do
   not push. Report any staged changes left for the user; never reset their
   index. If the commit succeeds but the push fails or is uncertain, show
   the local commit ID and **Retry push**. Retry the same commit without
   staging newer saves or duplicating history. Stop if the branch, HEAD or
   destination changed. If the remote tip already matches, report success.
   A paused mirror must be resolved before retry. After reconciling in Git,
   **Clear retry** lets the user discard the retry record with confirmation
   and review the branch again. It never deletes a commit or pushes anything.

Editing, saving, switching canvases, importing and exporting remain available
during the commit and the push. The mirror waits for the commit, but not for the
push. Prevent overlapping Git publishing actions.
Closing Settings leaves the push running. While Git stages and commits files, keep the app
open and say **Git is still committing your canvases. Try again when it is done.**, because
staged files would block the next commit. Allow normal app close without
waiting for the push or prompting about it. Local save checks still apply.
An interrupted push has an unknown outcome. Offer **Retry push** on the
next launch without automatically contacting the remote.

Git uses the user's identity, signing and authentication setup. Elseplane
does not collect credentials, guarantee passwordless access or leave a
command waiting indefinitely for terminal input. Explain authentication,
missing Git, offline and non-fast-forward failures separately when known.
If Git becomes unavailable after setup, safe folder refreshes can continue.

### Bring work back

Resolve remote divergence outside Elseplane. To bring changes into the
library, use the existing [manual import](folder-based-canvas-transfers.md#import-and-local-merge)
with a standalone canvas or a ZIP of the **contents** of `Elseplane/`.
Including the enclosing directory imports an extra folder. Normal import
confirmation and additive merge rules apply. Import does not authorize
overwriting an externally changed mirror. No pull, automatic import,
repository browser, conflict editor or native share routes are included.

## Acceptance criteria

- A folder-only user without Git can publish, restart, rename and delete
  content. Compare files and empty directories with the unpacked ZIP.
- A failed metadata save publishes no failed edits and changes no mirrored
  image. A missing image that the import stored is added in both modes.
- A disconnected destination, interrupted copy or rejected push does not
  prevent saving or reopening.
- External edits and unexpected files survive automatic refresh and prevent
  a commit. Only confirmed overwrites proceed; later changes require a new preview.
  An unrelated staged change blocks publishing without changing the index.
- A local test remote receives only the intended branch update. A rejected
  push leaves one local commit; retry publishes it even after new local edits.
- During a delayed push, switch canvases, export and close normally. Restart
  and retry both an interrupted push and one the remote already accepted.
- Disabling publication stops future writes. Web behavior and desktop
  startup without a configured destination stay unchanged.
