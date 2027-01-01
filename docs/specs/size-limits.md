# Size limits

Status: accepted

## Scope

This is the only place that sets how large files and transfers may be. Other
documents link here instead of repeating the numbers. The
[transfer specification](folder-based-canvas-transfers.md) defines what moves,
and [GitHub shareable links](github-shareable-links.md) defines shared canvases.

## Limits

| What | Limit | Checked when |
| --- | --- | --- |
| One image or PDF | 40 MB (40,000,000 bytes) | Adding, storing, reading, importing, exporting and syncing |
| One canvas opened from a shared link | 250 MB, document and distinct attachments together | Downloading |
| The `.canvas.json` file from a shared link | 32 MiB | Downloading |
| Any other `.canvas.json` file | 100 MiB | Importing and exporting |

The file limit is the same on every platform, so a file added on desktop can
sync from web.

There is no limit on the size of a canvas, a library, a ZIP or a GitHub import.
GitHub applies [its own limits](https://docs.github.com/en/repositories/creating-and-managing-repositories/repository-limits)
to commits and pushes, including 100 MiB per file.

## Why these limits

- **Files:** Web sync uploads each file in one GitHub API request. GitHub
  documents no size limit for it, but [one project measured](https://github.com/fullsend-ai/fullsend/issues/10326)
  rejections above roughly 42 MB, before base64 encoding. A larger file would
  block its whole canvas from syncing, so reject it when it is added.
- **`.canvas.json` files:** They hold text and layout. Images and PDFs are
  separate files with their own limit, so they don't count here. 100 MiB is
  GitHub's own limit for one file.
- **Shared links:** The files come from someone else, and opening a link
  downloads them without asking.
- **Everything else:** It is the user's own data. A total limit would stop them
  from exporting or importing a library whose canvases are all valid.

## Memory

A ZIP can come from someone else, and a tiny one can expand to many gigabytes.
Import unpacks only canvases and the files they use, never anything else in the
ZIP. It unpacks one at a time, first to check them all and then to save them, so
a damaged ZIP is rejected before anything is saved.

The ZIP itself, exports, commits and GitHub imports are still held in memory. A
very large one can run out of memory instead of showing an error. This leaves
the saved library unaffected.

## Timeouts

- **Downloads:** fail after 15 seconds without any data, however large the file
  is or how much has arrived.
- **Uploads:** show no progress, so they get 15 seconds plus one second for every
  100 kB. A stalled 40 MB upload can take about nine minutes to fail.
- **Repository discovery:** also has a 60-second overall deadline.

A request that times out is aborted, so it does not compete with a retry.

## Acceptance criteria

- A 40 MB image or PDF can be added, exported, imported and synced. One byte
  more is rejected when it is added, with an error that states the limit.
- A library of valid canvases exports and imports at any total size that fits
  in memory, including a ZIP over 4 GiB or 65,535 entries.
- A damaged file that a canvas uses rejects the import before anything is saved. An
  oversized one is [skipped and listed](folder-based-canvas-transfers.md#skipped-files).
  Files that no canvas uses are never unpacked.
- A shared canvas over 250 MB stops downloading with an error that states the
  limit.
- A large transfer on a slow connection can take longer than 15 seconds. A
  stalled download or small request fails after 15 seconds.
