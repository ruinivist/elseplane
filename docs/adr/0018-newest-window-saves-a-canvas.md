# Let the newest window save a canvas

Status: accepted; implemented

Date: 2027-01-01

## Context

A browser can show one library in several windows or tabs. Each window keeps its
open canvas in memory and saves it on its own. Two windows with the same canvas
would therefore overwrite each other's work, and a window can't know whether
another one is asleep, closed or crashed.

## Decision

Only one window at a time may save a canvas: the one that opened it last.

- **Opening a canvas stores a claim.** A claim is a new random token, kept beside the
  canvas in the same database. It replaces the claim of any other window.
- **Every save checks the claim** in the same transaction that writes. If the token is
  another one, nothing is written. Each opening gets a new token, so an old claim
  never becomes valid again, even if its window gets the canvas back.
- **File actions need no claim.** Each reads the latest list, changes it and writes it
  in one transaction. Deleting or replacing a canvas also removes its claim.
- **A message between windows is empty.** It only means "look again". The window then
  reads the list and its claim. Focus, returning to the page and opening the file
  picker do the same, so a lost message delays the news but can't cause a wrong save.
- **Unsaved work is never thrown away and never asked about.** If a window loses its
  canvas with unsaved work, that work becomes a new canvas beside the original. Nobody
  can choose between "mine" and "theirs" without seeing both.

[Persistence](../arch/persistence.md#several-windows) explains the rules, and the
[browser specification](../specs/browser-canvas-persistence.md#several-windows) says
what people see. Linux has one window. It shares the code, but nothing takes its
claims away.

## What was measured

A small prototype ran in Chromium 158 and Firefox 137, with a shorter run in
Firefox 161.

| Question | Result |
| --- | --- |
| A late save against another window that opens the canvas | 900 races. Each late save was either loaded by the new window or refused |
| Typing while another window takes the canvas | 180 times with 2,028 typed marks. All were in the original or the copy |
| How soon the older window knows | 0.5 to 3 ms in the median, 7 ms at most |
| A frozen or crashed tab (Chromium) | It doesn't hold up the new window. A late save of the frozen one is refused |
| The browser's back/forward cache | Pages come back alive and find out that they lost the canvas |
| Cost with 200 canvases of 22 KB | Reading the list and the claim takes up to 2 ms. Reading every canvas takes 20 to 118 ms, and decoding them 52 to 210 ms |

## Alternatives

- **Web Locks:** a lock and a save are two separate steps, so a late save still needs a
  check inside its transaction. With that check, a lock is a second answer that can
  disagree: when two windows opened at once, lock and claim named different winners
  in up to 7 of 60 rounds. Web Locks are also missing on plain `http://` addresses.
  They do fit [attachments](../specs/attachment-paths.md#attachments), where a window
  only has to wait for a short write to end.
- **Messages with content,** such as "I have this canvas now" or the document itself:
  a message can arrive late or not at all, so a window could act on something that is
  no longer true.
- **The first window keeps the canvas:** a crashed or forgotten tab would block it.
- **One claim per window instead of per opening:** a slow save from before the canvas
  was lost would be accepted after the window got it back, and overwrite newer work.

## Consequences

- No action has to lock the whole app. Every write is checked against what is stored,
  so files, import and export keep working while a GitHub commit runs.
- Closing or crashing the newer window doesn't uncover the older one. **Use here** does.
- Work typed in the last moments before another window takes the canvas, or while
  saving fails, ends up in a copy. The copy starts with an empty Undo history.
- Refreshing a covered window takes the canvas back, because that makes it the newest.
- Safari has not been tried. If it dropped a message, the older window would find out
  later, and work typed until then would become a copy.

## Supersedes

The revision checks in [ADR 0005](0005-folder-based-canvas-transfers.md),
[ADR 0007](0007-store-canvases-individually-in-indexeddb.md) and
[ADR 0013](0013-desktop-sqlite-persistence.md), and the transfer lock of the
workspace in ADR 0005.
