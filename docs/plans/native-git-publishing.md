# Native Git publishing

Status: Linux implementation available. Platform verification in progress.

[ADR 0014](../adr/0014-native-git-publishing.md) owns the decision. The
[specification](../specs/native-git-publishing.md) owns behavior and acceptance.
This work is separate from [Linux feature verification](linux-desktop.md).

## Verification record

Focused VM tests cover the publisher lifetime, Settings entry, per-file
encoding (including a 150 MiB library), disk recovery, external edits,
Git index checks and push retry with disposable local repositories.
Linux uses GNU coreutils (`/usr/bin/stat` for directory identity and link
counts, `/usr/bin/mv -nT` for no-clobber installation). The
standalone release opened and closed twice on X11 with isolated storage.
Analysis, web and Linux builds and 110 focused VM tests passed. Two GitHub
widget tests failed in Chromium with the same assertions on `e4e0194`
and the implementation; both passed on the VM.
In one Flutter VM test on temporary storage, 15 images of 10 MiB each plus
one document took 4.89 s to mirror initially and 2.39 s after a background
color change. Only the document was recopied, but destination verification
still reads the full tree. Peak test process RSS was 321 MiB. This excludes
private record writes and does not measure release UI performance.
Live desktop credentials and macOS and Windows
verification remain open. The latter platforms are disabled.

## Design

```text
Successful saves + changed attachments → saved library and private media
                                      ↓
                            portable files, one at a time
                                      ↓
                             <chosen root>/Elseplane/
                                      ↓ manual only
                           system Git → configured upstream
```

Keep the [existing dependency direction](../arch/ownership.md). Native app
composition supplies the publishing feature; web keeps its current GitHub
client. Workspace connects saves, transfers and the Settings slot. Put the
desktop publishing UI, mirror writer and Git process boundary together in
`lib/publishing/`. Neither the editor nor `LibraryController` knows about
Git, operating systems, paths to checkouts or publishing failures.

### 1. Deliver saved snapshots

- [x] Add a workspace-lifetime native publisher via `app_platform_native.dart`.
  Have `initializePlatform()` supply a publisher factory bound to the
  application support directory. Pass it through app composition to Workspace
  so `publishing.json` and push state outlive the Settings dialog.
  Keep `dart:io` and process code out of web. Use the existing `syncSettings`
  slot, not a second settings page or a desktop implementation of `GitHubApi`.
- [x] On library notifications, require `hasDurableLibrary` and compare the
  immutable `library` by identity with the last scheduled value. Do not use
  `snapshot`, which overlays pending edits, or `changeRevision`, which also
  advances on unsaved edits. For a new library value compare the `files`
  entries, not list identity: `select()` copies the list. Skip selection-only
  changes before any filesystem scan. Include structural changes, import and
  close-time flush. Do not schedule on dirty notifications alone.
- [x] Forward `onAttachmentPathsChanged` from `Workspace._invalidateAttachments`
  to both publishing modes. Invalidate affected preparation and enqueue the
  paths independently of library identity, including callbacks in `finally`
  after failed metadata saves. Merge pending paths across revisions. Once the
  operation settles, reread only keys referenced by the durable library.
  Preserve partial-import and save errors.
- [x] Keep one running refresh and one latest requested revision. On setup,
  startup and retry, request the current durable value even without a new
  revision. Do not append mirror work to the save queue or report its errors
  through `saveError`. Stop scheduling on disposal; startup reconciles a
  stale mirror. Preserve [normal close guarantees](../arch/persistence.md).
- [x] Share portable path enumeration, reference resolution and individual
  document serialization with `lib/library/transfer/canvas_transfer.dart`.
  Validate the path set before writing. Keep paths and digests, not a
  `TransferTree` of bytes. Encode changed documents individually and read
  one referenced image at a time with `readIfExists`, retaining the 10 MiB
  image limit. Reuse unchanged entries; account for ancestor moves and
  shared references before deleting stale media. Do not call `encodeTransfer`
  for mirrors or change the 140 MiB limit on existing transfers. Discard
  superseded preparations and recheck affected paths before commit.
- [ ] Test dirty versus durable revisions, failed saves, rapid saves during
  a slow refresh, same-path image replacement after failed metadata saves
  in both modes, startup without a saved library and close during publication.
  Assert selection alone triggers no scan and edits invoke no Git commands.

### 2. Publish to a plain folder

- [x] Use the existing `file_selector` directory picker. Validate and show
  the actual destination before confirmation. Store configuration and
  per-destination ownership records in a private, atomically replaced
  `publishing.json` beside the native database. Keep them out of portable
  data, SQLite library transactions and the mirror. Record the selected
  root, destination identity, mode, owned directories and file digests
  (SHA-256 via the existing `crypto` dependency). Corrupt or missing records
  never grant ownership. Do not let their failure block library startup.
- [ ] Validate the full path set and scan the destination before
  mutation. Reject links and platform aliases, including Windows junctions,
  reserved names and case or normalization collisions where applicable.
  Check containment and file type again at mutation. Reject ambiguous
  targets rather than guessing which entry to replace. Require an empty
  initial subtree; never recursively clear it.
- [x] Diff desired bytes against recorded and observed bytes. Skip unchanged
  files. Record the pending old and intended new digests before mutation.
  Write a temporary sibling, flush and close, then install without replacing
  an unexpected target. Recheck ownership before stale-file removal, then
  prune empty owned directories from the bottom up. Never follow a link.
