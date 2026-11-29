# Use raw.githubusercontent.com for public shareable canvas links

Status: proposed

Date: 2026-11-29

Related draft specification and plan:
[GitHub shareable links](../specs/github-shareable-links.md) and
[implementation plan](../plans/github-shareable-links.md).

## Context

Elseplane commits canvases to GitHub repositories using the root-relative folder tree defined in [ADR 0005](0005-folder-based-canvas-transfers.md): each canvas is a standalone `<path>/<name>.canvas.json` file whose local image references point to sibling `attachments/<id>.<ext>` files. [ADR 0009](0009-speed-up-github-canvas-transfers.md) builds on that layout with commit blob reuse and parallel raw blob reads for authenticated repository imports.

Public GitHub repositories can host shareable canvases without requiring visitors to sign in or Elseplane to operate a storage backend. A link opens one canvas that visitors can edit temporarily and download as a `.elseplane.zip`.

## Decision

**Serve public shareable links by fetching files directly from `raw.githubusercontent.com` in the viewer's browser.**

1. **Two-phase raw fetch (canvas first, then parallel attachments).** Because `raw.githubusercontent.com` serves one file per HTTP request and does not list directories, loading a shared canvas runs in two steps:

   * Fetch the single `.canvas.json` document from `https://raw.githubusercontent.com/{owner}/{repo}/{ref}/{path}` and decode it with the existing `CanvasDocument` decoder.

   * Extract its referenced sibling attachment paths using the existing `canvasAttachmentPaths` and `resolveAttachmentPath` helpers, then fetch each distinct attachment from `https://raw.githubusercontent.com/{owner}/{repo}/{ref}/{parent}/attachments/{file}` in parallel with a bounded concurrency cap of eight (matching ADR 0009).

2. **Why `raw.githubusercontent.com` instead of `api.github.com`.**

   * **Direct browser access:** The raw host is expected to allow cross-origin reads. Verify this from the deployed app’s origin before implementing the viewer flow; GitHub’s REST API CORS documentation does not cover the raw host.

   * **Avoids the 60 req/hr unauthenticated API ceiling:** Unauthenticated requests to `api.github.com` are limited to 60 requests per hour per IP ([GitHub REST API rate limits](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)). A single media-heavy canvas (such as the 30+ image canvases measured in ADR 0009) would exhaust that quota in one or two opens, or immediately on shared Wi-Fi/NAT. `raw.githubusercontent.com` does not consume the REST API quota and serves responses through GitHub's CDN (`Cache-Control: max-age=300`).

   * **Zero extra tree calls:** Because `.canvas.json` already lists every attachment path it needs, the viewer never needs to enumerate the repository tree.

   * **Progressive first paint:** The JSON document is small and renders text, shapes, and layout immediately while images stream in parallel.

3. **Use the repository's selected default branch for share links.** A link to `main` (or the repository's other default branch) stays the same across pushes as long as the branch and canvas path stay the same. Readers see published updates without the author having to send a new link. If the author moves or renames the canvas, the existing link still refers to the old path. Generating pinned links is deferred.

4. **Temporary editing without library writes.** Open the normal editor with an in-memory attachment store and no library persistence. Edits are local to the session, and ZIP download is the only way to keep them in this version.

5. **Public repositories and published paths only.** The unauthenticated fetch can read only publicly available files. Use the canvas’s matching published baseline for the copied path. Unpublished edits do not change the link.

## Alternatives

* **Unauthenticated `api.github.com` (Trees + Blobs):** Rejected because the 60 req/hr per-IP limit ([GitHub REST API rate limits](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)) is too small for canvases with dozens of images.

* **GitHub repository archive ZIP (`/archive/{ref}.zip` / `codeload.github.com`):** Rejected because browser probes in ADR 0009 showed GitHub archive responses do not grant CORS access to Elseplane's origin, and an archive downloads the entire repository rather than a single canvas.

* **Commit one `.elseplane.zip` per canvas in GitHub:** Rejected because storing binary ZIPs in Git breaks ADR 0009 blob reuse (forcing full re-uploads on every text edit), bloats Git history, removes readable JSON diffs, delays first paint until the full archive downloads and unzips, and hits GitHub's 100 MiB single-blob limit sooner.

* **GitHub Gists:** Rejected because anonymous gist creation was removed in 2018 ([GitHub Blog](https://github.blog/news-insights/product-news/deprecation-notice-removing-anonymous-gist-creation/)), Gists are flat (no `attachments/` directories), and Elseplane's GitHub App uses repository `Contents` permissions rather than the `gist` OAuth scope.

## Future paths (deferred)

The following upgrades are intentionally deferred so the initial share/export feature ships with zero backend changes, while keeping the URL and repository format compatible with them:

* **Cloudflare Worker edge-caching proxy and link previews:** Elseplane already deploys `elseplane.ruiny.de` via Cloudflare Workers (`wrangler.jsonc`), where the Free plan includes 100,000 requests/day ([Cloudflare Workers limits](https://developers.cloudflare.com/workers/platform/limits/)). If `raw.githubusercontent.com`'s undocumented burst throttling ([GitHub Community #160828](https://github.com/orgs/community/discussions/160828)) becomes an issue for high-traffic links, a thin Worker route can proxy and edge-cache immutable commit-SHA paths via Cloudflare's Cache API and inject OpenGraph metadata tags for Discord/Slack/social link unfurling.

* **Content-addressed SHA-256 attachment filenames:** Switching sibling attachments from UUIDs to 64-char lowercase hex SHA-256 filenames (`attachments/<sha256>.<ext>`) is deferred as a separate clean-break ADR. Because the share loader resolves whatever paths `.canvas.json` references, it requires no redesign when that migration lands—and once adopted, it will enable `immutable` forever-caching of attachments even on live branch links plus client-side `sha256(bytes) == filename` integrity verification.

* **Single-URL `.elseplane.zip` viewing:** Supporting arbitrary CORS-enabled `.elseplane.zip` URLs (e.g., hosted on GitHub Releases or R2) via the existing ZIP `TransferSource` adapter remains an optional future addition.

## Consequences

* Public share links and viewer-side `.elseplane.zip` exports work with zero server infrastructure, zero viewer sign-in, and no changes to the ADR 0005 repository layout.

* The document and images are separate requests against a moving branch. If the branch advances during loading, the browser may show the document and an image from different revisions. Accept this for the first version. Revisit resolving the branch to one commit per open if mixed versions become a problem; the public link can stay branch-based.

* Authenticated **Import from GitHub** and **Commit** remain on `api.github.com` because `raw.githubusercontent.com` is read-only, cannot list directories, and cannot access private repositories.

* Because `raw.githubusercontent.com` does not expose rate-limit headers or `ETag` via `Access-Control-Expose-Headers` and has undocumented burst throttling ([GitHub Community #160828](https://github.com/orgs/community/discussions/160828)), the client must handle `404`, `429`, network, and timeout failures cleanly without automatic retries, and must not mark branch-based attachment fetches as permanently immutable while attachments still use mutable UUID names.
