# Documentation

This is the sole map and writing guide for project documentation. Read it first,
then read the authority relevant to the work. Do not create a separate
`documentation.md` or empty category folders.

## Map and authority

- [Test performance](plans/test-performance.md) records the VM and Chrome
  split, local timings, and the remaining CI measurements.
  The [completed test cleanup](archive/test-cleanup.md) records what the suite
  dropped, strengthened and added.
- [Architecture](arch/README.md) is the accepted ownership and
  dependency contract. Its detail is split into
  [ownership](arch/ownership.md), [editor lifecycles](arch/editor-lifecycles.md),
  [persistence](arch/persistence.md), and [UI](arch/ui.md).
- [Theme guide](arch/theme.md) sets how to choose colors, text styles, sizes, icons and
  shared widgets. Read it before changing anything visible.
- [Architecture map](architecture.md) shows the current code in diagrams and
  lists where boundaries blur. It describes the code and is not a contract.
- [ADR 0015](adr/0015-provider-for-shared-widget-state.md) sets how widgets find
  shared objects with Provider and how to keep rebuilds precise.
- [ADR 0016](adr/0016-one-gesture-per-press.md) sets how the canvas follows a
  press. The [gesture guide](../lib/canvas/editor/gestures/AGENTS.md) says what to
  use for a new drag, click, handle or tool.
- [Interaction model](specs/interaction-model.md) is the accepted product
  behavior contract. The accepted [asynchronous edit decision](adr/0001-cancel-unfinished-pastes.md),
  [canvas document and media decision](adr/0002-separate-documents-and-media.md),
  [media link cards decision](adr/0003-media-link-cards-without-embeds.md), and
  [folder-based transfer decision](adr/0005-folder-based-canvas-transfers.md)
  record their rationale and consequences. ADR 0002 remains accepted for
  document/media separation; its transfer and replacement-import portions are
  superseded by ADR 0005.
