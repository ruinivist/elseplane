# Canvas consistency

Status: complete, 2026-12-30. Branch: `refactor/canvas-consistency`, from `main` at
`31c0db0`.

Makes the canvas tools follow one set of rules. The
[interaction model](../specs/interaction-model.md) decides behavior and records the
reasons, and [Decided against](../specs/interaction-model.md#decided-against) lists
what stays as it is. This plan covers how the code gets there and how the work is
run. The numbers in brackets are the ones used in the discussion.

## Result

- `lib/` ends about 200 lines smaller without generated code. The saved document
  format moved to version 14, and canvases from older versions don't open.
- Tried by hand in the web build: Eraser and Ctrl-click around an ellipse and a
  rotated shape, slider drags with Undo and Escape, also while typing, choosing an
  image file while typing elsewhere, pasting an image and a PDF, a failed image,
  Ctrl+D inside a frame, the buttons beside an object by keyboard, pen strokes at
  several zooms, clicking a line at 10% zoom, arrows on a rotated shape, Markdown in a
  shape, Find, and the example canvas from the README.
- That turned up one fix: Tab now visits the buttons beside an object one after
  another. Two bugs that `main` also has are in the [backlog](../backlog.md#bugs):
  Shift+Tab from the canvas, and buttons that act after an interrupted press.
- Not tried by hand: file drops, a stylus or touchpad, macOS keys, and anything on
  Linux, where only the build was checked.

## Progress

| Step | Size | State |
| --- | --- | --- |
| 0. Commit the specs and this plan | – | Done |
| 1. Clicking | Small ↓ | Done |
| 2. Undo | Medium | Done |
| 3. Clipboard and frames | Small | Done |
| 4. Keys and buttons | Small ↓ | Done |
| 5. Code and media | Small | Done |
| 6a. Fixed Text height | Small ↓ | Done |
| 6b. One rotating type | Small | Done |
| 6c. Width and pen strokes | Medium | Done |
| 6d. One click margin | Medium | Done |
| 6e. Colors | Small | Done |
| 7. Markdown shape labels | Medium | Done |
| 8. Try it by hand and close | – | Done |

Size at the start, without generated code: 32,441 lines in `lib/` and 37,917 in
`test/`. The change should leave `lib/` about the same or smaller.

## How the work is run

One lead designs, delegates, reviews and commits. Implementers write the code.

**For each step, the lead:**

1. Reads the step below, the spec sections it names and the code it touches. The
   designs here come from reading the code, and two reviews checked them against it.
   Only the margin in 6d was tried. If one turns out wrong, the lead fixes the plan
   first.
2. Writes a brief and gives it to one implementer. Steps share files such as
   `canvas_view.dart`, so only one implementer edits the checkout at a time.
3. Reads the whole diff against the spec and the design, not only the report.
   Looks for special cases, helpers used once, leftover code and weakened tests.
   Fixes small things directly and sends larger ones back.
4. Runs every check, then tries the changed behavior in the web build.
5. Breaks the new rule on purpose and confirms that a test fails.
6. Updates the documents the step changes: the architecture docs and the gesture and
   element guides. They are required reading, so an old rule there misleads the next
   implementer.
7. Commits the step on this branch, with the progress table. Never pushes or merges
   without being asked.

**Who does what.** Claude Opus 5.6 with medium reasoning implements every step from 6b
on, one implementer at a time. Another Opus checks steps 6d and 7 for unneeded
complexity. Steps 1 to 6a were split between Gemini Helium, Claude Sonnet and Opus.

**Every brief contains:**

- What to read first: `AGENTS.md`, the ownership doc, the named spec sections, the
  gesture and element guides, and the named files.
- The design from this plan, as decided, and what is not part of the step.
- What must be tested, at the lowest level that can fail. Change an existing test
  before adding one. Rewrite tests that hold an old rule, never weaken one, and
  prove that new tests fail when the rule is broken.
- "Keep it simple. The owner judges by the cleanest final code. Add no class,
  helper, option or state that the design does not name. If the design does not
  fit, take the simplest thing that satisfies the spec and say so. If there is no
  clean way, stop and explain."
- Not allowed: commit, push, stash, switch branch, edit `docs/`, open `docs/human/`,
  start the app or start other agents.
- A report of at most 300 words: what changed, lines added and removed in `lib` and
  `test`, test results, and where it left the design and why.

**Stop and ask the owner when:**

- the spec does not answer a question about behavior, or two rules conflict
- a step needs a special case, or clearly more code than its size suggests
- a change would touch the `infinite_lazy_grid` or Markdown forks
- work could be lost

**Settled, so don't ask again:** there are no old canvases to keep. Steps are
committed on this branch without asking. The audit report stays until step 8.

**Checks before each commit:** `make workers`, then at the same time
`flutter analyze`, `make test-vm`, `make test-js`, `make build` and
`CHROME_EXECUTABLE=/usr/bin/chromium make test-web`. All must pass.

## Steps

All paths are under `lib/canvas/` unless they start with `lib/`.

### 1. Clicking

(1) Ctrl-click, the Eraser and other tools use the same hit test as a plain click.

- `_CanvasElementHost` in `editor/canvas_view.dart` uses `AbsorbPointer`, which
  counts the whole box. Replace it with a small render box that runs the element's
  own hit test, throws away what was hit inside, and counts only if something was.
- Every element then follows one rule: absorb when the tool is not Select, or when
  Ctrl or Cmd is held. The Pen and Arrow exceptions and `_hitsLine` go away. Check
  if the frame exception can go too.
- Keep: the inside of an unfilled shape counts, and the Eraser removes every
  unlocked object under the pointer.
- Tests: the empty corner of an ellipse, and the hidden title strip of a Code and a
  PDF, for click, Ctrl-click and Eraser, with another object behind them.

### 2. Undo

- **(8) Tools leave the history.** `EditorHistory` stores `CanvasDocument` values.
  Delete `EditorSnapshot`. `_restore` leaves the tool alone. `chooseTool` still
  finishes the open operation, which ends a typing group.
- **(7) Choosing the current value does nothing.** The edits in
  `canvas_tool_options.dart` become functions from an element to an element, applied
  by one session method. That method compares first: if the result equals the current
  element, it does not finish the operation. Focus still returns to the text. The
  separate setters for Text style, label style, Code options, Shape options and Arrow
  options, and the extra check in `_editLabel`, should go away.
  - Code's language picker uses the same method. It finishes the operation twice today.
  - **Outline item** and **Fit to contents** are not element edits and stay separate.
    They also compare before they finish anything.
  - A late callback from a label panel that is closing must not style a blank label.
- **(5) One step per slider or color drag.** Treat a press on the options panel as a
  gesture, so sliders and color fields need no callbacks of their own:
  - One `Listener` around the panel reports press, release and cancel to
    `CanvasInput`, which registers the pointer and holds an `OptionsGesture`, a new
    `ActiveGesture`. Commands and Escape during a drag then follow the existing rules
    through `pressing`.
  - Every option edit goes through one method on `CanvasInput`, which decides:
    - during a press: the first real change finishes the earlier operation, such as
      typing, and later changes don't
    - after Escape, until that press is released: ignore it. The panel is outside the
      grid, so its sliders keep reporting changes
    - otherwise: one step of its own. This covers the keyboard, screen readers and
      plain clicks, whose callbacks run just after the release
  - Release finishes the operation if something changed. So does any interruption,
    also while a field is open, which `_dropGesture` skips today.
  - Escape puts back the document and the drawing defaults from before the press and
    adds no step. If nothing changed, it must not touch the history: the open typing
    is not recorded yet, and canceling would lose it. `cancelOperation` refuses while
    a field is open and `_restore` always ends typing, so both need a way to keep the
    open field and its caret.
  - The gesture guide needs a line for this.
- **(6) Late results are their own step.** One session method applies a change beneath
  the open operation. It first takes over reading positions and image sizes from the
  live document (`_withLiveMedia`), then applies the change to the last committed
  document and to the live one, and records the first as a completed step. Typing or a
  drag in progress is not finished or split.
  - Use it for `applyDeviceImage`, for the path in `setDeviceImage` that skips it after
    the canvas moved to another folder, for picking a PDF, and for a font that finishes
    loading.
  - Remove the `finishOperation` calls after those. Closing the object's own URL field
    stays.
  - If the object is not in the committed document yet, apply a normal edit.
  - `_change` in `editor_session.dart` needs a part that works on a given document.
- Update the history section of [editor lifecycles](../arch/editor-lifecycles.md).
- Tests: session tests for 6 and 8, including Redo after choosing a tool, two Undos and
  Redos around an import, and a PDF's reading position. Input tests for 5: one step,
  Escape with and without a change, movement after Escape, no change, and typing before
  and after. S17, S20 and S22.

### 3. Clipboard and frames

- **(19) Paste PDFs.** `readCanvasClipboard` also reads PDFs for the canvas. It asks for
  an image first and for a PDF only if there is none, because `readCanvasFile` follows
  the order of the source app. Dropping and pasting share one function that turns a file
  into a Media element, with the same error messages for both kinds. Pasting into a Text
  must keep ignoring PDFs. Pasting a PDF into a media URL field does what **Choose file**
  does.
  - One function centers a new block at a point, with its title, and picks its frame by
    the center of its body. Paste and every dropped file use it. Today a dropped PDF is
    centered without its title and joins a frame by the drop point.
- **(16) Cut in the frame menu.** Show **Cut** for a frame, below **Rename**.
- **(17) Ctrl+D joins the frame it lands on.** `CanvasInput.duplicate` inserts the
  copies without finishing, then calls the same drop as an Alt-drag (`onDrop` with
  `dropMembers`) and finishes, as one undo step. Copies of a whole frame keep their
  members.
- **(15)** One comment on `captureElements` in `element_cloning.dart`, which collects a
  frame's contents: Cut takes them and Delete does not, on purpose. Point to the frames
  spec.

### 4. Keys and buttons

- **(9) One set of keys for every field.** `CanvasFieldRegion` in
  `editor/widgets/canvas_press.dart` already wraps every field. It gets the Undo and
  Redo shortcuts, including Ctrl+Y, and an optional paste callback. Remove the copies
  in the Text editor, title tab and media URL panel. One function inserts pasted text
  into a controller and handles an invalid selection. It replaces the versions for
  Text, Code title and media URL. Titles stay on one line. The code editor has its own
  keys and lacks Ctrl+Y, so bind it to `CodeShortcutRedoIntent` there. The canvas gets
  Ctrl+Y too.
- **(12)** Backspace deletes on every platform, also with the object menu open.
- **(13)** The lock button beside an object shows the action, like the menu. Check
  the group popup. The lock in a frame title stays a status.
- **(14)** Arrange and Delete beside an object become `IconButton`s like Lock. Move and
  Rotate are drag handles and stay pointer-only.
- **(14)** Give Code and Arrow their screen-reader action, which should turn the switch
  in `_buildElement` into a default with a few exceptions. Code does not use
  `CanvasBodyGesture`, so it has to read the action from `CanvasPressScope` itself.
- Tests: Undo, Redo and paste in each field from one table, and keyboard activation
  of Arrange and Delete.

### 5. Code and media

- **(20)** `_addCodeBlock` starts with Plain Text.
- **(21)** Make `_language` in `editor/code_fence.dart` public and use it in
  `_MarkdownCodeHighlighter`. The highlighter registers languages by their enum name, so
  pass that name, not the alias. A pasted fence with a known language keeps it.
- **(25)** `hasImage` and `canvasSize` in `MediaResources` no longer depend on whether
  the image loaded, so the box, rotation and URL field stay. The view shows a
  broken-image icon instead of the image. A new URL tries again.
- **(26)** Find indexes frame names and PDF titles. Use one title field for Code, PDF
  and frames in the worker, with row types **Frame** and **PDF**. Jumping to a frame
  already works from the outline. A row that found a title shows it once, not again as
  the excerpt. Update the hint text of the empty search. Rebuild the worker.

### 6. Saved format

Raise the document version to 14 in 6a and accept only that version. Raise the
clipboard version as well, so that two open versions of the app can't exchange broken
data. The later parts change the same version, because nothing is released between
them. Delete tests and fixtures for older versions.

- **6a. (30) Fixed Text height.** `TextElementData` stores a `Size` like Code. Delete
  `clearHeight`, `_laidOutTextIds`, the measured-size paths in `_anchorFrame`, `_toCode`,
  `_jumpToElement` and the backdrops, and the versions of the Text views without a
  scroll controller.
- **6b. (4) One rotating type.** Add a sealed class between `FrameMemberData` and
  Text, Code, Media and Shape that holds `rotation`. `_rotation`, `_canRotate` and
  `EditorSession.rotate` use it instead of listing types. An empty Media still can't
  rotate. Shape gets the Rotate button, resizes along its rotated sides like the
  others, and passes its rotation to its arrow points and fit bounds.
- **6c. (27, 24) Width and pen strokes.**
  - One shared width slider: 1 to 20, whole numbers, with 10 as the tool's normal
    thickness. Thickness is `value × normal / 10`. Normal is 2 for Shape and Arrow
    and 8 for Pen, in canvas pixels. Delete `labelOffset` and the separate ranges.
    New objects start at 10. The slider works in whole numbers and converts when it
    writes. The thinnest arrow becomes 0.2, so the saved limits
    (`arrowStrokeWidthMinimum` and `arrowStrokeWidthMaximum`) change with it.
  - A pen stroke's saved width is its real thickness. Today it is half of that and is
    divided by the zoom.
  - `PenGesture` collects canvas points, and the live stroke and the saved one use the
    same path. The preview and the pen's cursor paint it at the current zoom, so
    `_PenLayer` listens to the controller. Nothing changes size or shape on release.
    The distance between samples stays in screen pixels. A single dot is as wide as the
    pen.
  - Pen strokes stop saving `size`. Their points are relative to `position`, without
    padding. Work out the bounds from the points and the width, so changing the width
    neither leaves old bounds behind nor moves the stroke.
  - A selected stroke shows color and width, but not smoothing.
- **6d. (29) One click margin.** 8 screen pixels around the visible line of a pen
  stroke, an arrow, the edge of a shape and a frame's border.
  - One render box around those four, as the outermost child given to the grid, outside
    the `Stack` in `_mountElement`. It tries the normal hit test first. If that misses,
    it finds the closest point of the line within the margin and tests that point
    instead, so the press reaches the element as if it was on the line. It reads the zoom
    when it is hit, so nothing rebuilds on zoom.
  - The grid wraps every child in a `RepaintBoundary`, which refuses presses outside its
    box. Pass `addRepaintBoundaries: false` and put our own `RepaintBoundary` around
    every element, inside the margin box. The fork does not change.
  - A box does not count its own right and bottom edge, so move the tested point just
    inside the box.
  - Tried in a small test: a press 2 and 7 pixels outside an ellipse works and 9 does
    not, at 25%, 100% and 200%, also rotated.
  - "The line" is the center of the stroke: the outline of a shape or frame, the shaft
    and head of an arrow, the painted edge of a pen stroke, whose thickness varies.
    Gaps in a dashed arrow count. Each element's own hit test counts everything within
    half the thickness of that line. A shape also counts its inside, and a pen stroke
    counts its ink. One shared function finds the closest point, so the test of that
    point can't miss.
  - A frame paints its border inside an `IgnorePointer` and catches presses with four
    strips. The painted border takes over and the strips go away. Its `overlaps` for drag
    selection keeps working without them.
  - Move `_selectionKeys` to the margin box, so the Eraser gets the same margin. Its hit
    test must not count the object's buttons.
  - Delete the saved `hitSlop`, `_strokeHitSlop`, `_arrowHitSlop`,
    `frameHitHalfWidth`, `_frameScale` and the zoom-dependent frame bounds. Arrow
    bounds become the visible ones and need the arrow's width.
  - Check cost with a canvas of a few thousand strokes. Skip the closest-point search
    if the pointer is outside the box plus the margin.
  - Test each of the four at 25%, 100% and 200% zoom, just inside and just outside,
    with a click and the Eraser. Include the right and bottom edges.
- **6e. (28) Colors.** Text color uses the same converter and picker as the other
  objects, with opacity. Delete the opaque version and `enableAlpha`. Frame options get the shared color
  control.

### 7. Markdown shape labels

The owner decided: images can be pasted into a label, and while typing a label shows
its Markdown in the code font, as Text does.

(31) Reuse, don't copy:

- One object holds a Markdown field's controller, focus, scrolling, images and paste.
  `TextEditorResources` and `ShapeEditorResources` each own one, and
  `TextMarkdownEditor` takes it.
- `TextMarkdownPreview` gets alignment and padding. Its own clicks and drags and its
  **Click to edit** text belong to Text only. The shape owns clicks and drags, so only
  links react inside a label. The spec says how a long label is placed and clipped.
- Copying, exporting and GitHub transfers only keep image files they find in a Text or a
  Media. `canvasAttachmentPaths` in `attachment_references.dart` must also look in shape
  labels, or their images get lost. Check every place that reads or rewrites these paths.
- Remove the Enter handling and the plain text field from `shape_element_view.dart`.
- Follow the outline color until a color is chosen, as today.
- Tests: Markdown shows in a label, Enter adds a line, Escape and clicking away
  finish, Ctrl+B works, a pasted image survives copy and export, a link opens, a
  double-click still opens the label, and Find still finds it.

### 8. Try it by hand and close

- Try in the web build: Eraser and Ctrl-click around an ellipse, a slider drag with
  Undo and Escape, also while typing, importing an image while typing elsewhere,
  pasting a PDF, Ctrl+D inside a frame, Tab to the buttons beside an object, pen
  strokes at several zooms, clicking lines at 25% zoom, a rotated shape with arrows
  attached, a failed image, and Markdown in a shape. Check that Linux builds.
- Report what was not tried.
- Remove the "not built yet" notes from the interaction model, frames, Find and the
  documentation map. Check that nothing old is left in the [architecture map](../architecture.md), the
  [ownership doc](../arch/ownership.md), the
  [gesture guide](../../lib/canvas/editor/gestures/AGENTS.md) and the
  [element guide](../../lib/canvas/editor/elements/AGENTS.md).
- Remove fixed entries from the [backlog](../backlog.md): Markdown
  in shape labels, rotated text that shifts, and Arrange and Delete controls. Recheck
  "controls act after an interrupted press".
- Ask whether to delete the [audit report](../research/canvas-tool-interactions.md) and
  whether to merge. Then archive this plan.

## Order

Step 2 comes before 3, which shares the PDF import, and before 6c and 6e, which add more
options. Step 4 comes before 7, which
adds another Markdown field. 6b comes before 6d and 7, so the margin and labels are built on shapes that already
rotate. Steps 1 and 5 are independent.
