# Canvas gestures

`CanvasInput` holds at most one gesture object per press and drops it when the
press ends. State for a drag lives in that object, never in something that
outlives it. [ADR 0016](../../../../docs/adr/0016-one-gesture-per-press.md)
explains why. Read the
[interaction model](../../../../docs/specs/interaction-model.md) before changing
behavior.

## What to use

| You're adding | Use |
| --- | --- |
| A drag the canvas carries out, like drawing, even if it starts over an element | A new `CanvasGesture` in this folder |
| A click or drag that belongs to the element pressed | `CanvasBodyGesture` in `../../widgets/canvas_press.dart`. It moves the element itself, so the view only says what a click opens. `onDrag` replaces the move, as for the points of an arrow |
| A handle on an element, like resize | `canvasDragGestures` in the same file. Mark the press as a control with `onControlPointerDown`, which calls `CanvasInputTarget.pointerDown(event, control: true)`. Releasing a control ends typing, and a button whose press was interrupted does nothing if its command goes through `runCommand`, so a plain button needs nothing else |
| An option in the top-right panel, including a slider or color field | `CanvasInput.editOption`. `OptionsGesture` covers any press on the panel, so the control needs no start or end callback |
| A tool that acts on one click | A session command in the tool switch, run by `_place` |
| A text field inside an element | Add it to `fields` in the element's resources, then put `CanvasFieldRegion` from the same file around the whole area that counts as the field |
| A double-click | An action passed with the press: `CanvasInputTarget.pointerDown(event, onDoubleClick: ...)`. `DoubleClick` recognizes it |
| A shortcut | A key in `CanvasKeys`, which `CanvasShortcuts` matches and menus and tooltips show |
| A key that changes a drag, like Shift to lock an axis | The shared move code in `CanvasInput._move` |

## Rules

- `CanvasInput._startTool` is the only place that maps a tool to a gesture.
  After the press, call the active gesture without asking which tool is chosen.
- `CanvasInput` decides when a gesture starts, ends or is canceled. Add no
  timers, click detection or pointer tracking elsewhere on the canvas. Code's
  inactive preview is the one exception, to protect native text selection.
- `DoubleClick` is the only place that recognizes a double-click, and
  `CanvasInput` decides when one may happen. Never detect one elsewhere or use
  Flutter's double-tap recognizer, which delays single taps. The innermost widget
  that reports a press owns it; without an action it ends any pending pair.
- A press changes nothing. A click takes effect on release and a drag once it
  moves, through `CanvasInputTarget.activate`, `move` and `transform`. Those also
  end typing and select the element, so don't do either from a widget or by
  element type.
- `CanvasInputTarget.resize` resizes every kind of object from its body at the first
  change and the total movement in canvas units. `WidgetGesture` keeps both. Never
  keep the whole element, which can change during the drag.
- `CanvasInputTarget.moveTo` follows the pointer's global position, which
  `WidgetGesture` keeps from the press on. Never keep drag positions in a widget.
- A dragged arrow end is an `ArrowEndDrag` in the `WidgetGesture`, and the document
  gets it on release. `CanvasInput` updates it when the view or the document
  changes. Views only draw it, and dropping the gesture discards it.
- `ToggleGesture` owns every press on an element or handle with Ctrl or Cmd held.
  `CanvasInput` starts it, because elements ignore the pointer then.
- A press is inside the open field only if `CanvasFieldRegion` reports it first.
  Then it gets no gesture. That region also stops text fields from dropping their
  own focus on outside presses, so don't add `onTapOutside` or a `TapRegion`.
- `session.editing` alone says which field is open. Focus follows it and never
  opens or closes a field. `ElementResources` moves the focus. Override
  `fieldOpened` and `fieldClosed` only for what is different about one element,
  and add no branch per type to the canvas.
- `CanvasInput` decides what pans. The grid only handles middle-drag, touch and
  scrolling. Don't pass it buttons that depend on the tool or on a held key.
- `end` commits at most once. A gesture has no cancel: `CanvasInput` drops it, and
  its preview goes with it. An interruption keeps what the drag already changed as
  one undo step. Escape puts the document and selection back through
  `EditorSession.cancelOperation`. Don't restore anything in a gesture.
- Every edit a drag makes must follow `EditorSession.endTyping`. While a field is
  open, dropping a gesture leaves its text alone. `OptionsGesture` is the
  exception: it keeps the field open and records its own `changed`.
- `CanvasInput.canRunCommand` says whether a command may run now. Every menu, key
  and button checks it, usually through `runCommand`, which also closes the
  context menu. Undo, redo and tools end the press themselves instead. An interrupted
  press stays blocked until its release has reached every widget, so that release
  cannot run a command, while keys and screen readers can right after it.
- Read drawing options once, on press, from `session.defaults`.
- A gesture with a preview is a `ChangeNotifier`, and only its preview listens
  to it. For a marquee that includes the rings of the elements it would select.
  `CanvasInput` notifies when a gesture starts or ends, not on samples. A
  `WidgetGesture` notifies only for a dragged arrow end.
- A drawing gesture hands its result to the session, which adds it as one undo step.
  Add no callbacks that only forward an edit. Add no widgets, theme lookup,
  storage or browser APIs here. Previews belong in `../../elements/`, shared
  calculations in `../../geometry/`.
- Dragging existing elements or their copies, and the undo step of that drag,
  stays in `CanvasInput`.

Test sampling, results and what counts as a double-click under
`test/canvas/input/gestures/`. Test which press starts, ends or cancels a
gesture in `test/canvas/input/canvas_input_test.dart`.
