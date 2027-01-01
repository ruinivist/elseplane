# GitHub sync UX

Status: accepted

## Sync settings

When GitHub is configured, **Sync** appears between **Canvas** and **About** in Settings. Show **Connect GitHub** when signed out. Authorization returns to Sync, which shows the account and repository controls once verified.

Use filled actions for **Connect GitHub** and **Import from GitHub**. Keep the
existing secondary treatment for logout, retry, and management controls.

```text
Canvas  | GitHub
[Sync]  | Connected as @yourname                  [ Log out ]
About   |
        | Repository
        | [ yourname/canvases v ] [ refresh icon ]
        | Private / Default branch: main
        |
        | Manage GitHub access ▾   [ Import from GitHub ]
```

- Use a searchable dropdown with **Choose repository** as its empty state. Selecting a repository explicitly confirms the choice. Save it after validation. Show its visibility and default branch as plain text below the dropdown.
- Put an icon-only **Refresh repositories** button next to the dropdown. Use the label for its tooltip and accessible name. Show refresh progress and errors inline.
- **Log out** ends the Elseplane session directly and returns to **Connect GitHub**. Keep the saved repository for the same account when it reconnects. Show a retry inline if logout fails.
- With existing installations, **Manage GitHub access** opens a themed menu
  below the button when it fits. Keep the button highlighted while the menu
  is open. List one **Manage \<account>** action per installation, then a
  divider and **Install on another account**. Both actions close the menu and
  open GitHub in a new tab. Escape or clicking outside dismisses the menu
  without opening GitHub. With no installations, the button opens the GitHub
  install page directly, without a dropdown.
- **Import from GitHub** uses the selected repository. Selecting a repository
  does not start an import; the user starts it with this action. Import and
  Commit use the default branch saved at selection. If refresh or reload detects
  a new default branch, require reselection before transferring.
- GitHub does one thing at a time. During a commit, the other GitHub controls in Sync
  are disabled. Editing, files, local import and export keep working.
- The selected repository belongs to the library, so it applies in every window.

## Import

