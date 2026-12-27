# Editor input and command modularity

Reviewed: 2026-12-27 (at `2b1dcee` plus uncommitted `Ctrl/Cmd+D` and `Alt/Option`-drag duplication changes)

## Scope and method

Assessed why adding object duplication (`Ctrl/Cmd+D` and `Alt/Option`-drag) touched 15 files across the editor, and whether a more modular structure would reduce the blast radius of similar canvas features (nudge, align, paste in place, new drag modifiers, new movable elements). Read-only review of the accepted architecture contracts ([ownership](../arch/ownership.md), [editor lifecycles](../arch/editor-lifecycles.md), [ADR 0004](../adr/0004-delegate-canvas-input-behavior.md)), the full duplication patch, and surrounding callers in `lib/canvas/editor/`.

## Findings

### 1. Breakdown of why duplication touched 15 files

- **Essential cross-boundary changes (9 files):** 2 product specs (`docs/specs/interaction-model.md`, `docs/specs/frames.md`), 5 test files, `web/index.html` (browser bookmark suppression, which Flutter key handling cannot replace on its own), and `element_cloning.dart` / `canvas_clipboard.dart` (good extraction that shrank clipboard by moving reusable cloning out).
- **Avoidable architectural coupling (6 files):** `canvas_input.dart`, `canvas_shortcuts.dart`, `editor_session.dart`, `canvas_view.dart`, and the follow-up bug fix in `media_element_view.dart` (where `media-panel-drag-strip` omitted `onControlPointerDown`).

### 2. Concrete sources of friction

1. **Every element hand-assembles the movement protocol.**
   [CanvasView](../../lib/canvas/editor/canvas_view.dart) threads independent `onMove`, `onChangeEnd`, and `onControlPointerDown` callbacks to each element view:
   - `TextMarkdownPreview` (`text_markdown_preview.dart:118`), `ShapeElementView` (`shape_element_view.dart:130`), `FrameElementView` (`frame_element_view.dart:141`), `PenElementView` (`pen_element_view.dart:57`), and `MediaElementView` (`media_element_view.dart:410, 662`) each repeat pointer-delta tracking via `onPanUpdate`.
   - `CodeElementView` (`code_element_view.dart:79`) tracks raw pointers to preserve native text selection.
   - `ElementTransformControls` (`element_transform_controls.dart:59`) and `media-panel-drag-strip` (`media_element_view.dart:630-653`) independently assemble immediate `canvasDragGestures` recognizers.
   - Arrows move centrally inside `CanvasInput`.
   - **Concrete symptom:** forgetting to wrap `media-panel-drag-strip` in `onControlPointerDown` let sub-slop `Alt`-jitter duplicate immediately, deactivate the empty Media block, unmount the drag strip mid-drag, and skip frame-drop adoption.

2. **`CanvasInput` acts as a command implementation layer.**
   `CanvasShortcuts` (`canvas_shortcuts.dart:183`) calls `input.duplicate()`, making `CanvasInput` own target resolution, cloning, placement, insertion, selection, drag retargeting, and ordering policy. Meanwhile, Arrange, Delete, Wrap, and clipboard commands are wired separately in `CanvasView`. There is no single home for selection commands.

3. **History grouping leaks through low-level flags.**
   `Alt`-drag callers must coordinate `EditorSession.insert(..., finish: false)`, `EditorSession.move(..., promote: false)`, and drag-end `finishOperation()`. Because `EditorSession.finishOperation` (`editor_session.dart:197`) also notifies `CanvasInput` (which can abort a live gesture at `canvas_input.dart:323`), getting the ordering wrong silently splits undo steps or cancels drags.

4. **`CanvasView` has grown to 2,588 lines and threads duplicate callbacks.**
   Each new consumer receives its own callbacks through `CanvasView`'s session setup — for example, `_resolveArrow` (`canvas_view.dart:1471`) is passed independently to both `CanvasInput` and `CanvasClipboard`.

### 3. Recommended incremental direction

Keep [ADR 0004](../adr/0004-delegate-canvas-input-behavior.md) deferred — its full input-delegation migration introduces unproven callback-ordering and completion-contract risks that duplication alone does not justify. Instead, apply four small, incremental steps that fit [ownership](../arch/ownership.md) and [editor lifecycles](../arch/editor-lifecycles.md):

1. **Unify move surfaces first:** extend existing `CanvasPressScope`, `CanvasBodyGesture` (`canvas_press.dart:8, 30`), and `CanvasInputTarget` (`canvas_input.dart:727`) with a shared movable-body gesture and move-handle binding that owns press role (`control`), slop, screen deltas, completion, and cancellation. Keep Code's native selection handling and arrow hit testing specialized, feeding into the same movement path.
2. **Encapsulate copy-move history in `EditorSession`:** expose named operations for inserting selected copies and starting a copy-move instead of leaking `finish: false` and `promote: false` to gesture callers. Preserve the distinction between history grouping and rollback (canceling an `Alt`-drag keeps the moved copy while skipping frame adoption).
3. **Introduce a small `SelectionCommands` helper with the next selection feature** (such as nudge or align): direct methods (no command bus or registry) shared by `CanvasShortcuts`, context menus, and `CanvasInput`, keeping `EditorSession` as sole document writer.
4. **Shrink `CanvasView` incrementally:** extract a presentation-owned layout and arrow-resolution query interface shared across editor operations, plus element-view binding helpers.

```text
Keyboard shortcuts ─────┐
Context menus ──────────┼── SelectionCommands ─── EditorSession
                        │          │                    │
Element drag surfaces   │     Element cloning      EditorHistory
        │               │          │
    CanvasInput ────────┘     Layout queries
                                   │
                               CanvasView
```

Under this layout, typical production changes (excluding tests and docs) narrow to:

| Feature | Likely production files |
| --- | --- |
| Nudge selection | Shortcut + `SelectionCommands` |
| Align selection | `SelectionCommands` + geometry + triggering UI |
| Paste in place | Clipboard placement policy + shortcut |
| Another drag modifier | Shared movement handling + relevant command |
| New movable element | Element view reusing the shared movement binding |

## Limits

- Read-only architectural assessment; no refactoring prototype, benchmarks, or runtime gesture-ordering verification were performed.
- File-count estimates exclude tests, documentation, and platform-specific browser/OS handlers (such as `web/index.html`).
- Main risk of implementing these refactors is preserving Flutter gesture-arena ordering, active-control lifetimes, and single-step undo boundaries.
