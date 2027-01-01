# Sync

Connects the library to a place outside the app. `github/` does it on web and
`publishing/` mirrors the library to a folder, with Git if wanted, on Linux.

**Belongs here:** everything about one of these places, including its settings
and messages. `sync.dart` holds what the app knows about any of them.

**Goes elsewhere:** the portable file tree, which is in `project/`, and where a
canvas was last committed, which the `library/` stores.