- [x] On retry after interruption, accept a pending path only if it matches
  its recorded before or after state, including absence. Clean up only known
  temporary files. Stop on any third state. Finalize the baseline only after
  verifying the resulting tree. On permission or disk errors retain the last
  usable records and show the failed path. A tree update is not atomic.
- [ ] Pause on external changes. Preview overwrite operations with observed
  digests and absence states. Recheck before mutation and stop on any new
  mismatch. Never persist a blanket overwrite permission. After interruption
  require fresh confirmation for remaining conflicts. Test cancel, added
  files, stale confirmations, warning reset and invalid names after setup.
- [x] Test on real temporary directories. Compare with `exportLibrary()`
  after unpacking. Cover nested images, missing bytes versus failed reads,
  empty folders, moves, stale paths, tampering, link escapes, interrupted
  writes, missing destinations, switching roots and failed state writes.
  Mirror more than 140 MiB of valid images, check bounded buffering and
  verify existing transfer limits. Measure a one-canvas edit separately.

### 3. Connect an existing Git repository

- [x] Run the installed `git` with `Process.start`, argument lists, no
  shell and an explicit working directory. Clear inherited Git repository
  and index overrides. Disable terminal prompting, close stdin, drain both
  output streams with bounded diagnostics and enforce timeouts. Never log
  raw remote URLs, secrets or unrestricted command output. Respect user
  configuration and hooks; only operate in a trusted repository.
- [x] Resolve the worktree root, symbolic branch, HEAD and remote tracking
  target using Git, not `.git` layout assumptions. Require a single push
  destination matching the upstream. Report ambiguous or nonstandard
  routing as unsupported. Bind the confirmed branch and upstream to the configuration.
  Reject a populated tracked subtree even if it looks empty on disk. Detect
  staged changes, conflicts, in-progress operations, ignored output and
  nested worktrees. Use machine-readable, NUL-delimited path output and
  literal repo-relative paths. Keep unrelated unstaged files out of scope.
- [x] Use Workspace's transfer interlock and viewport checkpoint. Await
  `flush()`, refresh and pin the verified tree through commit. Reuse the
  input-resume path once the capture is stable. Queue subsequent refreshes
  until the commit releases the tree. Release the transfer interlock in
  `finally` before the network phase; `_resumeCanvasInput()` alone leaves
  `_transferActive` set. Do not stage on failure or canceled confirmation.
- [x] Compare Git's changed paths with owned files and recorded deletions.
  Retain deletion evidence until committed. Stage only the confirmed paths,
  including removals. Verify the staged set and content against the preview;
  stop and explain any byte changes from filters or newline conversion.
  Record the verified index tree ID. Run `git commit -m <message>` with
  no pathspecs: path arguments would reread the working tree. Compare the
  resulting tree ID and parent with the verified tree and previewed HEAD.
  On mismatch report the local commit and do not push or offer it for retry.
  Save the expected tree and parent before running Git. Recheck interrupted
  verification before publishing and retain rejected commit IDs so a later
  push cannot include them in outgoing history.
  Never use a repository-wide add, clean, reset, stash or checkout.
- [x] Push the confirmed commit ID with one explicit destination ref, not
  an implicit `git push` or a moving HEAD. Disable automatic tag following
  and recursive submodule pushes; reject mirror remotes. Before starting
  the push, persist the verified commit ID, branch and destination privately.
  Serialize state updates with mirror bookkeeping so neither loses the
  other's changes. Run the push under a publisher-only busy flag, independent
  of Settings, transfer and exit lifetimes. Never wait for it on app close.
  Clear pending state only on confirmed success. On manual retry require
  unchanged HEAD, branch and destination. On an uncertain result,
  check the remote tip before retrying. If it already matches, report
  success. Stop on changed configuration or divergent history. No automatic
  network activity on launch.
- [ ] Exercise real disposable repositories and a local bare remote, without
  changing global Git configuration. Inspect commit trees, refs and index
  before and after success, cancellation, ignored files, unrelated changes,
  detached HEAD, branch switch, late worktree edits, hook-modified index,
  rejected push, retry after edits, externally advanced HEAD and an already
  accepted push. Simulate missing Git, blocked prompts
  and timeouts at the process boundary.

### 4. Verify and release by platform

- [ ] Test Settings setup, retry, change and disable, keyboard access,
  confirmation, notifications and commit-versus-push failures. Delay a push,
  dismiss Settings, switch canvases, import, export and exit. Verify the
  pending commit survives restart and retry creates no commit. Check that
  ordinary export and manual import still work. Prove Git is optional and
  the web GitHub flow uses neither the desktop UI nor process code.
- [ ] Run focused VM tests with `flutter test <test-file>`, focused web
  tests with `CHROME_EXECUTABLE=/usr/bin/chromium flutter test --platform
  chrome <test-file>`, `flutter analyze`, `make build` and
  `flutter build linux --release`. Launch the Linux bundle outside Flutter.
  Check GUI process PATH, SSH agent and credential helper access, offline
  save, restart and a real push to a disposable remote.
- [ ] Repeat native checks on macOS and Windows before enabling each.
  Verify picker permissions across relaunch, process discovery, links,
  filename aliases, newline conversion and safe file replacement on each
  filesystem. Record measured refresh latency and peak memory, platform
  versions and unresolved limitations. Do not infer support from Linux.
- [x] Update the desktop matrix, platform ownership, persistence and Settings
  guidance as implementation lands. Keep the web GitHub contract separate.
  Remove the Linux-only unsupported notice only when publishing is available.
