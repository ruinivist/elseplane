# Gestures

One class for each thing a press on the canvas can become, such as drawing a
shape or selecting with a marquee. An object here lives for one press.

**Belongs here:** state that matters only during that press, and recognizing a
double-click.

**Goes elsewhere:** choosing which gesture starts (`CanvasInput`, one folder up),
drawing its preview (`elements/`), shared calculations (`geometry/`).

The [gesture guide](AGENTS.md) has the rules.
