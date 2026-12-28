# Test cleanup

Status: complete, 2026-12-28

Baseline: `474f181`

## Goal

Make every test prove what its name says, remove tests that add no protection,
and cover failure cases the accepted specs already require. Two independent
reviews of the suite fed the plan.

## Result

| | Before | After |
|---|---:|---:|
| Dart test lines | 36,147 | 32,876 |
| VM tests | 1,071 | 1,076 |
| Browser tests | 44, plus 4 skipped | 40 |

Most of the reduction is shared setup and merged cases, not lost behavior. An
independent check compared line coverage of `lib/` before and after (93.13% and
93.67%, VM suite only), then broke the app in 24 ways to compare the old and new
tests. It found three small losses: undoing a shape or arrow placement, closing
the title path when the pointer leaves, and highlighting inside template
strings. All three are covered again.

## What changed

- **Weak tests:** group arrangement expected the same order from different
  commands, publishing checks accepted any exception, and several storage
  rejections were caught by a different guard than the one they named. Each now
  checks one defect and its specific failure.
- **Wrong expectations:** checks that dragging "preserves layers" contradicted
  the [interaction model](../specs/interaction-model.md) and could never fail.
- **New coverage:** Overwrite mirror, Not now and Retry push; Git
  authentication, offline and diverged-history messages; a push that races
  another commit; Find reporting Search unavailable; unsafe clipboard folders;
  notification durations.
- **Shared support:** general fakes and matchers live in `test/support/` and
  `test/canvas/test_helpers.dart`. Fakes that model one failure stay beside
  their test.
- **Suites:** `make test-js` covers the inline script in `web/index.html` and
  runs in `make test` and CI. `make test-tools` covers the debug scripts.
- **App code:** `GitHubApi` takes an optional clock and `SettingsDialog` an
  optional build SHA. Neither changes behavior.

## Decisions

1. The four skipped appearance tests are deleted. Write new ones when those
   settings ship.
2. `githubImportPromptPending` is removed without a migration. See
   [Persistence](../arch/persistence.md).
3. Ctrl/Cmd-click on a resize handle or arrow point toggles selection.

## Follow-up

- The cleanup exposed two app bugs, both about failed saves. They are in the
  [backlog](../backlog.md#bugs), with the test overrides to remove once fixed.
- The ZIP reader has two checks that no test can distinguish, because other
  checks reject the same input: the header-count comparison and the length half
  of the damaged-entry check.