- **Implemented:** one selection state for the canvas. The
  [selecting and typing rules](specs/interaction-model.md#selecting-and-typing)
  define it, with an [acceptance list](specs/interaction-model.md#selection-acceptance-checks).
  The [completed plan](archive/one-selection.md) records the change.
- **Implemented:** the same behavior across all canvas tools. The
  interaction model holds the rules, the owner's
  [principles](specs/interaction-model.md#principles) and what was
  [decided against](specs/interaction-model.md#decided-against). The
  [completed plan](archive/canvas-consistency.md) records the change.
- [GitHub sync UX](specs/github-sync-ux.md) covers Sync settings and
  the canvas title's uncommitted-changes marker and commit action.
- **Linux Milestone 1 verified:** [Desktop support](specs/desktop-support.md)
  defines Linux behavior and tracks feature readiness. [ADR 0013](adr/0013-desktop-sqlite-persistence.md)
  selects SQLite for desktop libraries. The [Linux plan](plans/linux-desktop.md)
  covers implementation and verification.
- **Implemented on Linux:** [Native Git publishing](adr/0014-native-git-publishing.md)
  keeps SQLite authoritative. The [specification](specs/native-git-publishing.md)
  covers the optional folder mirror and manual Git publishing. The
  [plan](plans/native-git-publishing.md) starts with Linux.
- **Proposed:** [ADR 0012: use raw GitHub URLs for public shareable canvas links](adr/0012-github-raw-shareable-links.md),
  with a [draft specification](specs/github-shareable-links.md) and
  [implementation plan](plans/github-shareable-links.md).
- **Implemented:** [PDF viewing in Media](specs/interaction-model.md#pdf-viewing)
  covers local PDFs on web and Linux. The [verification record](archive/pdf-media.md)
  covers rendering, reading position, transfers and desktop checks.
- [Frames](specs/frames.md) defines
  flat named frames, `autoFrame` membership, locking, and Outline navigation.
  The [implementation plan](plans/frames.md) covers editor changes, the v11
  rollout, and verification.
- [Arrow attachments](specs/arrow-attachments.md) defines how
  arrows connect to blocks. The [implementation plan](plans/arrow-attachments.md)
  covers geometry, editor changes, and verification.
- [Notifications](specs/notifications.md) defines workspace feedback cards.
  The [implementation plan](plans/notifications.md) covers the pilot and rollout.
- [Surface animations](specs/surface-animations.md) defines shared Glass and
  Solid motion for dialogs and the floating media URL editor.
- **Implemented on web:** [Find in canvas](specs/find-in-canvas.md) defines
  current-canvas search and jump behavior. The
  [implementation plan](plans/find-in-canvas.md) covers the session index,
  keyboard handling, and viewport navigation.
- [Canvas viewport restoration](specs/canvas-viewport-restoration.md)
  stores pan and zoom in the canvas document for browser saves, ZIP exports,
  and GitHub commits.
- [Canvas Outline](specs/canvas-outline.md) defines the hand-ordered table of
  contents for Text blocks and frames. The [implementation plan](plans/canvas-outline.md)
  covers implementation, verification, and rollout of the v10 format.
- [ADR 0011: use Squadron for background
  workers](adr/0011-use-squadron-for-background-workers.md) defines the implemented
  shared build setup and feature ownership. Find is the first adopter.
- **Deferred:** [canvas input delegation ADR 0004](adr/0004-delegate-canvas-input-behavior.md)
  and its [migration plan](plans/input-delegation.md). They remain proposals;
  accepted architecture and behavior remain authoritative until the ADR is
  accepted.
- **Accepted target; caller adoption implemented; final integration pending:** [folder-based canvas transfer
  specification](specs/folder-based-canvas-transfers.md), [architecture
  design](arch/folder-based-canvas-transfers-design.md), and [ADR
  0005](adr/0005-folder-based-canvas-transfers.md). The aligned interaction,
  persistence, ownership, and editor-lifecycle contracts govern the target.
  Parent-aware caller adoption is implemented. The [active plan](plans/folder-based-canvas-transfers.md)
  tracks final integration, automated checks, and required reviews.
- **Accepted, storage foundation only:** [root-relative attachment path
  specification](specs/attachment-paths.md) and [ADR 0006](adr/0006-path-aware-attachment-store.md).
  These remain the byte-store contract; parent-aware caller adoption and import
  publication are accepted by ADR 0005 and implemented.
- **Implemented:** [ADR 0007: store canvases
  individually in IndexedDB](adr/0007-store-canvases-individually-in-indexeddb.md).
  The [browser canvas persistence specification](specs/browser-canvas-persistence.md)
  defines local save and load behavior. The [completed plan](archive/browser-canvas-persistence.md)
  defines the architecture and worker split.
- **Declined:** [ADR 0008: simplify glass at overview zoom](adr/0008-simplify-glass-at-overview-zoom.md).
  Replaced by [ADR 0010: skip blur on clear canvas backdrops](adr/0010-skip-blur-on-clear-canvas-backdrops.md).
- **Implemented:** the
  [selective canvas glass specification](specs/selective-canvas-glass.md)
  covers text, code, link cards, and inline media URL cards. The
  [completed plan](archive/selective-canvas-glass.md) links validation
  of the text and code implementation.
- [Selective canvas updates](specs/selective-canvas-updates.md)
  defines which element content updates after an editor change. The
  [implementation plan](plans/selective-canvas-updates.md) covers notification
  ownership and drag verification.
- **Implemented:** the [canvas text styling plan](archive/canvas-text-styling.md)
  covers font size for Text blocks and typography for shape labels.
- **Proposed:** [ADR 0009: speed up GitHub canvas transfers](adr/0009-speed-up-github-canvas-transfers.md),
  with a [draft specification](specs/github-transfer-performance.md), a
  [commit blob reuse plan](plans/github-commit-blob-reuse.md), and a
  [parallel blob import plan](plans/github-parallel-blob-import.md).
- [Backlog](backlog.md) contains reported defects, proposals, and open
  verification. Entries are not accepted behavior or architecture.
- [Plans](plans/) track active work and its checks; they do not
  override architecture or accepted specifications. Completed plans belong in
  [archive](archive/).
  The [editable canvas during commit plan](plans/editable-canvas-during-commit.md)
  tracks separating canvas input from the transfer interlock.
  The [active GitHub repository selection plan](plans/github-repository-selection.md)
  tracks GitHub App authorization, repository selection, and empty-repository
  rejection; live discovery and integration checks remain pending.
  The [themes plan](plans/themes.md) covers a consistent UI, design tokens, a theme
  guide, named themes and canvas colors that follow the theme.
- [Playbooks](playbooks/) contain practical setup and development commands,
  including [local GitHub App setup](playbooks/github-setup.md) and
  [Docker self-hosting](Self-hosting.md).
- [Research](research/) contains time-bound investigations and source evidence;
  findings are not confirmed defects or requirements unless accepted elsewhere.
  [Extensions](research/extensions.md) explains the focus on optional built-in
  features and when to revisit third-party plugins.
  [Canvas pan performance](research/canvas-pan-performance.md) records the
  low-zoom benchmarks and remaining rendering suspects.
  [Linux rendering performance](research/linux-rendering-performance.md)
  records the 165 Hz display test, Flutter's 60 Hz scheduling target and
  upstream work on frame pacing.
  [Web renderer selection](research/web-renderer-selection.md) records browser
  startup results, the Firefox raster worker and panning regression check,
  and the Sync flash check with Dot grid enabled.
  [Button styling](research/button-styling.md) records the Settings, explorer,
  and GitHub visual comparisons and the selected changes.
  [GitHub client-side commit latency](research/github-client-commit-latency.md)
  records per-operation request counts, the 5-step REST floor, and client-only
  optimization tradeoffs.
  [Editor input and command modularity](research/editor-input-and-command-modularity.md)
  records why object duplication spanned 15 files and the recommended
  incremental refactors while keeping ADR 0004 deferred.
  [Theme review](research/theme-review.html) shows the approved look of each item in
  the themes plan, before and after. Open it in a browser.
  The theme audit behind it covers [hardcoded values](research/theme-audit/1-hardcoded.md),
  [inconsistencies](research/theme-audit/2-inconsistency.md),
  [widget reuse](research/theme-audit/3-reuse.md),
  [theme architecture](research/theme-audit/4-architecture.md),
  [canvas content and startup](research/theme-audit/5-content-startup.md) and the
  [design direction](research/theme-audit/6-design-direction.md). The plan and theme guide
  win where they differ.
- [Artifacts](artifacts/) holds screenshot boards linked from research entries.
- [Archive](archive/) preserves superseded notes and completed work for history.

## Required reading

- Every task: this map and any relevant nested `AGENTS.md`.
- Structural or ownership changes: architecture overview and affected detail
  documents.
- Interaction changes: accepted interaction model and relevant ADRs.
- Migration work: architecture, behavior authority, and the active plan.
- Documentation changes: this guide and the document being changed.

When authorities conflict, accepted architecture and specifications govern;
plans, research, backlog entries, and archived notes cannot silently change
them. Update the authority when an accepted contract changes.

## Naming and lifecycle

Use lowercase kebab-case filenames, except `README.md` and `AGENTS.md`. Keep
links and local asset references relative to their owning document. Keep
supporting files beside their research or group screenshot boards by topic
under `artifacts/`. Update references when names or locations change. Create a
file or folder only when it has content and a current purpose.

Move ideas to the backlog for triage. Promote accepted behavior or ownership
rules to a specification or architecture document, recording consequential
choices as ADRs. Keep active checklists in plans; move completed histories to
the archive. Keep dated or revision-specific evidence in research and link
actionable follow-up from the backlog. Remove finished backlog entries rather
than preserving duplicate checklists.

## Small document templates

Documentation effort follows ambiguity and risk. Not every change needs a spec,
plan, or ADR. For substantial changes, include a design section in the plan when
needed; a separate design document is not required. Use only applicable headings;
omit empty sections.

**Architecture**

```md
# <responsibility>

## Ownership
## Boundaries
## Lifecycle or correctness rules
```

**Specification**

```md
# <behavior>

Status: accepted

## Scope
## Acceptance criteria
## Behavior
```

**ADR**

```md
# <decision>

Status: proposed | accepted | superseded
Date: YYYY-MM-DD

## Context
## Decision
## Alternatives
## Consequences
```

**Plan**

```md
# <migration>

Status: active | complete
## Scope
## Checklist
## Verification
```

**Research**

```md
# <question>

Reviewed: <date or revision>
## Scope and method
## Findings
## Limits
```

**Playbook**

```md
# <task>

## Prerequisites
## Commands
```

**Backlog entry**

Keep three sections in `backlog.md`: `Bugs` for broken behavior, `Improvements`
for proposed features, UX changes, refactoring, and maintenance, and
`Verification` for specific unanswered questions or outstanding checks. Order
entries by priority within each section. Bugs must distinguish `reported` from
`confirmed`; confirmation requires reproducible evidence against the accepted
contract. Improvements are proposals, not requirements. Verification entries
state what to check and what resolves the question.

Use a short entry with the problem, optional evidence, and next step. Add a
stable ID only when another document needs to reference it. Link to active
plans instead of duplicating their checklists; small fixes need no plan. Remove
completed entries after capturing any lasting conclusions in their proper home.

```md
- **<title>:** <problem>. Evidence: <optional>. Next: <action>.
```
