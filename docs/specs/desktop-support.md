# Desktop support

Status: accepted target. The user verified the Linux development build for
[Milestone 1](../plans/linux-desktop.md#verification-record). Milestone 2 is pending.

The [interaction model](interaction-model.md) applies to shared editing and
navigation. This specification defines the Linux differences. Web keeps its
[browser persistence](browser-canvas-persistence.md) and GitHub behavior.
See [ADR 0013](../adr/0013-desktop-sqlite-persistence.md) for storage decisions
and the [Linux plan](../plans/linux-desktop.md) for implementation and checks.

## Behavior

### Local workspace

- Open a local library without sign-in, a network connection, a folder picker
  or Git. On first use, open an untitled canvas. The desktop library is
  independent of browser data. Use manual export and import to transfer work.
- Autosave completed edits locally. Editing one canvas must not serialize or
  rewrite unrelated documents. Renaming, moving or selecting a canvas must not
  rewrite unchanged document content.
- Restore stable IDs, folder hierarchy and order, empty folders, canvas
  contents, local images, the last open canvas and its
  [saved viewport](canvas-viewport-restoration.md) after restart.
- Keep image references relative to each canvas. Apply the same
  [attachment rules](attachment-paths.md) and
  [transfer behavior](folder-based-canvas-transfers.md) as on web, including
  partial image-write failures. Use native dialogs for manual transfers.
  Canceling a dialog must not publish an import, write an export or report
  success. It does not undo ordinary local saves made before the dialog.
- Linux has one window. The [rules for several browser windows](browser-canvas-persistence.md#several-windows)
  never come into play.

### Saving and closing

- Publish changes to library metadata and documents together only after the
  save succeeds. A late save must not clear newer edits. Image files are
  outside this transaction.
- Flush completed edits and pending viewport changes before switching canvases
  or accepting a normal window close. On failure, report the problem, keep the
  workspace open and retain edits for retry. Losing focus does not end editing.
- Closing first ends the open field, so a link that was just typed is saved too. Say
  why whenever the window stays open. While an import or export is being stored, that is
  **An import is still being saved. Try again when it is done.** or the same for an export.
  While Git commits, it is
  [its own message](native-git-publishing.md#commit-and-push).
- Panning or zooming an otherwise untouched first-launch canvas and closing
  the window must not create a saved library.
- Do not promise to finish [pending pastes or uploads](../adr/0001-cancel-unfinished-pastes.md)
  on close. A forced process exit can lose edits that have not committed.
- If the library is unreadable, incompatible or inaccessible, report the
  failure. Never open or save a blank replacement. If only the canvas to open is
  unreadable, [another one opens](browser-canvas-persistence.md#behavior). A second launch must not
  allow competing writers to overwrite the first workspace, including while
  the first process can still write attachments.

### Publishing

Settings → Sync offers [folder and Git publishing](native-git-publishing.md)
on Linux. Choose an existing local folder or working tree. Do not offer
GitHub sign-in, repository discovery, import from GitHub or share-link
actions. Do not start browser authorization or a mediator session,
even with web configuration present. Ordinary external links can still open
in the default browser.

## Platform support matrix

Milestone 1 requires a usable development build for
[hands-on testing](../plans/linux-desktop.md#hands-on-checkpoint). Milestone 2
adds the remaining checks before claiming Linux support. **Unverified** means
not yet demonstrated, not disabled. Mark a row **supported** only after its
checks pass. **Unsupported** means deliberately excluded. Split rows when
results differ. Windows and macOS are outside this release.

| Capability | Linux | Milestone | Acceptance check or exclusion |
| --- | --- | --- | --- |
| Native startup | Supported | 1 | Start offline without setup or sign-in. |
| Library, autosave and recovery | Supported | 1 | Pass the persistence checks below. |
| Core editing and navigation | Supported | 1 | Create and edit text, undo, redo, pan and zoom. |
| [Local PDFs](interaction-model.md#pdf-viewing) | Implemented | — | Pick and drop a PDF, scroll, resize, close and reopen at the same passage. |
| Local images | Supported | 1 | Upload, move and reopen an image. |
| Whole-library ZIP export | Supported | 1 | Save and inspect an archive; cancel a separate export. |
| Browser GitHub Sync | Unsupported | 1 | No mediator session or GitHub API client. |
| Preferences and editing tools | Unverified | 2 | Restore appearance; edit Markdown, code, shapes, arrows and ink. |
| Keyboard, mouse and clipboard | Unverified | 2 | Exercise shortcuts, middle-button pan, object copy/paste and image paste. |
| External media and links | Unverified | 2 | Load remote media, activate a link and return to editing. |
| Find in canvas and outline | Unverified | 2 | Search, jump to a result and navigate the outline. |
| Remaining transfers | Unverified | 2 | Import JSON and ZIP into a fresh profile, export one canvas and cancel dialogs. |
| Shared canvas links | Unsupported | — | No link creation or native handling of incoming share routes. |
| User-selected folder mirror | Implemented | — | One-way updates from saved files; no watchers or reverse synchronization. |
| System Git publishing | Implemented | — | Manual commit and push; local remote tested. Desktop credential checks remain open. |
| Library-wide full-text search | Unsupported | — | No SQLite search index in this release. |

## Persistence acceptance checks

1. Create two canvases in different folders and an empty folder. Edit one
   canvas, add an image, pan and close immediately. Reopen and check the
   workspace and image. Verify only the changed document was autosaved.
2. Rename and move a canvas. Reopen it and check identity, order, contents and
   image resolution. Export the library and inspect the ZIP contents.
3. Fail a save during a switch and during close. Check that neither proceeds,
   retry successfully, then reopen. Interrupt a structural write and verify
   that no partial library change appears.
4. Open a corrupt library and attempt a concurrent launch separately. Verify
   that neither case replaces saved data or admits an unsafe second writer.

Additional edge-case checks are [deferred in the backlog](../backlog.md#verification).
