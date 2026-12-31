# Publish desktop libraries with native Git

Status: accepted; implemented on Linux

Date: 2026-12-27

Current limits are in [size limits](../specs/size-limits.md). Numbers below are
the ones in force when this was decided.

## Context

Desktop users can already have a Git repository, an author identity and
credentials configured outside Elseplane. The web GitHub integration instead
uses a mediator, browser cookies and an authorization redirect. Reproducing
that session on desktop would still tie publishing to one provider.

## Decision

Keep [SQLite and private media](0013-desktop-sqlite-persistence.md) authoritative.
On Linux, macOS and Windows, offer one optional folder mirror. Publish the
whole saved library after successful local saves, using the unpacked
[portable tree](0005-folder-based-canvas-transfers.md). A plain folder needs
no Git installation.

Publish incrementally, one file at a time. Share the ZIP export format,
not its in-memory archive preparation or 140 MiB total limit. Refresh
referenced attachments when their stored bytes change, even if a related
metadata save fails. Never publish the failed document changes. Track
per-file checksums privately. Pause on external changes and require explicit
confirmation before overwriting them.

For Git publishing, select an existing local working tree in Settings.
Write the same mirror under `Elseplane/` and run the installed Git executable
only for Git operations. Use the repository's branch, upstream, author and
credential configuration. A manual **Commit & Push** publishes the verified
mirror. Never commit the database, private media store or publishing state.
Do not implement a desktop GitHub session or change web GitHub Sync.

Support an ordinary branch with one unambiguous upstream. Commit the
verified index without path arguments, then verify the resulting commit.
Release the workspace before pushing that exact commit in the background.
Closing Settings does not stop the push. Closing the app never waits for
the push; the local commit survives and the user can retry after restart.

Publication goes one way. Never pull, watch for incoming edits, merge or use
the mirror for recovery. Users bring work back through explicit import.
Local editing and saving must work even if the destination, Git or the
network is unavailable.

## Alternatives

- **Open the checkout as the library.** This removes a copy, but makes
  external edits and partial multi-file updates part of normal workspace
  recovery. It gives up the transaction boundary in ADR 0013.
- **Port the web GitHub client.** This requires native authorization and
  session handling and excludes other Git hosts.
- **Commit on every save.** Autosave frequency makes poor history and gives
  the user no opportunity to review what leaves the machine.

## Consequences

The mirror costs disk space and can lag behind local saves. Elseplane needs
private records of what it wrote to distinguish stale output from external
changes. It does not need a second editable library or a merge engine.
Git tracks files, not empty folders. A push publishes branch history, not
just the paths in the new commit. Users must trust their chosen repository,
including its hooks, filters and credential helpers.

See the [behavior specification](../specs/native-git-publishing.md) and
[implementation plan](../plans/native-git-publishing.md). Linux comes first;
this decision does not change the original Linux release gates.
