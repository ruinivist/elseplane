# GitHub client-side commit latency

Reviewed: 2026-12-27 (baseline `cbeca8c`; updated after `9e06d43`)

## Scope and method

Source and documentation review of Elseplane's browser-to-GitHub sync flow:

- Implementation: [github_api.dart](../../lib/sync/github/github_api.dart),
  [github_controller.dart](../../lib/sync/github/github_controller.dart),
  [github_sync.dart](../../lib/sync/github/github_sync.dart),
  [canvas_transfer.dart](../../lib/project/canvas_transfer.dart), and
  [workspace.dart](../../lib/app/workspace.dart).
- Contracts and decisions:
  [folder-based canvas transfers](../specs/folder-based-canvas-transfers.md#github-checkpoints),
  [GitHub sync UX](../specs/github-sync-ux.md),
  [interaction model](../specs/interaction-model.md#github-canvas-transfers),
  [folder-based transfer design](../arch/folder-based-canvas-transfers-design.md),
  [ADR 0005](../adr/0005-folder-based-canvas-transfers.md), and
  [ADR 0009](../adr/0009-speed-up-github-canvas-transfers.md).
- External API behavior checked against GitHub REST and GraphQL documentation
  (commit-ish trees, inline `POST /git/trees` `content`, `createCommitOnBranch`,
  and secondary rate limits on mutative `POST` requests).

No live network benchmarks were run for this review. All timings are expressed
as HTTP request counts and sequential round trips (RTTs).

## Findings

### Current state (after `9e06d43`)

Warm text-only commits now make **5 sequential GitHub requests** (down from
10):

1. `GET /repos/{owner}/{repo}/git/ref/heads/{branch}` *(+`GET /branches?per_page=1` only on 404/409)*
2. `GET /repos/{owner}/{repo}/git/trees/{commitSha}?recursive=1`
3. `POST /repos/{owner}/{repo}/git/trees` *(inline UTF-8 `.canvas.json` `content`; new binary images upload via `POST /git/blobs` first, once per distinct SHA)*
4. `POST /repos/{owner}/{repo}/git/commits`
5. `PATCH /repos/{owner}/{repo}/git/refs/heads/{branch}` (`force: false`)

Implemented in `9e06d43`:

- **In-memory session/token cache:** caches `{token, account, reuseUntil}` using
  `expires_in` minus a 60-second safety margin, skips caching when `expires_in`
  is absent or within the margin, deduplicates concurrent fetches, and clears on
  `logout()`, mediator `401`, or a matching-token GitHub `401`.
- **Single-fetch session restore:** `restoreSession` calls
  `POST /oauth/github/token` and `GET /user` once each, publishing the verified
  account via `onAccount` (notifying only when state actually changes).
- **No per-transfer preflight:** `readRepository` and `commitTransfer` dropped
  redundant `GET /user` and installation repo pagination (kept on selection,
  refresh, and fresh token fetches). Warm imports now make `2 + D` requests
  (`~2 + ceil(D / 8)` RTT waves).
- **Direct tree fetch by commit SHA:** `_snapshot` calls
  `GET /git/trees/{commitSha}?recursive=1` without `GET /git/commits/{sha}`.
- **Inline canvas JSON + new-blob dedup:** new UTF-8 `.canvas.json` files go
  inline as `content` in `POST /git/trees` (non-UTF-8 falls back to
  `_createBlob`), and uploaded blob SHAs are added to `existingBlobs`.

Still open / deferred:

- Import still downloads unreferenced `attachments/*` files before filtering.
- Uploading multiple *new* binary images during one commit is still sequential.
- GraphQL `createCommitOnBranch`, `PUT /contents/{path}`, and server-side relay
  are not implemented.
- `_pendingSession` still shares `_DiscoveryDeadline` across concurrent direct
  `GitHubApi` callers (not an issue while `GitHubController.busy` serializes
  calls).

### Baseline request counts (`cbeca8c`)

Variables: `i` = installation pages (`per_page=100`), `R` = total repository
pages across all installations, `p` = page containing the selected repository
(`>= 1`), `D` = distinct blob SHAs across all `.canvas.json` and
`attachments/*` files in the repo, `N` = packaged files in the current canvas
whose Git blob SHA-1 is not already in the captured tree.

| Operation | HTTP requests | Serial RTTs | Typical (`p = 1`) |
|---|---:|---:|---|
| Connect (`startAuthorization`) | `1` | `1` | **1** (`POST /oauth/github/start` on mediator) |
| Logout (`logout`) | `1` | `1` | **1** (`POST /session/logout` on mediator) |
| Restore session (`restoreSession`) | `4 + i + R` | `4 + i + R` | **6** min (fetches token and `/user` twice) |
| Refresh repos (`discoverRepositories`) | `2 + i + R` | `2 + i + R` | **4** min |
| Select repo (`resolveRepository`) | `3 + p` | `3 + p` | **4** (+1 on 404/409 branch check) |
| Import repo (`readRepository` + `decodeTransfer`) | `5 + p + D` | `~5 + p + ceil(D / 8)` | **46** requests, **~11** RTT waves (`D = 40`) |
| Commit canvas (`commitTransfer`) | `8 + p + N` | `8 + p + N` | **9** (0 new blobs), **10** (text-only), **15** (text + 5 new images) |

Notes on current implementation:

- **ADR 0009 is already implemented in code** even though it is still marked
  `proposed`: commits reuse matching regular blobs anywhere in the captured
  tree via local SHA-1, and imports fetch distinct raw blobs with up to 8
  concurrent requests ([workspace.dart:405](../../lib/app/workspace.dart#L405),
  [github_api.dart:289-292](../../lib/sync/github/github_api.dart#L289-L292),
  [github_api.dart:316-326](../../lib/sync/github/github_api.dart#L316-L326)).
- **Every transfer repeats a serial preflight:** `_currentToken` hits the
  mediator, then `_verifyTransferDestination` calls `GET /user` and paginates
  `GET /user/installations/{id}/repositories` until it finds the repo
  ([github_api.dart:816-898](../../lib/sync/github/github_api.dart#L816-L898)).
- **`restoreSession` duplicates auth calls:** `account()` and
  `discoverRepositories()` each call `POST /oauth/github/token` and `GET /user`
  back to back ([github_controller.dart:29-36](../../lib/sync/github/github_controller.dart#L29-L36),
  [github_api.dart:194-210](../../lib/sync/github/github_api.dart#L194-L210)).
- **Blob uploads are strictly sequential:** `_createBlob` runs inside a `for`
  loop using base64 JSON, and newly returned SHAs are not added back to
  `existingBlobs` ([github_api.dart:321-326](../../lib/sync/github/github_api.dart#L321-L326)).
  Identical *new* blobs at multiple paths in one commit would be uploaded twice.
- **Import reads unreferenced attachments:** `decodeTransfer` downloads every
  `.canvas.json` and `attachments/*` file in the repository and filters
  `referencedImages` only afterward
  ([canvas_transfer.dart:262-325](../../lib/project/canvas_transfer.dart#L262-L325)).

### Baseline commit sequence (`cbeca8c`, 10 RTTs for a text-only edit)

1. `POST /oauth/github/token` *(mediator)*
2. `GET /user`
3. `GET /user/installations/{installationId}/repositories?per_page=100&page=1..p`
4. `GET /repos/{owner}/{repo}/git/ref/heads/{branch}` *(+`GET /branches?per_page=1` only on 404/409)*
5. `GET /repos/{owner}/{repo}/git/commits/{commitSha}` *(read solely for `tree.sha`)*
6. `GET /repos/{owner}/{repo}/git/trees/{treeSha}?recursive=1`
7. `POST /repos/{owner}/{repo}/git/blobs` × `N` *(base64 JSON, sequential; skipped on SHA-1 match)*
8. `POST /repos/{owner}/{repo}/git/trees` *(with `base_tree`)*
9. `POST /repos/{owner}/{repo}/git/commits`
10. `PATCH /repos/{owner}/{repo}/git/refs/heads/{branch}` (`force: false`)

### Client-side commit improvements

#### Low-risk REST reductions (no contract break)

These three changes cut a text-only commit from **10 → 7 RTTs** while keeping
every accepted preflight, conflict, and blob-reuse guarantee:

1. **Cache the access token in memory (`-1 RTT`, `-2` on restore).**
   `_currentToken` already parses and validates `expires_in` from the mediator
   response and then discards it
   ([github_api.dart:829](../../lib/sync/github/github_api.dart#L829)). Store
   `{token, expiresAt}` in memory with a short safety buffer (for example,
   60 s), skip caching when `expires_in` is omitted, clear on `logout()` and
   `401`, and deduplicate concurrent token fetches. The current spec keeps
   tokens in memory and forbids an *authorization* cache; it does not require
   refetching the token from the mediator on every call.
2. **Skip `GET /git/commits/{commitSha}` (`-1 RTT`).**
   GitHub's `GET /repos/{owner}/{repo}/git/trees/{tree_sha}?recursive=1`
   accepts a commit SHA directly, returning the root tree SHA and entries in
   one call.
3. **Inline UTF-8 `.canvas.json` in `POST /git/trees` (`-1 RTT` on text-only edits).**
   Passing `content` instead of `sha` on a tree entry tells GitHub to write the
   blob server-side as part of creating the tree. Binary images still require
   `POST /git/blobs`, and very large text payloads are still better sent as
   blobs.

#### Relaxing per-transfer preflight checks (`-(1 + p)` RTTs, contract change)

`_verifyTransferDestination` runs two checks before every import and commit:

- **`GET /user`:** verifies `account.id == destination.accountId` to catch the
  mediator's cookie session switching to another account in another tab.
  **Low-cost alternative:** run `GET /user` only when fetching a *new* token
  from the mediator (restore, expiry, or after `401`), not on every transfer.
- **`GET /user/installations/{id}/repositories?per_page=100&page=1..p`:**
  confirms membership in that specific GitHub App installation, catches
  owner/name renames or transfers, checks `default_branch == destination.branch`,
  and checks `canPull`, `canPush`, `archived`, and `disabled` before uploading.

GitHub enforces auth, repo access, write permissions, and archived/disabled
status server-side regardless. Dropping the installation scan on transfer changes
two UX behaviors:

- A renamed, archived, disabled, or revoked repo fails later with a 403/404
  during the transfer instead of the custom preflight message.
- If the default branch changes on GitHub while the old branch still exists, a
  commit writes to the old branch name until the next refresh or reload.

**Middle ground:** replace the paginated installation scan with a single
`GET /repos/{owner}/{repo}` (**1 fixed RTT** regardless of repo count). That
keeps rename, default-branch, permission, and archived/disabled checks, dropping
only verification of *which* installation ID granted access.

Both options require updating
[folder-based canvas transfers](../specs/folder-based-canvas-transfers.md#github-checkpoints),
which currently mandates fresh per-transfer account and selected-installation
checks.

#### Resulting 5-step REST floor (text-only edit)

With token caching, skipping `GET /git/commits/{sha}`, inlining `.canvas.json`,
and dropping per-transfer preflight checks:

1. `GET /repos/{owner}/{repo}/git/ref/heads/{branch}` — returns current
   `commitSha` for step 4's `parents`. On 404/409 only, calls
   `GET /repos/{owner}/{repo}/branches?per_page=1` to distinguish a genuinely
   empty repository (`[]`) from a missing/renamed default branch; adds 0 RTTs in
   the normal case.
2. `GET /repos/{owner}/{repo}/git/trees/{commitSha}?recursive=1` — returns root
   `treeSha` (`base_tree`) and all entries for conflict validation and SHA-1
   blob reuse. Must stay **sequential after step 1** so `base_tree` and
   `parents` come from the same commit (fetching `git/trees/{branch}` in
   parallel with `git/ref` risks silently reverting a concurrent commit).
   *(New binary images whose SHA was absent upload here via `POST /git/blobs`,
   adding 1 request per new image.)*
3. `POST /repos/{owner}/{repo}/git/trees` — applies deltas onto `base_tree`
   (reused/uploaded `sha` or inline `.canvas.json` `content`); returns new
   `treeSha`.
4. `POST /repos/{owner}/{repo}/git/commits` — creates commit pointing to new
   `treeSha` with `parents: [oldCommitSha]`; returns new `commitSha` and URL.
   Branch tip has not moved yet.
5. `PATCH /repos/{owner}/{repo}/git/refs/heads/{branch}` (`force: false`) —
   moves branch tip if fast-forward; returns 409/422 on concurrent push.

#### Additional client-side options evaluated

| Option | Text-only RTTs | Viability and tradeoffs |
|---|---:|---|
| **Current REST** | `10` *(p = 1)* | Baseline. Keeps every existing guarantee. |
| **Safe REST tweaks** *(cache token, skip commit GET, inline JSON)* | `7` *(p = 1)* | Smallest change; zero contract or safety regressions. |
| **REST + `GET /repos/{owner}/{repo}`** | `6` | Keeps rename, branch, permission, and status checks in 1 fixed RTT. Drops selected-installation check. |
| **REST + drop transfer preflight** *(current, `9e06d43`)* | `5` *(+M new images)* | Floor for one unified atomic REST model with blob reuse and upfront conflict checks. |
| **Concurrent `POST /git/blobs`** | `5 + ceil(M / k)` | Only helps when multiple *new* images upload at once. Use a small cap (e.g., 2–4); GitHub's secondary rate limit guidance warns against bursting concurrent mutative `POST`s. |
| **GraphQL `createCommitOnBranch`** | `2` *(`expectedHeadOid` + mutation)* | Closest to "deltas in one request" (supports CORS, GitHub App user tokens, signed commits, small files bundled together). **Catches:** base64 adds ~33% payload size, GraphQL enforces a ~10 s timeout and tight request payload limits (bad fit for Elseplane's 10 MiB image / 140 MiB transfer caps), cannot reference existing blob SHAs in `additions`, supports regular/executable files only (no symlinks/submodules), and skipping the tree fetch loses upfront collision checks and cross-path reuse. |
| **REST `PUT /contents/{path}`** | `2` *(`GET` SHA + `PUT` base64)* | Works *only* for a single-file text edit; multi-file changes produce separate non-atomic commits. |
| **Server-side commit relay** *(out of scope for client-only)* | `1` browser RTT | Low CPU, but reverses the token-only mediator boundary and incurs ~2× image bandwidth plus temporary buffering, rate-limit, and timeout handling on the server. |

### Alternatives previously recorded in accepted docs

From [ADR 0005](../adr/0005-folder-based-canvas-transfers.md#alternatives) and
[ADR 0009](../adr/0009-speed-up-github-canvas-transfers.md#alternatives):

- **Single-file Contents endpoint:** rejected for general commits because
  document and attachment updates would not be atomic in one commit.
- **Parallel blob uploads:** deferred by ADR 0009 until post-reuse uploads are
  measured.
- **Single repository archive (ZIP):** private ZIP worked outside the browser,
  but the direct browser probe failed; public archive responses allowed GitHub's
  render origin rather than the app's origin; relaying through the mediator
  violated its token-only role.
- **Shallow Git clone (Smart HTTP):** GitHub's Smart HTTP endpoint did not grant
  CORS access to the app's origin in the public check.
- **Shared rate-limit cooldown / automatic retries / transport fallbacks:**
  rejected to prevent duplicate commits on uncertain `PATCH` outcomes and avoid
  shared mutable cooldown state across concurrent or stale responses.

### Implementation status

- [x] Token cache via `expires_in` (60 s margin), concurrent-fetch dedup, and
  stale-safe `401` invalidation (`9e06d43`).
- [x] Deduplicate token + `GET /user` during `restoreSession` and skip
  redundant `onAccount` notifications on refresh (`9e06d43`).
- [x] Skip `GET /git/commits/{sha}` by passing `commitSha` directly to
  `GET /git/trees/{commitSha}?recursive=1` (`9e06d43`).
- [x] Inline UTF-8 `.canvas.json` in `POST /git/trees` and record newly created
  blob SHAs in `existingBlobs` (`9e06d43`).
- [x] Drop per-transfer `GET /user` and installation repo pagination and update
  [folder-based canvas transfers](../specs/folder-based-canvas-transfers.md#github-checkpoints)
  (`9e06d43`).
- [ ] Measure remaining commit latency on real multi-image commits before
  adding bounded `POST /git/blobs` concurrency (2–4) or a GraphQL small-delta
  fast path.
- [ ] Confirm in the separate Go mediator repo whether `expires_in` is always
  returned and how token rotation/revocation is handled.

## Limits

- Static analysis only; no real-world latency timings were collected for each
  hop or payload size.
- The separate Go mediator repository was not inspected, so confirm before
  implementing token caching whether it always returns `expires_in` and how it
  handles token rotation or revocation.
- Exact practical payload thresholds for `POST /git/trees` inline `content` and
  GraphQL `createCommitOnBranch` (within GitHub's ~10 s timeout) were not tested
  live against GitHub from the browser.
- This document evaluates client-only commit improvements; server-side relay is
  included only for comparison.
