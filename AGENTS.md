# Project guidance

- Elseplane is an infinite-canvas app in active development; backward
  compatibility is not required yet.
- Required before changing the project: read [the documentation map](docs/README.md)
  and relevant local `AGENTS.md`. Before structural changes, read
  [ownership and allowed dependencies](docs/arch/ownership.md); before behavior
  changes, read the accepted [interaction model](docs/specs/interaction-model.md).
  These contracts are mandatory, not optional background reading. Use the
  [architecture overview](docs/arch/README.md) for system context and read other
  architecture documents when the task touches their responsibilities. Plans,
  research, and archived notes do not override the accepted contracts.
- Prefer coherent root-cause changes over local patches. Validate input at
  trust boundaries and preserve error handling that prevents data loss.
- We own `infinite_lazy_grid`; suggest changes there when its behavior belongs
  to that library. We maintain a `flutter_markdown_plus` fork: use its exposed
  styling API first, and suggest a fork change when rendering mechanics require
  it.
- Use dependencies available across Flutter platforms. Build and verify web
  and Linux. Follow the [Linux plan](docs/plans/linux-desktop.md) for native
  checks and the hands-on checkpoint before Milestone 2.
- Test behavior and failure boundaries, not theme-token values. Run focused
  tests that cover the behavior affected by the change. For browser tests, use
  `CHROME_EXECUTABLE=/usr/bin/chromium flutter test --platform chrome <test-file>`.
  Use `make test-vm` for files marked with `@TestOn('vm')` on its own line,
  `CHROME_EXECUTABLE=/usr/bin/chromium make test-web` for the remaining files,
  or `CHROME_EXECUTABLE=/usr/bin/chromium make test` for both. An unfiltered
  Chrome run tries to compile native SQLite tests.
  Run the full Chrome suite when focused tests can't cover the likely impact
  or when explicitly requested, not as a routine pre-commit step. For code
  changes, use `flutter analyze` and `make build`. Styling and
  refactoring changes that don't affect behavior can skip tests;
  documentation-only changes need link and diff checks.
- Tests must assert desired positive and negative behavior (where relevant, as
  the negative set can otherwise be infinite), never preserve known bugs as
  expected outcomes. Otherwise, future agents may mistake the broken behavior
  for intended behavior and preserve the bug. Deferred bugs belong in the backlog.

## Commit messages

- Use lowercase Conventional Commit subjects (`type: description`), 4–6 words
  total.
- Leave a blank line after the subject and include a body in every commit.
  Explain the problem, how the change addresses it and any relevant findings.
  Aim for 2–3 lines. Use up to 10 lines when more context is needed.

## Debugging

- For an owned Flutter debug run, use the
  [`elseplane-debug` skill](.agents/skills/elseplane-debug/SKILL.md). Delegate
  browser testing to one worker at a time with exclusive browser control. The
  lead owns scope, coordination, cleanup, and final assessment.
- For release-mode visual checks that do not need sign-in, run
  `make build`, serve `build/web` with a local HTTP server bound to
  `127.0.0.1`, and open it in an isolated `agent-browser` session.
- Before interacting or recording, wait for `#startup-loader` to disappear and
  verify the canvas controls are visible. The browser's page-load event can
  fire before Flutter paints its first frame. If startup times out, capture
  console errors and failed requests before closing the browser.
