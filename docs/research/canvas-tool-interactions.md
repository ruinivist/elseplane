# Where canvas tools behave differently

Reviewed 2026-12-29 at `96234df` (combining three independent passes: Codex at
`6f62571`, Gemini Helium XHigh, and Claude Opus 5.6 High).

## Status

Checked against the code at `31c0db0` on 2026-12-29, after the
[selection rework](../archive/one-selection.md). The entries below keep their
original findings, so their line links and session names may be out of date.

| Entry | Status | What is left |
| --- | --- | --- |
| B1, B2, B5, B7, B8, B9, B17, D4, U7 | **Fixed** | Nothing |
| B15 | **Mostly fixed** | Options keep the field open. Choosing the current Text value again still splits the typing into two undo steps |
| D5 | **Partly fixed** | Ctrl-click and single-click rules are settled. Frame Delete and Cut still differ, and tool choices still use Undo |
| D6 | **Partly fixed** | New, pasted and duplicated objects are all selected, and pen strokes select like the rest. The other gaps remain |
| U2 | **Partly fixed** | Lock is a normal button. Arrange and Delete are not |
| B3 | Open, next | Clicks, Ctrl-click and the Eraser need one shared hit test. Also in the [backlog](../backlog.md#bugs) |
| B4, B6, B10 to B14, B16, B18 to B20 | Open | As described |
| D1, D2, D3 | Open | As described, except that shape label and Text options now both keep the field open |
| U1, U3, U4, U5, U8, U9 | Open | As described |
| U6 | Leave as is | One rule would add code for little benefit |
| U10 | Not rechecked | A list of small gaps |

## Original summary

**Start with what can be deleted or lost.** Losing focus inside an open Code,
Text, or Media field lets Delete remove the whole block. Drawing a Shape or
Arrow keeps an older selection aimed at Delete. Eraser and Ctrl-click hit empty
ellipse corners and hidden title strips. Continuous color and width drags fill
the 50-step Undo buffer.

**Then align shared controls and decide product rules.** Title tabs, Lock,
Escape, width units, color alpha, and Shape labels vs Text blocks diverge in
ways users notice immediately; several of those differences are accepted by
current specs and need a product call before changing behavior.

## Scope and method

Compared Select, Text, Code, Media (image, generic/provider link card, PDF,
empty URL panel), Shape (and shape labels), Frame, Pen, Arrow, and Eraser
against the [interaction model](../specs/interaction-model.md),
[frames spec](../specs/frames.md),
[arrow attachments](../specs/arrow-attachments.md),
[Find in canvas](../specs/find-in-canvas.md),
[canvas outline](../specs/canvas-outline.md), and each other.

- **Reproduced** means a Flutter VM widget check reproduced the behavior in at
  least one pass (Codex at `6f62571` or Opus in a temporary copy of the working
  tree).
- **Source** means confirmed from the implementation at `96234df` (where noted
  as re-checked) or reported directly from source by one pass.
- **Specified** marks behavior the accepted contract or an existing test
  currently calls for.

No application files were modified by these audits. Recommendations are
proposals.

## Resolved since `6f62571`

- Commit `96234df` (`fix: keep fields open while panning`) removed Media's
  `TapRegion` deactivation path and added `CanvasFieldRegion`, fixing Gemini's
  finding that Ctrl-click, panning, and ZoomControl deactivated active Media
  and committed open URL drafts. **B1** below is the remaining gap.
- Re-checking `96234df` also confirmed that Text's resize handle no longer
  wraps `TextFieldTapRegion` (dropped from **B17**).

## 1. High-priority bugs

### B1. Delete can remove an open Code, Text, or Media block after focus loss

**Fixed** by the selection rework.

**Reproduced (Opus); source verified at `96234df`.**
[`_editingElement`](../../lib/canvas/editor/canvas_view.dart#L1821) checks
`session.editing` only for `frameName` and `shapeText`. For `source`, `title`,
`markdown`, and `mediaUrl`, it falls back to keyboard focus.

| Element | After losing focus while session still says editing |
| --- | --- |
| Shape label, Frame name | Protected by `session.editing` |
| Code source, Code title | Unprotected; Delete removes the whole block |
| Text Markdown, Media URL, PDF title | Same focus-only check |

Picking Code Background or Language, or pressing Enter in a Code title (which
has no completion handler at
[`code_element_view.dart`](../../lib/canvas/editor/elements/code/code_element_view.dart#L196)),
can leave the field open or unfocused so Delete deletes the block (undoable).
Base the guard on `session.editing` for every field, restore focus after Code
option/language changes, and make Enter finish Code/PDF title editing.

### B2. New objects leave the previous selection alive

**Fixed** by the selection rework.

**Reproduced (Codex, Opus); source verified at `96234df`.** Ctrl-click an
existing object, pick a tool, create a new object elsewhere, then press Delete.

| Creation route | Prior `selectedIds` |
| --- | --- |
| Shape, Arrow, Text, Code, Media, Pen | Kept |
| Frame, quick-text double-click | Cleared |
| Paste, drop, Ctrl+D | Replaced by new objects |

[`_applyTool`](../../lib/canvas/editor/editor_session.dart#L189) clears only
`activeId`. [`_addShape` / `_addArrow`](../../lib/canvas/editor/canvas_view.dart#L1712),
[`_addTextBlock` / `_addMedia`](../../lib/canvas/editor/canvas_view.dart#L1060),
and [`_addCodeBlock`](../../lib/canvas/editor/canvas_view.dart#L1635) do not
clear selection, whereas [`createFrame`](../../lib/canvas/editor/editor_session.dart#L608)
and [`_addText`](../../lib/canvas/editor/canvas_input.dart#L282) do.
[Delete](../../lib/canvas/editor/canvas_view.dart#L356) prefers selection over
activation, so Delete removes the old object instead of the new one. Cut,
Copy, Duplicate, Lock, Arrange, and Frame selection share the same target rule.
Clear unrelated selection on successful creation while keeping it across tool
choice and canceled draws.

### B3. Hit testing disagrees across click, Ctrl-click, Eraser, and marquee

**Reproduced (Codex, Opus); source verified at `96234df`.**

| Target | Plain click | Ctrl-click | Eraser | Marquee |
| --- | --- | --- | --- | --- |
| Empty ellipse corner | Misses | Selects | Erases | Selects by box |
| Hidden untitled Code/PDF title strip | Misses | Selects | Erases | Selects by box |
| Diagonal Pen or Arrow (away from line) | Misses | Misses | Misses | Selects by box |
| Empty Frame interior | Misses | Misses | Misses | Ignores interior |

[`_ShapePainter.hitTest`](../../lib/canvas/editor/elements/shape/shape_element_view.dart#L260)
tests `path.contains`. [`_CanvasElementHost`](../../lib/canvas/editor/canvas_view.dart#L2467)
absorbs the entire bounding box outside Select or while a modifier is held.
[`_hitsLine`](../../lib/canvas/editor/canvas_view.dart#L2327) filters only Pen
and Arrow, and [`overlapping`](../../lib/canvas/editor/canvas_view.dart#L2305)
refines bounding-box overlaps only for Frames. Use one shared hit region per
element for point actions and decide explicitly whether marquee must touch
Pen/Arrow paths and Shape outlines.

### B4. Continuous style drags consume one undo step per tick

**Reproduced (Codex, Opus); source verified at `96234df`.** One Width or fill
opacity drag on an active shape took 5–16 Undos; a 30-move custom color drag
took 30 Undos. History holds 50 steps, so one or two drags can evict real
edits. Geometry drags take one step.

[`_edit`](../../lib/canvas/editor/canvas_tool_options.dart#L182) calls
`finishOperation()` before and after every callback from
[`DiscreteSlider`](../../lib/ui/common/discrete_slider.dart#L96) and
[`ColorPicker`](../../lib/ui/common/color_picker.dart#L219), affecting Shape
outline/fill/label/width, Arrow color/width, and Text color. This contradicts
[editor lifecycles](../arch/editor-lifecycles.md#L98). Bracket each continuous
drag with start/end callbacks so one gesture equals one undo step.

### B5. Left transform strip mixes group scope and single-object scope

**Fixed** by the selection rework.

**Reproduced (Codex); source verified at `96234df`.** When an active element
also belongs to a multi-selection, Move and
[Arrange](../../lib/canvas/editor/canvas_view.dart#L644) operate on the whole
group, while the strip's
[Lock and Delete](../../lib/canvas/editor/canvas_view.dart#L2127) target only
`editing.id`. Keyboard Delete and Lock target the selection. Match scope across
controls or label the exact target (e.g., **Delete shape** vs **Delete 2
objects**). Keep the explicit wrapper-only rule for Frame Delete.

### B6. `MediaResources.insertPastedText` omits `selection.isValid` checks

**Source verified at `96234df`.**
[`insertPastedText`](../../lib/canvas/editor/elements/media/media_resources.dart#L158)
passes `controller.selection` directly to `replaced` and
`selection.start + text.length` with no validity check or clamp, unlike Text
and Code title paste helpers. Guard and clamp `selection` via one shared
helper.

### B7. Escape in Shape label custom color picker closes editor and deactivates shape

**Fixed** by the selection rework.

**Source (Gemini); verified routing at `96234df`.**
[`keepsEditorOpen`](../../lib/canvas/editor/canvas_view.dart#L310) keeps
`session.editing` on `shapeText` while focus is inside `ShapeLabelSettings`,
including its hex input.
[`CanvasShortcuts`](../../lib/canvas/editor/canvas_shortcuts.dart#L171) checks
Escape before `editing()`, so
[`escape()`](../../lib/canvas/editor/canvas_view.dart#L367) runs
`_clearElementEditing()` and `_clearSelection()`, dismissing the hex input,
closing the label editor, deactivating the shape, and clearing selection in one
press. Handle Escape in the hex field before canvas Escape runs.

## 2. Medium bugs

### B8. Title tabs behave three ways, and locked PDF titles cannot be edited

**Fixed** by the selection rework.

**Reproduced (Codex, Opus); source verified at `96234df`.**

| Title tab | Inactive first click | Blank while locked | Editable while locked |
| --- | --- | --- | --- |
| Code | Focuses **source** (second click focuses title) | Visible when active | Yes |
| PDF | Focuses title | **Hidden** | **No** |
| Frame | Activates only; double-click renames | Visible | Yes |

The shared [`BlockTitleTab`](../../lib/canvas/editor/widgets/block_title_tab.dart)
delegates to
[`CodeEditorResources.activated`](../../lib/canvas/editor/elements/code/code_editor_resources.dart#L46),
[PDF title handling](../../lib/canvas/editor/elements/media/media_element_view.dart#L533)
(`editing = widget.active && !model.locked`), and
[Frame routing](../../lib/canvas/editor/canvas_view.dart#L1214). Code's first
click contradicts the [PDF rule](../specs/interaction-model.md#pdf-viewing),
and locked PDF titles contradict
[frames.md](../specs/frames.md#locking). Frame double-click is
[specified](../specs/frames.md#visual-style-and-header). Focus the clicked
title on Code and PDF and keep locked PDF titles editable to match Code and
Frame.

### B9. `toggleLock` bypasses the locked-frame rule outside the strip

**Fixed** by the selection rework.

**Reproduced (Opus); source verified at `96234df`.** For a member of a locked
frame, the transform strip disables its button as **Locked by frame**
([`canvas_view.dart`](../../lib/canvas/editor/canvas_view.dart#L2126)), but
`Ctrl/Cmd+Shift+L` and the context menu call
[`EditorSession.toggleLock`](../../lib/canvas/editor/editor_session.dart#L420),
which does not check `ownerLocked`. Unlocking the frame later leaves the member
unexpectedly locked. Enforce one eligibility rule inside `toggleLock`.

### B10. Modified clicks still launch links or enter shape text

**Reproduced (Codex at `6f62571`); source verified at `96234df`.** On an
active link card, Alt-click and Shift-click launched the destination (Ctrl-click
did not). Shift-double-click and Space-double-click entered shape text (Ctrl
and Alt did not).
[`_pressForDoubleClick`](../../lib/canvas/editor/canvas_input.dart#L267) checks
only `!modifierPressed.value && !altPressed` (omitting Shift and Space), and
[`activate`](../../lib/canvas/editor/canvas_input.dart#L607) checks
`modifierPressed` (Ctrl/Cmd) and `sequence.modified`, not Shift or Alt. Both
conflict with [link cards](../adr/0003-media-link-cards-without-embeds.md) and
[shape text](../specs/interaction-model.md#shape-text). Require an unmodified
primary press through release.

### B11. Thin objects use inconsistent hit tolerances

**Reproduced (Opus at 20% zoom); source verified at `96234df`.**
[Arrow](../../lib/canvas/geometry/arrow_geometry.dart#L14) uses `8.0` canvas
units; [Pen](../../lib/canvas/geometry/pen_geometry.dart#L83) freezes `6`
screen px at drawing zoom; Frame uses `3.5` live screen px; Shape adds `0`
(outer half of its stroke misses). Use one live screen-space tolerance.

### B12. Fast Eraser drags skip thin lines

**Reproduced (Opus); source verified at `96234df`.**
[`EraserGesture.move`](../../lib/canvas/editor/gestures/eraser_gesture.dart#L18)
tests isolated pointer positions instead of the segment between `_last` and the
current sample, so a fast sweep skips arrows and thin strokes. Test segments
between consecutive samples.

### B13. Media imports bracket Undo inconsistently

**Source verified at `96234df`.** Canvas paste and drop call
`finishOperation()` before and after. Picking a PDF calls `finishOperation()`
only after
[`setMediaUrl`](../../lib/canvas/editor/elements/media/media_element_view.dart#L211).
[`applyDeviceImage`](../../lib/canvas/editor/elements/media/media_resources.dart#L130)
(and field paste) call neither, so a late image can merge into another block's
open typing step. Bracket every completed import with `finishOperation()`.

### B14. Failed images revert silently, and unresolved media keeps stale rotation

**Source verified at `96234df`.** When a local or remote image fails,
[`_attachImage`](../../lib/canvas/editor/elements/media/media_resources.dart#L225)
clears `_image` and `_aspectRatio` with no error message, reverting to the
URL panel (PDF shows an error; Markdown shows a broken-image icon).
[`MediaElementData.copyWith`](../../lib/canvas/document/canvas_element.dart#L422)
preserves `rotation` when switching to an unresolved URL, while
[`_canRotate`](../../lib/canvas/editor/canvas_view.dart#L1559) returns `false`,
leaving the URL panel tilted with no Rotate handle. Show an inline error for
failed images and reset displayed/saved rotation when media is unresolved.

### B15. Tool-option clicks close editors and split Undo unevenly

**Mostly fixed.** See [Status](#status).

**Reproduced (Opus for Code); source verified at `96234df`.**

- [Text options](../../lib/canvas/editor/elements/text/text_tool_settings.dart#L47)
  fire `onPointerDown` -> `_closeEditor` even on blank padding or no-ops;
  [font size](../../lib/canvas/editor/canvas_tool_options.dart#L271) guards the
  value equality check, yet `_editText` still closes the editor and calls
  `finishOperation()`.
- [Shape drawing options](../../lib/canvas/editor/elements/shape/shape_tool_settings.dart#L53)
  close the label editor on any press inside `_drawingOptions`; Shape label
  options guard no-ops and keep editing open.
- [Code options](../../lib/canvas/editor/canvas_tool_options.dart#L287) keep
  editing open (sometimes dropping focus, see **B1**).
- Frame [`Outline item`](../../lib/canvas/editor/canvas_tool_options.dart#L197)
  calls `editField(null)`; [`Fit to contents`](../../lib/canvas/editor/canvas_tool_options.dart#L247)
  does not.

Note that closing on Text/Shape-drawing options vs staying open on Shape-label
options is [specified](../specs/interaction-model.md#shape-text). Guard no-ops
before closing or splitting Undo, stop dead-space padding from closing editors,
and align Frame Fit with Outline item.

### B16. Context menu Cut and Ungroup disagree with mixed selection and shortcuts

**Source verified at `96234df`.**
[`canvas_view.dart`](../../lib/canvas/editor/canvas_view.dart#L835) hides **Cut**
only when `targets.length == 1 && targets.first is FrameElementData`, so a
mixed Frame + Text selection shows **Cut** and `Ctrl/Cmd+X` cuts a single Frame.
[**Ungroup**](../../lib/canvas/editor/canvas_view.dart#L959) appears only when
`targets.any((v) => v is FrameElementData)`, hiding it for member-only
selections even though `Ctrl/Cmd+Shift+G` works per
[frames.md](../specs/frames.md#deletion-clipboard-and-undoredo). Match menu
visibility to command eligibility.

### B17. Code resize handle uses `canvasScaleGestures`

**Fixed** by the selection rework.

**Source verified at `96234df`.**
[Code's resize handle](../../lib/canvas/editor/elements/code/code_element_view.dart#L311)
uses `canvasScaleGestures` (pan-slop delay, no `onCancel`), whereas Text,
Media, Shape, and Frame use `canvasDragGestures` as required by the
[gesture guide](../../lib/canvas/editor/gestures/AGENTS.md). Migrate Code's
resize handle to `canvasDragGestures`.

### B18. Centered paste and conversion use placeholder or culled bounds

**Source verified at `96234df`.**
[`boundsOf`](../../lib/canvas/editor/canvas_view.dart#L290) falls back to
`480 × 48` for non-link `MediaElementData` when centering pasted serialized
images; auto-height Text falls back to `52`;
[`_placePastedBlock`](../../lib/canvas/editor/canvas_clipboard.dart#L422) uses
body-center frame detection only for `CodeElementData`;
[`_toCode`](../../lib/canvas/editor/canvas_view.dart#L1582) reads
`childSize?.height ?? 0`, collapsing culled auto-height Text to `240`. Use
known/live sizes when available and apply body-center checks uniformly to Code
and PDF.

### B19. Space is swallowed in non-Select tools even on focused controls

**Source verified at `96234df`.**
[`CanvasShortcuts`](../../lib/canvas/editor/canvas_shortcuts.dart#L214) returns
`true` for Space whenever `tool != CanvasTool.select`, even if a toolbar or
option button has keyboard focus — conflicting with
[interaction-model.md](../specs/interaction-model.md#drag-and-selection-rules).
Let focused non-canvas controls consume Space before Space-panning.

### B20. Web Undo/Redo bindings exist only in Text; canvas has no `Ctrl+Y`

**Source verified at `96234df`.** Only
[`TextMarkdownEditor`](../../lib/canvas/editor/elements/text/text_markdown_editor.dart#L120)
binds `Ctrl/Cmd+Z` and `Ctrl/Cmd+Shift+Z` to `UndoTextIntent` /
`RedoTextIntent` for Flutter Web; Shape label, Frame name, Code/PDF title, and
Media URL omit them.
[`CanvasShortcuts`](../../lib/canvas/editor/canvas_shortcuts.dart#L176) binds
only `keyZ` (no `Ctrl+Y` redo on Windows/Linux). Apply the local text bindings
uniformly and verify in a browser.

## 3. Product and spec decisions

These diverge across tools and are either accepted in current specs/tests or
require an explicit product decision before changing behavior.

### D1. Shape labels vs Text blocks (`Specified`)

Compare [Text](../specs/interaction-model.md#text-blocks) and
[Shape text](../specs/interaction-model.md#shape-text): plain text vs Markdown,
`Ctrl/Cmd+B`/`I` shortcuts, Enter finishes vs newline, blank style controls
hidden vs shown, default size `13` vs `14`, close vs keep editor on font/size
change, clipped vs scrollable overflow, image paste support, and single-click
inline link open vs Media's two-click open.

### D2. Color, alpha, inheritance, and reset semantics (`Specified` / `Source`)

- **Alpha & codec:**
  [`_TextColorConverter`](../../lib/canvas/document/document_codec.dart#L180)
  forbids alpha (`#RRGGBB`, `enableAlpha: false` in Text options). Shape
  outline/fill/**label**, Pen, Arrow, and Frame use
  [`_ArgbColorConverter`](../../lib/canvas/document/document_codec.dart#L162)
  with alpha enabled.
- **Hidden override (reproduced by Codex):** picking the already-highlighted
  Shape label swatch while following the outline detaches inheritance so later
  outline changes no longer update the label; **Use outline color** restores
  it. Show **Following outline** before the first override.
- **Reset asymmetry:** Shape label has **Use outline color**, Shape fill has
  **No fill**, Text has no reset back to theme-following color (even though
  `clearColor` exists), and Frame saves `color` with no UI control.

### D3. Width units, zoom scaling, and slider labels (`Reproduced` / `Source`)

| Tool | Stored default | Slider label | Units |
| --- | --- | --- | --- |
| Shape | `2.0` | **8** | Canvas |
| Arrow | `2.0` | **5** (`widthLabelOffset: -3` at [`arrow_tool_settings.dart`](../../lib/canvas/editor/elements/arrow/arrow_tool_settings.dart#L61)) | Canvas |
| Pen | `4.0` | **16** (painted at nominal 2×) | Screen at draw time, divided by `canvasScale` ([`pen_geometry.dart`](../../lib/canvas/geometry/pen_geometry.dart#L93)) |

The Pen cursor ring's diameter is also half the stroke's nominal size. Align
Shape and Arrow labels to canvas units and clarify or align screen-relative
Pen sizing and cursor diameter.

### D4. Escape and Enter depth (`Reproduced` / `Specified`)

**Fixed** by the selection rework.

Frame Escape keeps the Frame active and selected; Media URL saves its draft on
Escape (whereas Undo discards it); other editors close, deactivate, and clear
selection. Escape in a drawing tool both exits the tool and clears selection.
Decide whether to adopt one layered Escape rule (field -> active -> selection
-> tool).

### D5. Selection, Eraser, and history model (`Reproduced` / `Specified`)

**Partly fixed.** See [Status](#status).

- **Ctrl-click** keeps the active element outside `selectedIds`
  ([interaction-model.md](../specs/interaction-model.md#behavior)).
- **Eraser** removes **all** stacked unlocked hits in one click (test-backed in
  [`canvas_eraser_test.dart`](../../test/canvas/editor/canvas_eraser_test.dart#L18),
  not spec'd).
- **Single-click** edits Text/Code/empty Media, activates
  Shape/Frame/Arrow/Image/Link/PDF, and promotes Pen.
- **Unfilled Shape interior** catches drags; **Frame interior** is transparent
  ([frames.md](../specs/frames.md#hit-testing-marquee-selection-and-resizing)).
- **Frame Delete** removes only the wrapper; **Frame Cut** removes wrapper and
  contents ([frames.md](../specs/frames.md#deletion-clipboard-and-undoredo)).
- **Tool switches** consume Undo and erase Redo
  ([interaction-model.md](../specs/interaction-model.md#undo-and-redo)).

### D6. Search, Outline, creation, and clipboard gaps (`Specified`)

**Partly fixed.** See [Status](#status).

- [Find](../specs/find-in-canvas.md#match-and-rank) indexes Text, Code
  title/source, and Shape labels, skipping Frame names and PDF titles.
  [Outline](../specs/canvas-outline.md) allows only Text and Frames, skipping
  Code and PDF.
- Quick-text creates Transparent and clears selection; Text tool uses
  Glass/Card and keeps selection (see **B2**).
- Drawn objects become active; pasted, dropped, and duplicated objects become
  selected.
- Pen stays enabled, has no active state, and cannot be restyled.
- `Ctrl+D` leaves frame members unframed and duplicates locked items; Alt-drag
  skips locked items.
- PDFs can be dropped or picked, not pasted; text and URLs can be pasted, not
  dropped.
- Backspace deletes only on macOS.

## 4. Minor UX, accessibility, and labeling

- **U1. Inverted Lock icon (verified at `96234df`).** Transform strip
  ([`element_transform_controls.dart`](../../lib/canvas/editor/widgets/element_transform_controls.dart#L111))
  shows `Icons.lock_outline` when locked (**Unlock**); context menu
  ([`canvas_view.dart`](../../lib/canvas/editor/canvas_view.dart#L936)) shows
  `Icons.lock_open` when locked (**Unlock**).
- **U2. Transform strip polish (source verified). Partly fixed.** Lock omits
  `_canvasInputBlocked`; Arrange and Delete are raw `GestureDetector`s rather
  than focusable buttons; semantic labels call Arrow/Shape/Frame `"block"`;
  Frame's strip shifts inward by `3.5/scale`.
- **U3. Missing `onSemanticTap` (source verified).** Code and Arrow pass `null`
  in [`canvas_view.dart`](../../lib/canvas/editor/canvas_view.dart#L1321).
- **U4. Options panel target and Shape tooltip (source verified).** Options
  silently switch between creation defaults and active object edits (label them
  **Next arrow** vs **This arrow**); Text and Code offer no pre-placement
  defaults; [`canvas_tool_button.dart`](../../lib/canvas/editor/widgets/canvas_tool_button.dart#L18)
  hardcodes `"Draw rounded rectangle"` / `"Rect"` regardless of chosen shape.
- **U5. Code default language (source).** Code tool creates `Dart`; Paste and
  Convert default to `Plain text`.
- **U6. Drawing thresholds, exit, and cancel (source).** Pen allows single-click
  dots, commits on pointer exit, and accepts `buttons & kPrimaryButton != 0`
  (others require `==`); Arrow bend pinning is mouse-only; Eraser keeps partial
  work on cancel while Marquee reverts, Move/Resize keep partial, Arrow
  endpoints revert, and too-small Shape/Frame/Arrow vanish silently.
- **U7. Selection highlight visuals (source). Fixed.** Shape keeps accent tint while
  active (hiding the outline color being edited); Arrow drops its tint while
  active; Pen draws a bounding-box rectangle.
- **U8. Text vs Code details (source verified).** Transparent Text drops its
  subtle border when `active && !editing`
  ([`text_element_view.dart`](../../lib/canvas/editor/elements/text/text_element_view.dart#L153)),
  while Code keeps it;
  [`_MarkdownCodeHighlighter`](../../lib/canvas/editor/elements/text/text_markdown_preview.dart#L146)
  registers only `language.name`, missing aliases (`py`, `ts`, `js`, etc.) from
  [`code_fence.dart`](../../lib/canvas/editor/code_fence.dart).
- **U9. Selective glass fallback (source verified).**
  `TextElementData(height: null)` returns `bounds: null` in
  [`canvas_view.dart`](../../lib/canvas/editor/canvas_view.dart#L1521), causing
  [`glassCardsWithClearBackdrop`](../../lib/canvas/editor/glass_backdrop_bounds.dart#L15)
  to `break` and disable opaque-fill glass for every element stacked above it.
- **U10. Remaining small gaps (source).** `PdfReader`'s page field leaves the
  default `contextMenuBuilder` and is omitted from `MediaResources.fields`;
  Markdown links/images do not resolve `//host` or bare domains like Media;
  [`DoubleClick`](../../lib/canvas/editor/gestures/double_click.dart#L56) drops
  `MediaQuery` gesture settings; Alt-drag checks net vector distance;
  [`PanGesture`](../../lib/canvas/editor/gestures/pan_gesture.dart#L15) uses a
  hardcoded `4.0` slop; radii/scrollbars/tool-cursors/blank-labels (`Untitled`
  vs `Untitled frame`) vary; Duplicate has no context-menu entry; no arrow-key
  nudging, Select shortcut, or Shift aspect/axis constraint; only Text, Code,
  and resolved Media rotate; only Pen and Eraser show tool cursors.

## Limits and checks

This combined report merges Codex's audit at `6f62571` (493 existing VM tests
plus 30 temporary probes), Gemini Helium XHigh's independent source audit, and
Claude Opus 5.6 High's independent audit (including temporary VM reproductions
in a deleted copy of the working tree). Key high- and medium-severity lines and
claims were re-checked against `96234df`; items marked **Source** without
`verified at 96234df` were not individually re-run in this edit. No live
browser, native desktop session, physical stylus, or touchpad was exercised.

Two older [backlog reports](../backlog.md#bugs) did not reproduce in Codex's
checks: Arrow and Shape drags started over Text both created objects
([`canvas_input_test.dart`](../../test/canvas/editor/canvas_input_test.dart#L1442)),
and clicking a loaded image with no prior selection then pressing Delete
removed it and Undo restored it.