**Import from GitHub** opens one dialog over Sync. Use the same dialog whether
or not any local canvases would be replaced. Clicking outside never dismisses
it. Importing a [file](interaction-model.md#canvas-files) uses it too,
[with a few differences](#importing-a-file).

```text
1. PREPARING — cancellable
+------------------------------------------------------+
| Import from GitHub                              [X]  |
| owner/canvases · main                                |
|                                                      |
| (spinner) Preparing import…                          |
|                                           [ Cancel ] |
+------------------------------------------------------+

2. CONFIRM — cancellable
+------------------------------------------------------+
| Import from GitHub                              [X]  |
| owner/canvases · main                                |
|                                                      |
| 3 canvases ready to import.                          |
|                                                      |
| Will replace 1 local canvas:                         |
|   Untitled.canvas.json                               |
|                       [ Cancel ]  [ Import canvases ]|
+------------------------------------------------------+

3. SAVING — not cancellable
+------------------------------------------------------+
| Import from GitHub                     [X disabled]  |
| owner/canvases · main                                |
|                                                      |
| (spinner) Saving canvases…                           |
+------------------------------------------------------+

4. RESULT — dismissible
+------------------------------------------------------+
| Import from GitHub                              [X]  |
|                                                      |
| Imported 3 canvases.                                 |
|                                             [ Done ] |
+------------------------------------------------------+
```

1. **Preparing.** Show the selected repository and branch, a spinner with
   **Preparing import…**, and **Cancel**. Cancel, Close, or Escape returns to
   Sync immediately. Canceling stops further import reads and leaves local
   canvases and images untouched. An in-flight request may finish, but its
   result is ignored and must not block the workspace or affect a later import.
2. **Confirm.** Show how many canvases are ready to import. If any local canvases
   would be replaced, show their count and paths. Let long lists scroll without moving the
   buttons. Cancel, Close, or Escape returns to Sync without import writes.
   **Import canvases** starts saving, with or without replacements. If another window
   changed what would be replaced by then, the dialog returns here with the new list and
   says **Your canvases changed in the meantime. Check the import again.**
3. **Saving.** Keep the dialog open. Show a spinner with **Saving canvases…**,
   remove **Cancel**, and visibly disable Close. Escape does nothing. The user
   cannot dismiss the dialog once saving starts.
4. **Result.** Show **Imported 1 canvas.** or **Imported N canvases.** on success,
   without a replacement count or list, then
   [what was skipped](folder-based-canvas-transfers.md#skipped-files). If nothing can be
   imported or preparation fails, go straight to the result without confirmation. On
   failure, explain what failed. If saving had started, also say that the canvases were not saved.
   **Done**, Close, or Escape
   returns to Sync.

Do not focus an action automatically when the dialog opens or changes phase.
Keep normal keyboard traversal so users can Tab to an action and activate it.

### Importing a file

- The file is picked first. Canceling the picker shows nothing.
- The dialog is called **Import from file** and shows the file name in place of the
  repository and branch.
- It asks only if local canvases would be replaced, or if they changed since the question.
  Settings closes after a successful import.

## Uncommitted changes

Append `*` to the current canvas title when the signed-in account has a selected repository and the canvas differs from its baseline or has no baseline for that account, repository, and branch. This includes existing canvases on first connection. The title's accessible label includes **Uncommitted changes**.

The app compares the canvas path and document content using local data. A stored picture never changes, so the app doesn't compare pictures. If a picture was missing when the canvas was committed and arrives later, the marker doesn't show it. If an import had to rename a picture, the canvas differs from GitHub and shows the marker. Content includes stacking order, background, and outline. Panning or zooming alone does not show the marker, though a commit still saves the current view. Undoing or otherwise returning to the committed content clears it, including after a reload. Successful GitHub imports establish baselines for the imported versions. Local autosave keeps the marker visible while the canvas differs from its baseline. A confirmed commit clears it when the commit includes the current changes. Keep the marker visible if you cancel, the commit fails or remains unconfirmed, or you edit the canvas after the snapshot is taken.

## Commit the current canvas

```text
At rest       some new*
Hover/focus   some new*  [ Commit ]
```

- Clicking or tapping the title, including the asterisk and the padding before the button, opens the canvas explorer. If the title is clipped, its tooltip shows the full path and sits clear of the title and **Commit**.
- Hover over the title or move keyboard focus into the title area to reveal **Commit**. The button appears beside the title when it fits and directly below when it needs its own row. The title stays in place and the button stays visible while the pointer or focus moves onto it.
- On touch-only browsers, show **Commit** whenever committing is available. **Commit** opens the dialog with the selected repository and branch and asks for a commit message before publishing the current canvas.
- The commit holds the canvas as it is when the message is submitted, including a
  picture that finished loading behind the dialog. If another window changed the canvas
  meanwhile, nothing is committed: **Nothing was committed, because this canvas may have
  changed in another window. Check it and commit again.** Later edits, renames and imports are not part of the commit and
  never change what the baseline records.
  If the canvas is deleted meanwhile, the commit still finishes, without a baseline.
- A canvas that [another window has](browser-canvas-persistence.md#several-windows)
  can't be committed here.
- Use a single-line commit message field. Long messages scroll horizontally to
  keep the caret visible, and pasted line breaks are removed.
- In the commit dialog, emphasize the submit **Commit** action and keep Cancel secondary.

If the branch already holds the exact files, the app creates no commit, shows
**Already up to date on GitHub.** and records the baseline.

Confirmed commits show a success notification without an action. If saving the
local baseline fails, show both outcomes in a persistent warning without
retrying the remote write. An uncertain result shows **Check GitHub** and warns
that submitting again may create a duplicate commit.

Repository eligibility and commit behavior follow the [GitHub canvas transfer contract](interaction-model.md#github-canvas-transfers).
