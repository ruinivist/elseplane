# Use one gesture object per press

Status: accepted; implemented

Date: 2026-12-29

## Context

`CanvasInput` kept four drawing tools for as long as a canvas was open. Each held
the state of a possible drag in nullable fields and had to clear it after every
ending. `CanvasInput` asked which tool was chosen on press, on every move and on
release. Panning, selecting and erasing used a second, inline mechanism.

## Decision

A press creates at most one gesture object, which owns the pointer until it ends
or is canceled and is then dropped. The tool is looked up once, on press.

There are two kinds, named after who follows the pointer after the press:

- A `CanvasGesture` is followed by the canvas from raw events. Drawing, erasing,
  dragging a selection box and panning with Space or the right button each have
  their own class.
- A `WidgetGesture` is followed by the recognizer of an element or handle. It
  survives the raw release, because the recognizer usually reports its end
  slightly later, sometimes earlier and sometimes never.

`CanvasInput` keeps deciding which press is accepted, and keeps the rules for
moving, duplicating and dropping elements. All normal endings of a
`CanvasGesture` share one path, which clears the gesture before it commits. Two
endings come before the physical release: letting go of the mouse button that
started the gesture while another stays down, and leaving the canvas during a pen
stroke.

### Double-clicks

A double-click spans two presses, so it is not a gesture object. `DoubleClick`
alone decides whether two clicks on the same target are close enough in time and
distance. It knows nothing about tools or elements and never delays the first
click.

Whoever is pressed passes what a double-click on it does. A shape opens its label,
a frame title opens the title, and the canvas adds text when nothing else owned
the press. The innermost widget wins, a press without an action ends the pair, and
the action always comes from the second press. `CanvasInput` decides when a
double-click may happen at all.

## Alternatives

- **One class for both kinds:** rejected because they end differently. Treating a
  widget's press as finished on release would drop its tap or last movement.
- **Flutter recognizers for drawing:** rejected because drawing needs every raw
  sample from the press on, pen pressure and extra button presses during a drag.
- **Flutter's double-tap recognizer:** rejected because it delays single taps.

## Consequences

A new drag needs one class and one line in the tool switch. A drawing gesture adds
its element through the session, so the view takes no part in it. A canceled gesture
cannot leak state into the next one. Previews listen to the gesture, so samples
do not notify every widget that watches `CanvasInput`.

A `WidgetGesture` keeps the pointer's last position and the end of a dragged
arrow, so the views of elements hold no drag state. Code blocks still recognize
their own drags, because their editor handles pointers itself, but pass the
positions on in the same way.

It also keeps the body of a resized object from before the drag and the
total movement, so the corner returns under the pointer after going past the
minimum size. A button beside an object has no end to report. Instead, an
interrupted press blocks commands until its release has reached every widget.

This covers the tool lookup and the drawing, selection and eraser parts of
[ADR 0004](0004-delegate-canvas-input-behavior.md), with short-lived gestures
instead of its long-lived tools, and its question of who recognizes double-clicks.
ADR 0004 stays deferred for the rest: how taps on elements complete.
