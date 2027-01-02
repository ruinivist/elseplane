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
- If a test on stored data fails (`test/support/stored_data.dart`), the stored
  format changed. People have real canvases in it, so stop and ask.
- Prefer coherent root-cause changes over local patches. Validate input at
  trust boundaries and preserve error handling that prevents data loss.
- Before adding or changing anything visible, read the
  [theme guide](docs/arch/theme.md). It covers colors, text, sizes, icons and
  shared widgets.
- We own `infinite_lazy_grid`; suggest changes there when its behavior belongs
  to that library. We maintain a `flutter_markdown_plus` fork: use its exposed
  styling API first, and suggest a fork change when rendering mechanics require
  it.
- Use dependencies available across Flutter platforms. Build and verify web
  and Linux. Follow the [Linux plan](docs/plans/linux-desktop.md) for native
  checks and the hands-on checkpoint before Milestone 2.
- Test behavior and failure boundaries, not theme-token values. Run focused
  tests that cover the behavior affected by the change. Run portable tests
  with `flutter test <test-file>` on the VM. For browser tests, use
  `CHROME_EXECUTABLE=/usr/bin/chromium flutter test --platform chrome <test-file>`.
  Put cases that require browser APIs or behavior in separate files marked
  with `@TestOn('browser')` on its own line above `library;`. Only those files
  run in `CHROME_EXECUTABLE=/usr/bin/chromium make test-web`. All other files
  run in `make test-vm`, including native storage tests. `make test-js` checks
  the inline scripts in `web/index.html` and needs Node. Use
  `CHROME_EXECUTABLE=/usr/bin/chromium make test` for all three. Select files
  before compilation so Chrome never imports native SQLite code. Run
  `make test-tools` after changing the `elseplane-debug` scripts, and
  `make test-lints` after changing `tool/theme_lints`.
  Run the full Chrome suite when focused tests can't cover the likely impact
  or when explicitly requested, not as a routine pre-commit step. For code
  changes, use `flutter analyze` and `make build`. Styling and
  refactoring changes that don't affect behavior can skip tests;
  documentation-only changes need link and diff checks.
- Tests must assert desired positive and negative behavior (where relevant, as
  the negative set can otherwise be infinite), never preserve known bugs as
  expected outcomes. Otherwise, future agents may mistake the broken behavior
  for intended behavior and preserve the bug. Deferred bugs belong in the backlog.

## Where code belongs

Before adding an import between folders or a new folder, check the folder's
`README.md`, [ownership](docs/arch/ownership.md), the
[architecture](docs/arch/README.md) and the [decisions](docs/adr/).

- Put code with whoever already owns that data or rule. Don't copy the rule.
- If a folder would learn about something it didn't need before, pass it in from
  above instead.
- If `test/architecture` fails, move the code. Never loosen or work around the
  test.
- If the boundary itself seems wrong, suggest a change with your reasons and
  wait for the owner's yes. [Existing exceptions](docs/arch/ownership.md#exceptions)
  don't justify new ones.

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
