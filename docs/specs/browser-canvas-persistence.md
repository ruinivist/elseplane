# Browser canvas persistence

Status: accepted

## Scope

This specification covers local browser saves. [ADR 0007](../adr/0007-store-canvases-individually-in-indexeddb.md) records the storage decision, and [ADR 0018](../adr/0018-newest-window-saves-a-canvas.md) how several windows share a library. The [interaction model](interaction-model.md) and [transfer specification](folder-based-canvas-transfers.md) still govern editing, file switching, and transfers.

## Behavior

- Autosave writes only the canvas documents with completed edits to save. Editing one canvas does not serialize or rewrite any other canvas document. File selection, renaming, moving, and changes to GitHub tracking do not rewrite unchanged documents.
- Keep completed edits available for retry after a failed save. While the workspace is open, try again every 5 seconds until they are saved. A late save must not mark a newer edit saved. Save completed edits before switching canvases and before every file action; if the save fails, keep the current canvas open and change no files.
- Library changes that add, replace, or remove documents publish together with their library metadata after the local save succeeds. A failed save does not publish a partial library change. This guarantee does not cover attachment files: the existing attachment and transfer failure rules still apply.
- On reload, restore canvas IDs and contents, folder hierarchy and order, the canvas that this window had open, and saved GitHub tracking. Start a new library if IndexedDB has no saved library. Do not read or migrate the former `localStorage` library.
- Show the existing load failure if the file list cannot be read. Do not open or save a blank replacement.
- If only the canvas to open cannot be read, open another readable one and warn: **Could not open “Plan”. It is still in your files.** If none can be read, open a new empty canvas beside them. Never change or delete what cannot be read.
- Local saves and portable transfers use the same current canvas document
  schema. Schema changes do not change the browser storage layout or the
  transfer containers. Browser storage is not a backup; clearing site data
  can remove both documents and images.

### Several windows

One library can be open in several windows or tabs. Each canvas can be edited in one
of them, the one that opened it last. [Persistence](../arch/persistence.md#several-windows)
explains how a window finds out and what it stores.

| What happens | What people see |
| --- | --- |
| A newer window opens the same canvas | The older window covers it: **This canvas was opened in another window.** It offers **Choose canvas** and **Use here** |
| **Use here** | The canvas as it was last saved, now covered in the other window. Undo still works if nothing changed meanwhile |
| The newer window opens another canvas | The older window uncovers the canvas by itself |
| Another window deletes the canvas | **This canvas was deleted in another window.** The cover offers only **Choose canvas** |
| An import in another window replaces the canvas | The new content, with the message **This canvas was replaced in another window.** |
| The canvas is lost while this window has unsaved work | No cover. The window continues in a new canvas and says so: **This canvas was opened in another window. Your unsaved changes are in “Plan copy”.** It says *deleted* or *replaced* where that is the reason |
| A file or folder in Explorer was deleted elsewhere | Using it says **This no longer exists.**, and the list updates |
| A folder gained something that this window didn't show | Deleting it says **This folder changed in another window. Check it and delete it again.** Nothing is deleted |
| A canvas gets newer work while this window asks whether to delete it or its folder | The same message, for the canvas or the folder. Nothing is deleted |

- A new window opens the canvas that was opened last, in any window. It therefore
  covers the first window until one of them opens another canvas.
- Refreshing keeps a window's own canvas, and takes it back if it was covered. A
  duplicated tab opens the same canvas and covers the first tab.
- The copy is called “Plan copy”, then “Plan copy 2”, and sits beside the original, or
  outside all folders if the original's folder is gone. Undo starts afresh in it.
  If it can't be stored, it stays open and is tried again like any other save.
- A moved or zoomed view alone is not unsaved work and makes no copy.
- Names and folders changed in another window show at the latest when the person
  returns to this window or opens Explorer.
- Closing the newer window does not uncover the older one. **Use here** does.

The [interaction model](interaction-model.md#a-canvas-open-in-another-window) says how
the cover behaves.

## Acceptance criteria

- Create two canvases, edit one, and reload. The edit is restored and the other canvas document was not serialized or written during autosave.
- Rename or move a canvas, then reopen it. Its contents and ID are unchanged; image references still resolve according to the current move rules.
- Interrupt a save and verify edits remain available for retry. Load an unreadable IndexedDB library and verify the app reports an error without opening a blank replacement.
- Open one canvas in two windows and edit it in turns with **Use here**. Every edit is kept, in order.
- Type in one window and open the same canvas in another before the save. The typed work is in the original or in a copy.
- Rename, move and create files in two windows. Both changes are kept, and a name that is already taken is refused.
