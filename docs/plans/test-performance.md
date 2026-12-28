# Faster CI test feedback

Status: active. Local migration verified; CI measurements pending.

Baseline: 2026-12-25

Minimize the time from workflow creation to the last required test result on
pull requests. Compare each change against the previous baseline. Keep the
same behavior and failure cases covered. Measure deployment separately.

## Baseline

| Measurement | Local | GitHub Actions |
|---|---:|---:|
| VM suite | 4s | Not run in the historical sample |
| Chrome test command | 5m 55s | 13m 33s median |
| Workflow creation to test result | — | 14m 23s median |
| Full workflow including deployment | — | 17m 42s median |

The local figures come from one run of each suite for `6293912`. The
[Makefile](../../Makefile) selected 8 VM files (32 passed) and 80 Chrome
files (947 passed, 4 skipped). The four skips covered disabled theme and surface
style settings. Those tests have since been deleted.

The CI figures come from six successful pushes on 2026-12-03 and 2026-12-07,
before native storage and the suite split. Chrome took 11m 13s to 17m 08s.
The [last successful run in that sample](https://github.com/ruinivist/elseplane/actions/runs/47856613089)
reported 947 passes and 4 skips. Exclude the later SQLite compilation failure
from runtime comparisons: it never ran the suite.

The [workflow](../../.github/workflows/deploy.yml) runs VM and Chrome jobs in
parallel. The first split at `6293912` excluded VM-only files from Chrome
before compilation so Flutter would not import native SQLite code. No CI
timings were available for that intermediate revision.

**Hypothesis:** compiling and running portable tests in Chrome costs more than
running them on the Flutter VM. The historical CI and local runs used different
revisions and environments. Their timing difference does not establish the
cause. A local comparison of the same 62 document, transfer codec and widget
tests took 18.5s in Chrome and 3.0s on the VM, including compilation and
startup. This supports moving portable tests but does not predict CI time.

## Local results

| Suite | Files | Passed | Skipped | Elapsed |
|---|---:|---:|---:|---:|
| `make test-vm` | 83 | 936 | 0 | 35.7s |
| `make test-web` | 10 | 43 | 4 | 29.2s |

One sequential run took about 65s, down from 359s. All 983 test names matched
after normalizing runtime differences in number formatting and object IDs.
Splitting mixed files added five test files. No file ran in both suites.

## Test selection

| Suite | What belongs here | Examples |
|---|---|---|
| Portable VM | Default for tests that need no real platform service | Document validation, transfer codecs, geometry, editor history and widget interactions |
| VM only | Tests that inspect repository files or require VM APIs | Architecture boundaries and demo asset checks |
| Native desktop | Tests that exercise real desktop storage or lifecycle behavior | SQLite reopen and recovery, attachment files, workspace close and retry |
| Chrome | Tests that depend on browser behavior or verify critical web integration | IndexedDB, JavaScript interop, browser file selection, web rendering and workspace startup |

Keep `make test-vm`, `make test-web` and `make test-js` as the required Ubuntu
jobs on pull requests and pushes to `main`. Changes limited to `docs/` or root
Markdown files skip the workflow. The VM job includes native tests on Linux.
Keep `make test` for all three locally. The web build runs alongside the tests,
and deployment waits for every job.

Use `@TestOn('browser')` for the Chrome suite and keep `@TestOn('vm')` for
genuine VM restrictions. Unannotated files
run on the VM by default. Select files before invoking Flutter, not by test
name or runtime skips. Every file must belong to exactly one required job.

Keep browser assertions in Chrome even when the rest of a file can move.
For example, Chrome checks the rendered glass shadow, while the VM checks
menu interactions. Use in-memory stores for unrelated widget tests, not for
tests of browser persistence.

## Implementation plan

- [x] Separate document and transfer logic from real web and native stores.
- [x] Move portable editor and UI cases to the VM. Keep browser paste events,
  arrow-key forwarding, font downloads and web rendering in Chrome.
- [x] Isolate web preferences, routing and GitHub browser behavior. Remove
  incidental web preference registration from other tests.
- [x] Switch file selection, run both suites and compare test names and skips.
- [ ] Measure queue time, setup, each job, the slowest files and total runner
  minutes after rollout. Revert selection and dependent test moves together
  if coverage or reliability regresses.
- [x] Raise VM concurrency to the runner's four cores with `-j4`. Flutter
  defaults to two. On four local cores the suite fell from 102s to 68s, and
  `-j6` was no faster. Confirm the gain in CI.
- [ ] Tune only the slower job after measuring that change.
   If one suite consistently determines when results are ready, compare one
   runner with two Flutter shards of that suite. Include repeated setup and
   compilation in the comparison. Keep sharding only if the speedup is
   repeatable and worth the extra runner minutes. Require every shard before
   deployment.

Desktop builds and desktop integration jobs are outside this split.

## Verification

Repeat the baseline measurements over at least five comparable successful
CI runs after each rollout. Compare medians and ranges, not the sum of parallel
jobs. Report the change in runner minutes and any new failures or retries
alongside the feedback time. Record local `make test-vm` and `make test-web`
times separately. Continue while changes produce repeatable gains that justify
their cost and complexity. Record the remaining bottleneck when gains level off.
