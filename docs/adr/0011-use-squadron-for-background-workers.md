# Use Squadron for background workers

Status: accepted; shared build setup implemented. Find integration is in progress.

## Context

Find in canvas needs to index and search text without interrupting pan, zoom, or typing. A frame-sliced loop still runs on the Flutter UI thread, and one large string operation can take longer than its slice. Dart `async` and Flutter `compute()` do not move CPU work to another thread on web. Elseplane ships a WebAssembly Flutter build and needs the same worker interface to work on native platforms.

## Decision

Use [Squadron](https://pub.dev/packages/squadron) for work that needs to run off the UI thread. Squadron uses browser Web Workers on web and isolates on native platforms. Use [`squadron_builder`](https://pub.dev/packages/squadron_builder) to generate typed worker bindings. The [Find implementation plan](../plans/find-in-canvas.md) is the first adoption.

Share the worker generation and web build steps. Each feature owns its service, inputs and outputs, worker lifetime, and failure handling. Workers run pure Dart and accept only the data they need; they do not receive widgets, editor or storage controllers, credentials, or authority to publish changes. The caller remains responsible for validating results against its live state before acting.

Start with one worker for each active feature lifetime that needs one. Do not add an app-wide scheduler, pool, worker registry at runtime, or wrapper around Squadron. Keep both the JavaScript and WebAssembly worker artifacts in the web build so Flutter's JavaScript fallback can also use a real worker. Do not silently fall back to UI-thread execution when a worker cannot start.

Future uses, including GitHub transfer work, can reuse the build setup and define their own services. This decision does not move any existing GitHub work or change transfer ownership, persistence, or failure handling.

## Alternatives

- **Frame-sliced work on the UI thread:** avoids a dependency but still competes with input and painting. It does not meet Find's responsiveness requirement.
- **Raw Web Workers and native isolates:** run work off-thread but require separate platform entry points and hand-written message plumbing.
- **`isolate_manager`:** supports Web Workers and native isolates, but its documented fallback uses `Future` or `Stream` when a web worker is unavailable. Squadron's generated service interface is the preferred fit for a stateful, feature-owned worker.

## Consequences

The build must generate bindings and compile and ship worker entry points. Worker startup and message transfer add overhead, and workers hold data in separate memory. Send only changed fields and compact results where possible. Off-thread execution does not guarantee smooth frames: verify message transfer and result rendering on real browsers as part of feature rollout. Native API support is a design constraint; the first rollout builds and verifies web only.

Squadron 7.4.5 does not expose a worker handle before startup finishes. Find reports **Search unavailable** after a ten-second deadline for startup, updates, or queries and stops a worker that connects late. If a browser worker loads but never completes startup or reports an error, it can remain alive until the tab closes. Retired sessions cannot publish results. Accept this limitation rather than adding a separate worker launcher.
