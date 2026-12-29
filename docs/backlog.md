# Backlog

Bug and improvement entries preserve reports and proposals; none is a confirmed
defect or an accepted requirement. Verification entries track open checks.
Validate each reported problem and intended behavior before implementation.
Order is by likely user impact, with unverified reports kept distinct from
confirmed behavior.

## Bugs

- **Reproduced — import can fail without a report:** If saving the open canvas
  fails with a `StateError` before an import, the import stops with an unhandled
  error and no Import result dialog. `_import` and `_importTransfer` in
  `lib/app/workspace.dart` catch only `Exception`, while both library stores
  throw `StateError` for stale records. Browser `DOMException`s may escape too;
  that is not tested. Seen in a widget test with a failing store. When fixed,
  drop the `Exception` override in `test/app/workspace_transfer_test.dart`,
  "failed dirty flush stops import before any transfer writes".
- **Reproduced — repeated save failures stack error cards:** While storage keeps
  failing, each failed save adds another "Could not save canvas" card, and error
  cards stay until dismissed. `_libraryChanged` in `lib/app/workspace.dart` skips
  a repeat only for the identical error object, which real stores never reuse.
  Decide whether a continuing failure is one event under the
  [notification rules](specs/notifications.md). When fixed, drop the reused error
  in `test/app/workspace_loading_test.dart`, "workspace save failures appear as
  notification cards".
- **Reproduced — controls act after an interrupted press:** The Delete, Lock and
  Arrange buttons beside an active element act on release even if their press was
  interrupted, or if the element was removed and restored in between. Their
  callbacks in `_buildControlsPortal` in `lib/canvas/editor/canvas_view.dart`
  don't check the press they belong to. Seen in a widget test.
- **Reproduced — rotated text shifts on a handle press:** When a handle press
  replaces the Markdown editor with a preview of another height, rotated text with
  automatic height moves, because the box rotates around its center. At 0.65
  radians, going from 168 px to 130 px moved it 11.5 px. Unrotated text is fine.
- **Seen in code — off-screen link draft can be lost:** A changed media link is
  applied when its field loses focus or the canvas closes it. If its block was
  scrolled out of view, opening another element by keyboard or screen reader may
  do neither, because `EditorSession.setActive` only clears the open field.
  Reproduce it in a widget test first.
- **Seen in code — empty shape corners select and erase:** A plain click on the
  empty corner of an ellipse, diamond, triangle or hexagon misses the shape, but
  Ctrl-click selects it and the Eraser removes it, even when another object is
  visible there. Clicks test the drawn path, while the `AbsorbPointer` around
  each element in `lib/canvas/editor/canvas_view.dart` takes the whole box for
  modifier clicks and other tools. All three should miss the empty corner. Use
  one shared hit test for them.
  [Audit details](research/canvas-tool-interactions.md).
- **Reported — slow GitHub imports:** Imports can take unreasonably long.
  Reproduce with a representative repository and time preparation and saving
  separately to identify where the delay occurs.
