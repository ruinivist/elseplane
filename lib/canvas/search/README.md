# Search

The index behind Find in canvas. A background worker holds the text of the open
canvas, and a client keeps it in step with the session.

**Belongs here:** what text is searchable, matching, and talking to the worker.

**Goes elsewhere:** the Find dialog, the order of results and jumping to one
(`view/`).

The worker is compiled on its own, so the service must not import app code.
Run `make workers` after changing the service.
