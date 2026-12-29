# One selection

Status: complete, 2026-12-29.

Implements [Selecting and typing](../specs/interaction-model.md#selecting-and-typing).
The spec decides behavior. This plan covers how the code got there.

## Result

- `EditorSession` holds one value: the selected objects or the one open field.
  What shows buttons, what is lifted and what a command targets all follow from it.
- Automated tests cover every row of the
  [acceptance checks](../specs/interaction-model.md#selection-acceptance-checks).
- Tried by hand in the web build: the ring on every kind of object except images
  and PDFs, typing and options, titles, Ctrl-click, marquee, Alt-drag, rotation,
  arrow points, Eraser, Escape and shortcuts during drags, the object menu, the
  group popup at window edges, pasting with the pen on, link cards, Auto on and
  off, and resizing a covered object.
- Not tried by hand: slow pastes, file drops, locked frames, images, PDFs, and
  anything on Linux, where only the build was checked.

## Why

`EditorSession` stores three states that can overlap: `activeId`, `selectedIds`
and `editing`. Commands use the selection, or the active object if nothing is
selected. Select A, draw B, press Delete, and A is deleted. Code treats active as
typing, other elements don't, and each place that shows or runs a command
combines the three states in its own way.

## Scope

In scope: everything the spec section describes, for every object kind.

Not in this change:

- Double-click to edit Text and Code. A single click still opens them.
- Restyling existing pen strokes.
- Keeping tool choices out of Undo.
- One hit test for clicks, Ctrl-click and the Eraser. It is in the
  [backlog](../backlog.md) and comes next.
- Waiting for a drag to finish before a slow paste lands. The backlog records why
  this is accepted.

No saved format, clipboard format or dependency changes.

## Design

### State

Replace `_selectedIds`, `_activeId` and `_editing` in `EditorSession` with one
sealed value:

```dart
sealed class CanvasInteraction {}
final class Selection extends CanvasInteraction { final Set<String> ids; }
final class Typing extends CanvasInteraction { final EditorContext field; }
```

An empty `Selection` means neither. The names may change; the shape may not. Only
the session changes this value, and it keeps these rules true:

- A nonempty selection exists only in Select. Choosing another tool clears the
  state. `setSelection` asserts Select and never changes the tool itself, because
  that would hide an undo step. Canvas paste, file drop and Select all call
  `chooseTool(select)` first. Placing an object changes tool, document and state in
  one operation, as `insert` does today.
- Removing or replacing an object removes it from the state.
- Undo and Redo reset the state every time.

Derive everything else and never store it:

| Value | From |
| --- | --- |
| Object that shows buttons and options | The object being typed in, or the only selected one |
| Lifted object | The object being typed in, unless it is a frame |
| Command targets | The selection. An object's own buttons pass that object |
| Ring | Selected, or highlighted by a marquee |

Element views and resources receive `selected`, `showControls` and the open
field, each with one meaning. Don't keep `active` as another name for "only
selected object".

Rejected: typing as a flag on a selected object. Every command and the ring would
then need a check for typing.

### Presses

`CanvasInputTarget.pointerDown` records the press and the state before it, and
changes nothing. What follows decides:

- **Click:** the widget's recognizer reports it. Apply the click rules, using the
  state from before the press. A link card opens only if it was the only selection
  at that point.
- **Drag start:** end typing, select the object if it is not selected, then move.
- **Handle:** on drag start, end typing and keep the object selected.
- **Ctrl or Cmd press:** `CanvasInput` follows it from press to release and toggles
  once in `pointerUp`, if the pointer stayed within the drag distance. Widgets
  can't report it, because `AbsorbPointer` in `CanvasView` blocks them while the
  modifier is held. Raise the object only when it is added.
- **Empty canvas:** clear the state on click, not in `_startSelecting` on press.

This replaces clearing the selection on press and restoring it while moving.

### Gestures

- `MarqueeGesture` keeps the IDs it would select and notifies its preview. It
  sets the selection once, in `end`. Buttons, options and popup are hidden while
  a marquee is running.
- Alt-drag keeps the originals' state until release, then selects the copies.
  Their handles stay mounted without a special case.
- A gesture's `cancel` only drops its preview. Today `WidgetGesture.cancel` and
  `EraserGesture.cancel` also finish the operation, which would save the drag
  before Escape could undo it. Move that decision to `CanvasInput`:
  - An interruption calls `finishOperation()`, as today.
  - Escape calls a new `EditorSession.cancelOperation()`, then restores the state
    from before the press. It restores `EditorHistory.current` the way Undo does,
    keeping the viewport and live media, but leaves both history lists alone. It
    must not notify `operationFinished`.
- `CanvasInput` has one answer to "is a drag running?". It covers canvas gestures,
  element transforms and arrow endpoint drafts, which `CanvasView` holds and which
  never mark their gesture as transforming.
- Every command entry point checks it: `CanvasShortcuts.handle` after its key-up
  and modifier bookkeeping, the early Find handler, and the browser's copy, cut
  and paste events, which bypass shortcuts.

### Commands

Put eligibility in the session, beside `canTransfer`: which IDs a Lock, Frame or
transform applies to, and whether Lock means lock or unlock. The buttons, popup,
menu and shortcuts all ask the session. The object menu reads the live selection
and closes when it changes. `_handleContextMenuOutsideTap` stops clearing it. A
running Cut keeps the targets it captured.

### Controls

- Move the five resize handles into the controls overlay in `CanvasView`, next to
  the arrow points. Each element supplies its handle's position and resize
  calculation.
- Draw the ring as a separate layer from the element's own geometry: shape path,
  both sides of an arrow or stroke, frame, Code or PDF body with its tab, or box.
  Remove accent colors and tints from element painters and shared surfaces,
  including the selected variants of `BColors.glassFill`. Share the frame outline
  path that `_FrameOutlinePainter` builds.
- The group popup is anchored to the group's bounds, not to a mounted element,
  because culling removes those. It reuses the existing Arrange popover, button
  styles and surface.

### Pastes and drops

Starting one chooses Select and clears the state. When the result lands, select
it only if Select is on, the state is empty and no press is running. `CanvasInput`
answers the last part. Every insert path in `CanvasClipboard` uses this one
check of the live state, with no tokens or cancellation, as
[ADR 0001](../adr/0001-cancel-unfinished-pastes.md) requires. `cloneElements`
callers select only copies whose frame was not copied with them.

## Checklist

Each step should build, pass its tests and be a separate commit. Checks are listed
at the first step where they can pass completely.

- [x] **1. Handles in the overlay.** (Medium) Move the resize handles. Keep the
  current lift for now.
- [x] **2. One ring.** (Medium ↓) Add the ring layer for selected objects and
  remove accent painting and tints.
- [x] **3. Typing decides what is editable.** (Medium ↓) Every field is editable
  only while it is the open field. Focus follows it and never opens it. In the
  same step, because each depends on it:
  - New Code and Media blocks, and a click in the URL field, open their field
    through the session. Today they only take focus.
  - Code, PDF and frame titles open by double-click, also when locked.
  - Views take `showControls` for Code's empty title and language picker and the
    media drag strip, instead of `active`.
  - `keepsEditorOpen` covers every option panel, and options stop closing the
    editor. The shortcut check uses the open field, not focus.

  Covers S22, S23.
- [x] **4. One state.** (Large ↓) Add the sealed value, move every caller, and
  apply the press, click and drag rules, including Ctrl-click in `CanvasInput`.
  New objects are selected. Tool changes, Undo and Redo clear the state. Limit the
  lift to typing. Delete `activeId`, `setActive`, `selectionOrActive`,
  `keepActive`, `selectionBeforePointer`, `WidgetGesture.release` and the restore
  step in `CanvasInput._move`. Covers S1 to S9, S13, S15, S16, S20, S21, S24, S29
  to S31, S36, S37.
- [x] **5. Drags.** (Large) Marquee preview, Alt-drag selection on release, Escape
  and the drag guard. Covers S10 to S12.
- [x] **6. Commands and menus.** (Medium ↓) Shared eligibility, live menu targets,
  right-click rules. Covers S25, S38.
- [x] **7. Pastes, drops and links.** (Medium) Choosing Select first, the landing
  check, frame copies and link opening. Covers S14, S17 to S19, S26, S32 to S35.
- [x] **8. Group popup.** (Medium) Covers S27, S28, S39.
- [x] **9. Check and close.** Go through every check in the running app, then:
  - Search `lib/` for `active`, `activate` and `keepActive`, and remove leftovers
    of the old state.
  - Update [the architecture map](../architecture.md) and the
    [gesture guide](../../lib/canvas/editor/gestures/AGENTS.md), which describe
    the old press rules.
  - Recheck the backlog entries on interrupted presses, rotated text, off-screen
    link drafts, image click-to-delete and drag selection. Remove those now fixed.
  - Remove the "not implemented yet" notes from the interaction model, frames,
    editor lifecycles and the documentation map, then archive this plan.

Overall: Large. State, input and commands should end up smaller. The popup,
marquee preview and handle overlay add code, so don't count on fewer lines.

## Verification

- About 28 test files touch selection, activation or editing state. Rewrite the ones whose expectations the spec
  changed. Don't keep an old expectation because a test has it.
- Cover the rules at the lowest level that can fail: state rules in
  `editor_session_test.dart`, presses and drags in `canvas_input_test.dart` and
  `gestures/`, paste timing in `canvas_clipboard_test.dart`. Use widget tests for
  focus, handles that stay mounted, and popup placement. For Escape, also cover
  that Redo, the viewport and a PDF's reading position survive.
- Per step: focused tests with `flutter test <file>`, `flutter analyze` and
  `make build`. After step 4 and at the end: `make test-vm`, and
  `CHROME_EXECUTABLE=/usr/bin/chromium make test-web`.
- Check by hand on web and Linux. Reviews so far only read the code, so these are
  the likeliest surprises: handles that survive a whole Alt-drag, focus when Code
  opens and closes, a rotated Text whose height changes as typing ends, and the
  popup at window edges and low zoom.