- **Audit candidate — dropdown trigger focus:** The source audit reports that
  closed dropdowns lack visible keyboard-focus styling. Runtime behavior was
  not checked; reproduce with keyboard focus before changing the style.
  [Audit details](research/ui-consistency-audit.md#1-dropdown-triggers-lose-keyboard-focus-styling).
- **Audit candidate — Arrange and Delete controls:** The source audit reports
  missing shared feedback and keyboard access. Verify current controls in the
  browser before proposing a fix.
  [Audit details](research/ui-consistency-audit.md#2-arrange-and-delete-bypass-themed-buttons-entirely).
- **Reported — arrow drawing over text:** An old issue says a drag starting
  over text does not draw an arrow. Reproduce and confirm expected behavior.
- **Reported — image click-to-delete:** An old idea says clicking an image and
  then Delete does not work. Reproduce with current selection behavior.
- **Reported — multi-select while holding the primary button:** An old note
  flags this case without describing expected behavior. Reproduce and specify
  the intended result.
- **Reported — drag selection consistency:** An old idea says drag selection
  is inconsistent. Capture a reproducible case before deciding whether it is a
  defect.
- **Reported — text preview sizing:** An old issue says preview sizing differs
  substantially from edit-mode sizing. Compare both modes and identify the
  expected dimensions.
- **Audit candidate — file-row feedback:** The source audit reports that row
  backgrounds cover hover, focus, and pressed feedback. Verify in the browser.
  [Audit details](research/ui-consistency-audit.md#3-the-current-file-row-covers-its-own-interaction-feedback).
- **Audit candidate — dropdown option overlays:** The source audit reports an
  extra Flutter overlay tint. Confirm rendered behavior before changing it.
  [Audit details](research/ui-consistency-audit.md#4-dropdown-options-receive-an-extra-flutter-overlay).
- **Audit candidate — selected swatch focus border:** The source audit reports
  that selection styling can replace focus borders. Verify keyboard focus and
  selection together.
  [Audit details](research/ui-consistency-audit.md#5-selection-borders-override-keyboard-focus-borders).
- **Audit candidate — title and Settings navigation states:** The source audit
  reports partial button-state styling. Verify focus and press states in the
  browser.
  [Audit details](research/ui-consistency-audit.md#6-canvas-title-and-settings-navigation-recreate-partial-button-states).

- **Accepted, not planned — slow paste ends a drag:** If a paste is still loading
  when a drag starts and lands before release, `_operationFinished` in
  `lib/canvas/editor/canvas_input.dart` ends the drag early. The object stays
  where it was at that moment, and the rest of that press is ignored. Seen in
  code, not reproduced. It is rare, so don't add waiting or cancellation for it
  unless people run into it.

- **Deferred — Unicode case folding in Find:** Searching for `SHIP` misses
  `ſhip` (with a long s). Find uses lowercasing, not full Unicode case folding.
  No fix planned for the current release.

- **Deferred — interrupted first-time SQLite setup on Linux:** A rollback
  during database creation can leave a zero-byte `library.sqlite3` with
  schema version 0. Later launches reject it even after storage recovers.
  Reproduced with an isolated SQLite rollback. When revisiting, test a failed
  first launch followed by a retry without resetting an existing database.

- **Reported, not planned — Linux library lock released through a file alias:**
  If Elseplane opens and closes another handle to `library.lock` (for example,
  by importing a `.zip` symlink to it), Linux can release the process lock.
  A second instance could then overwrite unsaved or newer work. Ordinary
  canvas operations do not reopen the lock file. Keep the current lock and
  accept this risk unless a normal workflow exposes it.

## Improvements

- **Markdown in shape labels:** Render shape labels as Markdown, like text
  blocks. They are plain text today. Options keep the field open, as the
  [typing rules](specs/interaction-model.md#typing) require for every object.
  Update the plain-text rule in the
  [interaction model](specs/interaction-model.md) with the change.
- **App-wide button styling:** Define shared primary and secondary button
  styles so paired actions align and have consistent height, padding, and
  corner radius while keeping a visible keyboard focus indicator. Use
  **Cancel** and **Import canvases** in the GitHub import confirmation as the
  first example; check other dialogs and Settings before applying the styles.
- **File switching:** More comprehensive file switching support was requested;
  identify the missing workflow before extending it.
- **Responsive layout:** An old idea says the app is not responsive. Define
  supported viewport sizes and reproduce the layout gap.
- **Drawing performance:** An old TODO reports drawing performance issues.
  Profile a representative workload before optimizing.
- **File organization and full export:** An old idea requests web-only folder
  and multi-file organization with full export. Compare the current library and
  backup behavior with the remaining need.
- **Text editing boundary:** An old idea requests a visible boundary while
  editing text. Confirm the intended visual behavior.
- **Text and image tool controls:** Old ideas request different text-handle
  spacing and icon sizing, adjusted text sizing for image creation, and moving
  text options out of the current small handler setting. Specify the affected
  controls and desired consistency.
- **Audit candidate — smooth pointer scrolling:** The source audit reports that
  some settings, dialog, and title panels lack the shared smooth wheel-scroll
  behavior. Verify the current panels and priority before changing them.
  [Audit details](research/ui-consistency-audit.md#7-some-panels-omit-the-shared-smooth-pointer-scrolling).
- **Zoom and tool scale:** An old idea requests a zoom indicator, a sensible
  default zoom, and tool sizing that works at that zoom. Define the use case
  before changing defaults.
- **Shape fill:** A superseded interaction note requests a fill option. Check
  current shape options and product intent before treating this as missing.
- **Media playback:** The root TODO requests better video support. Define the
  required media workflows.
- **Language-server integration:** The root TODO requests LSP integration.
  Define language and editing scope first.
- **Self-hosting beyond localhost:** Define deployment and sharing
  requirements for access from another machine. The
  [Docker playbook](Self-hosting.md) covers localhost.
- **Extensions:** An old idea requests extensions without a specified use case.
- **Sticky Arrow shortcut:** An old idea asks for holding `A` to remain in
  Arrow mode instead of one-shot placement. This differs from current behavior;
  treat it as a proposal, not a requirement.
- **Deferred — transfer entry count and depth:** Many zero-byte files or deeply
  nested folders may consume CPU and memory despite byte caps. No entry-count or
  depth limit is currently implemented or required; this is not a current
  blocker. Next: reevaluate realistic inputs and limits before expanding
  workloads. See [transfer tree
  adapter rules](arch/folder-based-canvas-transfers-design.md#tree-adapters-and-path-rules)
  and [failure boundaries](specs/folder-based-canvas-transfers.md#validation-and-failure-boundaries).
- **Deferred — moving a canvas during pending image work:** Moving a canvas in
  the file tree, or moving or renaming a containing folder, while an upload or
  attachment-backed paste is pending can leave a broken image reference. Bytes
  stay at the captured old-folder key; the late relative reference resolves in
  the new folder. The current [async-edit policy](arch/editor-lifecycles.md)
  deliberately keeps captured keys and allows late publication. Retain that
  policy for now; frequency is unmeasured. Next: decide whether a directory
  change should suppress late attachment-backed edits before changing the
  contract and tests.
- **Deferred — debug Demo image collision:** Demo creation can replace existing
  bytes at its fixed attachment key. This affects debug builds only and does not
  block release. If addressed later, preserve existing image bytes. Tests should
  not require overwriting them or redundant writes.
- **Deferred — late edit during overwrite publication:** An edit accepted while
  overwrite metadata save is awaited can be discarded after successful
  publication, leaving the controller clean. This is an unresolved race, not an
  intended loss. Next: decide the race policy before changing the contract or
  code and adding a desired-outcome regression.

- **Deferred — screen reader support:** Elseplane has not been tested with a
  screen reader, and end-to-end support is not a current priority. When
  prioritized, test the main workflows, including notification announcements,
  and fix the gaps found. This does not block the notification pilot.

- **Deferred — evaluate Riverpod for state management:** Revisit if hand-wired
  subscriptions or async lifetime handling remain costly across multiple
  features. Compare the current approach with a Riverpod pilot in one bounded
  feature before considering an app-wide migration.

- **Search across desktop canvases:** Evaluate SQLite FTS5 with representative
  libraries. Verify runtime support, searchable text extraction, transactional
  updates and index rebuilding separately from Find in canvas.
- **Windows and macOS support:** Extend the [desktop matrix](specs/desktop-support.md)
  after Linux verification. Check native storage, window close, input and
  plugins on each target before claiming support.
- **Desktop packaging and distribution:** Choose a Linux distribution format
  and verify clean installation, runtime libraries and upgrades that preserve
  local data. A working development build is not an installer.

## Verification

- **Linux image drops:** Drag single and mixed batches from a file manager under
  Wayland and XWayland. Check hover, placement, skipped files and one-step Undo.
  Repeat with Flatpak or Snap file access restrictions when packaged.
- **Linux high-refresh rendering:** Repeat the [165 Hz pan and zoom
  profile](research/linux-rendering-performance.md) after upgrading Flutter.
  Compare native Wayland and XWayland. Check whether long frame intervals
  decrease and whether the engine and display both exceed 60 FPS. Track
  [upstream scheduling work](https://github.com/flutter/flutter/issues/191245)
  if the target remains fixed.
- **Deferred — Linux shutdown during attachment writes:** The document save
  queue does not cover image writes or cleanup. Close during a delayed write
  and relaunch immediately. Verify the two processes cannot modify files at
  the same time. Also let a paste or upload finish during a failed close and
  confirm the completed edit survives a successful retry.
- **Deferred — Linux temporary first-launch canvas:** Pan or zoom the untouched
  blank canvas, then close and check that no library was saved. Repeat after
  an edit and confirm both content and view persist. See the
  [viewport rules](specs/canvas-viewport-restoration.md).
- **Deferred — Linux export cancellation and local saves:** Export can save
  the current view before the native destination dialog opens. Pan on the
  temporary first canvas, start export and cancel. Check whether this creates
  a durable library and decide whether to change the save order. Distinguish
  local persistence from writing an archive or reporting export success.

- **Nested-layout browser acceptance remains open.** Manually clear this app's
  browser data, then complete the live acceptance checks in the [active
  transfer plan](plans/folder-based-canvas-transfers.md#verification-and-completion).
- **Authenticated GitHub acceptance remains open.** Mocked transport tests do
  not establish live OAuth, repository import, or commit behavior; perform the
  plan's live checks only with available credentials, suitable repositories,
  and permission ([active transfer plan](plans/folder-based-canvas-transfers.md#verification-and-completion)).
- **Physical touchpad and stylus checks remain open.** Implementation and
  automated checks are complete; perform the remaining hardware checks in the
  [active Grid migration plan](plans/grid-migration.md#7-verify-and-finish).
- **UI consistency audit needs browser confirmation.** Its seven findings are
  source-review candidates, not runtime-verified defects; follow the linked
  [audit](research/ui-consistency-audit.md) when validating them.
