# Linux desktop

Status: Milestone 1 development build ready for hands-on checks. Milestone 2
has not started.

Deliver a native Linux build that can edit, save and reopen a local workspace
offline. The [desktop specification](../specs/desktop-support.md) owns the
feature matrix and acceptance criteria. [ADR 0013](../adr/0013-desktop-sqlite-persistence.md)
settles storage ownership. Keep the web build working throughout. Stop at the
[hands-on checkpoint](#hands-on-checkpoint) before starting Milestone 2.

## Starting point

Source inspection at `702f01c` found a GTK runner in `linux/` and local Flutter
Linux artifacts, GTK 3, Clang, CMake, Ninja and Cargo. No Linux build or
launch was attempted. Installed tools do not prove plugin compatibility.

- `lib/app/app.dart` defaults to IndexedDB and OPFS and reads the browser URL
  even when GitHub Sync is off. `lib/main.dart`, `lib/app/workspace.dart` and
  `lib/github/github_sync.dart` also import `github_browser.dart`.
  Workspace uses JavaScript for pointer detection and page visibility.
  Runtime flags alone cannot exclude those imports from a native build.
- `LibraryController` already queues saves, tracks revisions and debounces
  edits. Workspace separately debounces viewport updates. Disposal starts a
  flush without waiting for it. The GTK runner uses `G_APPLICATION_NON_UNIQUE`,
  so two processes could hold different snapshots of the same library.
- `CanvasProjectFiles` already has a native save dialog. Find already has a
  Squadron VM entry point. Test these paths before changing them.

## Design

### Composition and platform boundaries

Keep `main.dart` and `app/app.dart` responsible for startup and dependency
selection. Use conditional imports at the app boundary to select web or
native setup. Preserve injected stores, clients and callbacks for tests.
Keep `dart:io` and SQLite out of the web import graph, and browser libraries
out of native builds. Do not put platform branches in the editor, document
model, `LibraryController` or shared codecs.

Keep browser location, history, cookie clients, OAuth callbacks and
same-origin config discovery in web setup. Move the pure installation URL
builder and slug validation out of `github_browser.dart` so `GitHubSync`
does not pull in the browser client. Pass browser callbacks from composition
instead of using browser defaults in Workspace. On Linux supply no GitHub
client or share route. Pass the unsupported notice through the existing
`syncSettings` slot; a null slot hides the section. Preserve the existing
unconfigured web behavior.

Keep web pointer and visibility subscriptions in web-only code with matching
cleanup. Use desktop hover behavior on Linux and Flutter lifecycle callbacks
for hiding and closing. Keep focus loss distinct from closing.

### Native storage

Recommended dependencies for implementation, not changes to this checkout:

- Use [`sqlite3`](https://pub.dev/packages/sqlite3) `^3.9.3` directly with
  its bundled native SQLite build. The existing codec supplies the records
  and write set; no ORM or second persistence queue is needed. Verify native
  asset resolution in the development build and web compatibility in Milestone 1.
  Verify the standalone release bundle in Milestone 2.
- Declare `path_provider` and `path` directly for `getApplicationSupportDirectory()`
  and native path joins. Both are already transitive dependencies. Use
  `library.sqlite3` and a sibling `media/` directory beneath the application
  support directory. Continue using `SharedPreferencesAsync` for preferences.

App startup owns the native storage lifetime. Before opening either store,
take a nonblocking exclusive OS lock on a dedicated `library.lock` file in
the support directory. Reject a
second writer rather than relying on SQLite transaction locks to protect
stale in-memory snapshots or image files. Release resources on failed startup.
Once editing starts, keep the lock handle open until process termination.
The document queue does not cover attachment writes or cleanup. Closing
SQLite must not let another process start writing while those operations
can still run. A leftover lock filename alone does not indicate a live owner.

Implement `LibraryStore` in `lib/library/library_store_native.dart`. Use one
connection and schema version 1 (`PRAGMA user_version`):

```sql
CREATE TABLE metadata (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  json TEXT NOT NULL
);
CREATE TABLE documents (
  id TEXT PRIMARY KEY NOT NULL,
  json TEXT NOT NULL
);
```

The single metadata row contains the existing `LibraryStoreCodec` metadata,
not canvas contents. Do not duplicate the hierarchy in another table or file.

1. Initialize a new database transactionally. Reject unknown versions,
   malformed schemas and unreadable data without resetting them. Read both
   tables in one transaction. Return `null` only for a valid empty store.
   Otherwise require metadata and pass it and the ID-to-JSON map through
   `LibraryStoreCodec.decodeRecords`. Surface validation errors to Workspace.
2. Call `LibraryStoreCodec.calculateWrites(previous, next)` once per save.
   Skip empty sets. In one write transaction check expected prior metadata
   and record existence as in `library_store_web.dart`, bind values, apply
   only the metadata change, document puts and deletes, then commit. Roll
   back on failure and propagate the error. The controller alone publishes
   snapshots and clears saved revisions.
3. Measure synchronous SQLite work during startup, autosave and large imports.
   If it blocks interaction, revisit execution under the
   [worker decision](../adr/0011-use-squadron-for-background-workers.md)
   before introducing any worker or changing ownership.

Implement `AttachmentStore` in `lib/attachments/attachment_store_native.dart`.
Resolve validated [root-relative keys](../specs/attachment-paths.md) under
`media/` without following symlinks outside the store. Check the 10 MiB
limit before creating directories and before buffering reads; bound reads
and check actual length. Write a temporary sibling, flush and close it,
then rename over the destination. Clean up failed temporary writes without
discarding the original error. Only genuine absence permits a null
`readIfExists` or a no-op delete. Preserve the existing
[transfer failure boundaries](../specs/folder-based-canvas-transfers.md);
image writes are not part of the SQL transaction.

### Closing the workspace

Use `AppLifecycleListener.onExitRequested` for cancelable exits. In Workspace,
prevent overlapping close attempts and new edits during the final save.
Cancel close while a transfer is active. Checkpoint the viewport through
`_flushViewport()` without `allowTemporary`, so navigation alone leaves the
first blank canvas temporary. Await `LibraryController.flush()` rather than
`autosave()`, which catches errors. On failure restore input, notify the
user and return `AppExitResponse.cancel`. On success retire the editor,
close SQLite and allow exit without unlocking early. Preserve the existing lifetime rules for
unfinished asynchronous edits. Verify the actual GTK close button and
keyboard close path deliver cancelable requests; do not rely on `dispose()`.

## Milestone 1: usable Linux build

Work in order except where noted. Record checks and blockers with each task.
Keep `docs/arch/ownership.md`, `docs/arch/persistence.md` and
`docs/specs/interaction-model.md` aligned as implementation lands.

- [x] **1. Establish the baseline.** Enabled Linux checks in `AGENTS.md`.
  Flutter 3.50.1 reached Dart compilation on Linux and failed on browser
  imports in Workspace, GitHub and both stores. Resolved SQLite 3.9.3,
  promoted `path` and `path_provider` to direct dependencies, checked the
  lockfile and passed `make build` for web.
- [x] **2. Separate platforms.** Linux debug compilation and the injected
  native Sync notice test passed. Focused Chrome checks: 94 passed, 4 skipped.
  The existing `document_boundaries_test.dart` failure predates this work:
  `attachment_references.dart` imports `attachment_store.dart`.
- [x] **3. Persist documents.** SQLite and shared codec tests passed (18),
  including incremental writes, rollback and reopening on disk.
- [x] **4. Persist images.** Native attachment tests passed (10), including
  traversal, symlinks, permissions, size limits and replacement.
- [x] **5. Integrate startup and shutdown.** Linux debug launch, concurrent
  launch rejection, window-manager close and relaunch passed on KDE/XWayland.
  VM tests verified immediate close, SQLite reopen and failed-close retry.
- [ ] **6. Verify the development build.** Finish the outstanding native
  checks below before marking the first milestone complete.

### Verification record

- `flutter analyze`, `flutter build linux --debug` and `make build` passed.
  Chrome: 94 passed, 4 appearance checks skipped by existing feature flags.
  VM: 38 passed; the existing document import boundary failure remains.
- On KDE/XWayland, the debug bundle opened a fresh workspace, refused a
  competing writer and reopened after a window-manager close. An invalid
  metadata record remained intact and the failed load released its lock.
- VM tests exercised text creation, undo/redo, close before debounce, saved
  viewport restoration, retry, image moves, archive entries and image bytes.
  The export test substitutes the destination picker.
- Still verify with the native UI: disconnected startup, pan and zoom,
  uploading and reopening a real image, saving and canceling a library ZIP,
  window close button and Alt+F4 after editing. Record save latency and
  any plugin failures. Keep the [matrix](../specs/desktop-support.md#platform-support-matrix)
  unverified where native evidence is incomplete.

### First-build checks

Use temporary directories and real on-disk databases for store tests. Add
the three native test files named below. Cover empty and corrupt databases,
orphan records, failed transactions, unchanged document writes, restart,
lock contention across processes, attachment traversal and symlinks, size
limits, missing versus inaccessible files and failed replacement. Exercise
close before the debounce expires, failed close and retry, and absence of
GitHub requests. Extend architecture tests to check both import directions.
The three [deferred Linux checks](../backlog.md#verification) for in-flight
attachments, first-launch navigation and local saves on export cancellation
do not block either milestone.

```sh
flutter pub get
flutter analyze
flutter test test/architecture test/library/library_store_codec_test.dart
flutter test test/library/library_store_native_test.dart
flutter test test/attachments/attachment_store_native_test.dart
flutter test test/app/workspace_native_test.dart
flutter run -d linux
```

Run the [Linux acceptance checks](../specs/desktop-support.md#persistence-acceptance-checks)
with disposable application data. Verify the window button and Alt+F4.
Inspect a whole-library ZIP for documents, nested images and empty folders.
Record the display session, plugin failures and observed save latency.

```sh
CHROME_EXECUTABLE=/usr/bin/chromium flutter test --platform chrome \
  test/app/app_test.dart test/app/github_workspace_test.dart \
  test/app/shared_canvas_test.dart test/app/workspace_loading_test.dart \
  test/app/workspace_viewport_test.dart test/app/workspace_transfer_test.dart \
  test/library/library_store_web_test.dart test/attachments/attachment_store_web_test.dart
make build
```

Verify web startup, browser saves, share routing and GitHub flows retain
their current behavior.

## Hands-on checkpoint

**Stop after task 6.** Hand the running Linux build to the user with relaunch
instructions, check results and known limitations. Ask them to try editing,
scrolling, window controls, saving and reopening, and to flag rendering,
performance or input problems. This is a development build, not a claim of
full Linux support.

- [ ] The user has tried the build. Record their feedback and incorporate it
  into the remaining tasks, including any agreed scope changes.
- [ ] The user explicitly approves the revised plan and starting Milestone 2.

Do not start or delegate Milestone 2 until both boxes are checked.

## Milestone 2: Linux feature readiness

- [ ] **7. Address hands-on findings.** Fix agreed issues in priority order
  and repeat affected first-build checks.
- [ ] **8. Verify input.** Check keyboard shortcuts, pointer behavior and
  clipboard formats in the native application.
- [ ] **9. Verify remaining features.** Check preferences, editing tools,
  import and export, Find, outline, media and external links. Tasks 8 and 9
  can run independently after task 7.
- [ ] **10. Resolve gaps.** After tasks 8 and 9, fix platform failures or
  obtain approval for explicit exclusions. Explain unavailable actions in
  the UI and record exclusions in the matrix and [backlog](../backlog.md).
- [ ] **11. Verify release and regressions.** Run `flutter build linux --release`.
  Launch the bundle without Flutter tooling, confirm SQLite loads and repeat
  the persistence checks. Measure large imports. Repeat the native tests,
  analysis and web checks from Milestone 1 against the integrated changes.
- [ ] **12. Finalize support status.** Record evidence for each matrix row,
  update the affected contracts and document remaining limitations. Do not
  claim Linux support with required checks still open.
