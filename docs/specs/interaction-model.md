# Interaction model

Status: accepted. Two completed plans record how the rules were built and checked:
[one selection](../archive/one-selection.md) and
[canvas consistency](../archive/canvas-consistency.md).

## Scope

This specification governs supported canvas editing, controls, history,
stacking, and file workflows. Ordinary touch navigation and native control or
editor interactions are best effort; full touchscreen canvas editing is not a
supported workflow.

The [notification spec](notifications.md) governs workspace feedback cards.
The [browser canvas persistence spec](browser-canvas-persistence.md) governs
local browser saves and several windows with one library.
The [Find in canvas spec](find-in-canvas.md) governs current-canvas text
search and viewport jumps.
The [viewport restoration spec](canvas-viewport-restoration.md) governs
saving and restoring a canvas's pan and zoom across browser saves and transfers.

## Principles

These are the owner's preferences, taken from the discussions behind this spec.
Use them to judge an idea nobody has discussed yet, and to push back on a request
that goes against them, including the owner's own. The owner asked to be
challenged when a request is unusual. Say what it costs, then let them choose.

**How to read a reason.** *Why* gives the owner's own reasoning. *Why (review)*
gives an argument from a review or an agent that the owner accepted. The first is
a preference to respect. The second can be replaced by a better argument.

1. **The same action works the same way on every object.** Unified behavior and
   unified code go together. Use one shared rule instead of a case per tool. An
   exception needs a reason from how people use the app, such as quick notes being
   transparent.
2. **Judge the finished code.** Pick the option that leaves the cleanest code, not
   the smallest change or the one that already exists.
3. **Simple beats complete.** A feature can go, and this spec can change, if the
   code becomes easier to maintain. Some things are not up for removal: rotation,
   and a click bringing an Auto-on object to the front.
4. **Handle a rare edge case only if that removes code.** Otherwise leave it and
   record it under [Decided against](#decided-against). Losing someone's work is
   never a rare edge case.
5. **Give people fewer things to keep in mind.** What a click or key does should
   not depend on details such as how many objects are selected.
6. **Common actions take one click.** Less common ones can take more. Something
   people do often should never need a sequence such as right-click, then Arrange.
7. **People are not experts.** Controls are relative, not technical. The value most
   people want is the default and sits in the middle of the scale, never near its
   edge.
8. **Be generous, not pixel precise.** Thin things should be easy to hit, and close
   enough is fine for a marquee.
9. **Layout stays beside the object, formatting goes top right.** Move, Rotate,
   Arrange, Lock and Delete are layout. Color, font and width are formatting.
10. **Text is Markdown.** Only one-line fields, such as titles, are plain.
11. **Only this app matters.** "Other canvas apps do it" is not an argument.
12. **Keep on-screen text minimal.** Leave out a label that people are unlikely to
    read while they work, because it adds confusion instead of help.
13. **No backward compatibility yet.** Delete support for old saved formats instead
    of converting them.

## Acceptance criteria

- An object is selected, being typed in, or neither. Every object kind follows
  the same rules, checked by the
  [selection acceptance checks](#selection-acceptance-checks).
- Keep supported mouse, keyboard, touchpad, and stylus workflows consistent
  across creation, editing, history, menus, and arrangement.
- Apply asynchronous clipboard and image edits to surviving live targets, and
  follow the accepted asynchronous-edit ADR.
- Keep file switching and local transfer behavior consistent with the accepted
  persistence and [folder-based transfer contract](folder-based-canvas-transfers.md).
- Keep GitHub transfers manual: repository import uses the shared additive
  workflow, while checkpoint publishes the captured current canvas. Preserve
  local work when remote outcomes fail or are uncertain.

## Behavior

### Selecting and typing

The canvas holds one interaction state: a set of selected objects, or the one
text field being typed in. It never holds both.

*Why:* there used to be three overlapping states: active, selected and typing.
Commands had to guess between them, so selecting A, drawing B and pressing Delete
removed A. The owner wants selecting and typing to exclude each other, partly so
that the ring never shows around text being typed in. *Why (review):* with one
state, commands and buttons can't disagree about their target.

| State | Ring | Its own buttons and options | Keyboard |
| --- | --- | --- | --- |
| Neither | No | Hidden | Canvas shortcuts |
| Selected | Yes | Shown when it is the only selected object | Commands act on the selection |
| Typing | No | Shown | Goes to the text |

An object's buttons are Move, Rotate where supported, Arrange, Lock and Delete,
beside the object. Its formatting options are in the panel at the top right.
Arrange, Lock and Delete can be reached and pressed with the keyboard. Move and Rotate
are drag handles and need a pointer. A button does nothing on release if its press was
interrupted, such as by Escape.
A lock button or menu entry shows the icon of what it will do: a closed lock for
Lock, an open one for Unlock. The small lock in a locked frame's title is not a
button and shows the current state.

*Why:* the immediate layout actions belong next to the object, and the top right is
for formatting. *Why (review):* moving them would add a long mouse trip for every
Delete or Lock.
Resize handles and arrow points appear with the buttons.

#### Clicks

A click selects only that object, unless the click opens it for typing.

| Target | Click | Double-click |
| --- | --- | --- |
| Text | Types in its source | |
| Code body | Types in its source | |
| Media with an empty or unresolved link | Types in its URL | |
| Visible URL field of an image or link card | Types in the URL | |
| Shape | Selects | Types in its label |
| Code, PDF or frame title | Selects | Types in the title |
| Image, link card, PDF, arrow, stroke, frame border | Selects | |

*Why:* common actions take one click, and typing in Text or Code is the most common
one. Labels and titles are edited less often, so they can take two.

- Clicks, Ctrl-clicks and the Eraser use the same rule for what is under the
  pointer: only what you can see counts. The empty corners around an ellipse,
  diamond, triangle or hexagon and the hidden title strip of Code and PDF belong to
  whatever is behind them. The inside of an unfilled shape does count.
  *Why (review):* otherwise the Eraser can delete an object you never touched.
- A pen stroke, an arrow, the outside edge of a shape and both sides of a frame's
  border also count within 8 screen pixels, at any zoom. *Why:* use the same margin for everything, and make it
  generous, because a thin line is hard to hit exactly.

- Pressing the mouse button changes nothing. A click takes effect on release, a
  drag once it passes the drag distance.
- Clicking a member of a group selects only that member.
- Ctrl-click, or Cmd-click on macOS, adds an object to the selection or removes
  it, on release. It never starts typing and works on every object, including its
  handles. Dragging with Ctrl or Cmd held on an object or handle does nothing.
  While typing, the object being typed in counts as selected: Ctrl-clicking
  another object selects both, and Ctrl-clicking the same one selects it.
  *Why:* nobody should have to think about whether they are Ctrl-clicking one
  object or several, or which kind.
- Clicking empty canvas clears the selection or ends typing with nothing selected.
- Keyboard and screen-reader activation follow the click rules.
- Locking does not affect selecting or typing.

#### Ring

- Every selected object shows the same accent ring just outside its visible edge.
  *Why:* the ring means "commands act on this", so the owner does not want it around
  text being typed in.
  It follows a shape's outline, both sides of an arrow or stroke, the body and
  visible title tab of a frame, Code or PDF, and the box of anything else.
- During a marquee, only the objects it would select show the ring.
- The ring is drawn separately. It never changes an object's own colors,
  background or tint, and never shows on an object being typed in.

#### Dragging

- Dragging a selected object moves the whole selection. Dragging any other object
  first selects only that object, including the one being typed in.
- Dragging a handle keeps its object selected. If you were typing in the object,
  typing ends and it becomes selected.
- A marquee highlights what it will select and sets the selection on release.
  With Ctrl or Cmd it adds or removes objects instead. Buttons, options and the
  group popup stay hidden during a marquee.
- A marquee selects every object whose box it touches. A frame needs its border or
  title touched. *Why:* there is no point in making a marquee pixel precise.
  *Why (review):* a frame's inside can't count, or you could not marquee the objects
  in it.
- Alt-dragging selects the copies on release.
- During any drag, canvas shortcuts, browser clipboard events and Find do nothing.
  Escape and keys that control that drag still work.
- Escape cancels the drag and puts the canvas back as it was before the drag. It
  removes an Alt-drag's copies, discards an unfinished drawing and restores what
  an Eraser drag removed. The previous selection returns. If the drag ended
  typing, that object is selected instead. Canceling adds no undo step and keeps
  Redo.

#### Commands

- Delete, Cut, Copy, Duplicate, Arrange, Lock and Frame act on the selection. An
  object's own buttons and options act on that object, also while typing in it.
- Delete and Backspace both delete the selection on every platform.
- Every place that offers a command applies the same eligibility. A command with nothing eligible is disabled.
  - **Lock** locks every selected object that has no lock of its own and is not
    held by a locked frame. If there is none, it becomes Unlock and removes the
    objects' own locks. A locked frame's hold on its members ends only by
    unlocking the frame.
  - **Frame selection** needs a selection without frames or members of a locked
    frame.
- Several selected objects show a popup beside the group with the number selected
  and Arrange, Lock, Frame, Duplicate and Delete. Frame here means **Frame
  selection**. The popup uses the side a single object's buttons use when it fits,
  follows the group and stays upright. It stays fully in view while any part of
  the group is visible. *Why:* the owner wanted one popup for actions on the whole
  group, because a button beside one object is that object's button. *Why (review):*
  beside the group follows the same layout rule as a single object's buttons.

#### New objects

- Anything drawn, placed, pasted, dropped, duplicated or converted becomes the
  only selection. The exception is a Text, Code or empty Media block placed with
  its tool, or a Text made by double-clicking empty canvas. Those open for typing.
  *Why:* pressing Ctrl+D repeatedly should keep making copies. The owner first
  preferred leaving new objects unselected for simplicity, then changed this
  because selecting them also needs fewer exceptions in the code.
- A pen stroke is not selected, because the pen stays on.
- Copies of a frame select the frame without its copied contents.
- Starting a canvas paste or file drop chooses Select, clears the selection and
  ends typing. The result is selected only if, when it lands, Select is still on,
  nothing is selected or being typed in, and no press is in progress. Otherwise it
  is added unselected and leaves everything else alone. If nothing was added, the
  cleared selection does not come back.

#### Tools, Undo and Escape

- Only the Select tool can have a selection. Choosing another tool clears it and
  ends typing. Select all in another tool chooses Select first. *Why (review):* you
  have moved on to making something new, and Delete can't remove a selection you
  forgot about.
- Undo and Redo always clear the selection and end typing. *Why:* the owner had no
  preference on behavior and asked for the cleanest final code. *Why (review):*
  keeping it means saving the selection with every step.
- Undo covers what is on the canvas, not which tool is on. Undo and Redo keep the
  current tool. See [Undo and redo](#undo-and-redo).
- Each Escape does the first of these that applies: cancel a drag, end typing,
  clear the selection, return to Select. An open menu, dialog, dropdown or focused
  outline panel handles Escape before the canvas does.

### Typing

- While typing, the keyboard belongs to the text, or to an option that has focus.
  No canvas shortcut acts on objects or canvas history, even if the field has
  lost focus. Opening the file picker and Find still work. To undo a formatting
  change made while typing, end typing first.
- Ending typing keeps the text. Typing ends when you:
  - press Escape, or Enter in a title or media URL, unless an IME composition is
    active. The object becomes selected.
  - click or start a drag outside the field. The click or drag then acts as usual.
  - use a move, resize, rotate, Arrange or Lock control. The object becomes
    selected.
  - Ctrl-click, right-click an object or choose a tool.
- Using an option never ends typing, for any object. This covers everything in the
  top-right panel, including **Outline item** and **Fit to contents**, and Code's
  language picker. Choosing a value returns focus to the text and keeps its caret
  or selection. A color picker or search field keeps focus while in use.
  *Why (review):* changing the font used to close a Text but not a Code or a shape.
- Panning, zooming, the outline and presses the canvas ignores leave the field
  open.
- Every field uses the same keys: paste, Ctrl/Cmd+Z for Undo, and Ctrl/Cmd+Shift+Z
  or Ctrl+Y for Redo. The canvas uses the same Undo and Redo keys.
- The buttons beside a media URL count as part of its field. Choosing a file there
  or pasting one into the field ends typing and selects the block; closing the file picker without one doesn't.

### Selection acceptance checks

Check the finished work against every row, for each object kind it can apply to.

| ID | Do this | Expect |
| --- | --- | --- |
| S1 | Click a shape, image, arrow, stroke and frame border | Each is the only selection, with a ring and its applicable buttons |
| S2 | Click a Text and a Code | Typing starts, buttons and options show, no ring |
| S3 | Ctrl-click a Text | It is selected with a ring; typing does not start |
| S4 | Type in Text A, then Ctrl-click B | Typing ends; A and B are selected |
| S5 | Select A, draw shape B, press Delete | Only B is deleted |
| S6 | Press on an object or handle and hold still | Nothing changes until release or drag |
| S7 | Select A and B, then drag A; repeat by clicking A | The drag moves both; the click leaves only A selected |
| S8 | Select A and B, then drag C | Only C is selected and moves |
| S9 | Drag an object by its Move or resize handle, including while typing | The handle works for the whole drag; the object ends up selected. A changed media URL is the one exception: that drag only applies the link |
| S10 | Drag a marquee over one object, then more, and release | Highlights follow the marquee; controls appear only after release |
| S11 | During a marquee, move, Alt-drag and arrow point drag, press Delete, Ctrl+V, Ctrl+Z and Ctrl+F | Nothing happens |
| S12 | Press Escape during a marquee, move, resize, rotation, arrow point drag, drawing, Alt-drag and Eraser drag | The canvas and selection are as before the drag; Undo has no extra step and Redo still works |
| S13 | Select a Text and a shape in turn and press Ctrl+D twice | Two copies exist, the second is selected, and typing does not start |
| S14 | Duplicate, Alt-drag and paste a frame with contents | Only the new frame is selected |
| S15 | Draw a pen stroke with a selection made before choosing the pen | Nothing is selected and the pen stays on |
| S16 | Select objects, then choose each other tool | The selection clears |
| S17 | With the pen on, paste, then press Undo | Select turns on and the pasted object is selected. Undo removes it and Select stays on |
| S18 | Start a slow paste, then select B before it lands | The paste is added unselected; B stays selected |
| S19 | Start a slow paste, then type in a Text until it lands | Typing continues; the paste is added unselected |
| S20 | Undo and Redo a change with a selection | The selection clears each time and the tool stays the same |
| S21 | Press Escape while typing with Select on, then again | First the object is selected, then nothing is |
| S22 | Use every option while typing in Text, Code, a shape label and a frame name | Typing continues, and choosing a value returns focus with the caret or selection kept |
| S23 | Open a color picker while typing, then press Delete | The object stays |
| S24 | Double-click a Code, PDF and frame title, including on a locked object | The title opens for typing; Enter ends it and selects the object |
| S25 | Right-click a selected object, an unselected one, and empty canvas | The group is kept; only that object is selected; the selection clears and only Paste is offered |
| S26 | Open an object menu and let a slow paste land | The menu still acts on the same objects |
| S27 | Select members of a locked frame, with and without their own lock. Try Lock from the buttons, popup, menu and keyboard, and Frame selection from the popup, menu and keyboard | Everywhere: a member without its own lock can't be locked, its own lock can be removed, and Frame selection is disabled |
| S28 | Select several objects near each window edge and at several zooms | The popup sits beside the group and fully in view |
| S29 | With Auto on, click an object behind another; then Ctrl-click it to deselect it | The first click brings it to the front; deselecting does not change the order |
| S30 | With Auto off, select an object behind another | It stays behind, but its handles are visible and work |
| S31 | Select a shape and change its outline color | The new color is visible while selected |
| S32 | Click an unselected link card, then click it again; click one that was just pasted | The second click opens it; the pasted one opens on its first click |
| S33 | With the pen on, press Ctrl+A | Select turns on and everything is selected |
| S34 | Start a slow paste, choose the pen and finish a stroke before it lands | The stroke is kept, the pen stays on and the paste is added unselected |
| S35 | With the pen on and a clipboard that cannot be read, paste | An error shows, Select is on and nothing is selected |
| S36 | Ctrl-click the object being typed in | Typing ends and it is selected |
| S37 | Change the color while typing, press Escape, then Ctrl+Z | The color change is undone |
| S38 | Open an object menu, then click Zoom | The menu closes, the zoom changes and the selection stays |
| S39 | Select locked and unlocked objects together and use Lock twice | The first locks them all, the second unlocks them all |

### Shape text

- A shape label is Markdown, with the same formatting shortcuts, links and paste
  rules as a [Text block](#text-blocks). *Why:* the owner does not want plain text
  anywhere, and text should not work differently because it is inside a shape.
- Images can be pasted into a label, as in Text. While typing, the label shows its
  Markdown source in the code font. After that it shows the formatted result.
- In Select, a single click selects the shape at once and does not start typing.
  Primary-mouse double-click opens the label and places the caret at the end. A
  double-click inside an already open label keeps native word selection.
- Modifiers, controls, Space navigation, other tools, dragging, and click pairs
  that cross between empty canvas or different shapes do not open the label.
  Both presses must resolve to the same live shape. Controls invalidate pending
  recognition; navigation, interruption, tool changes, and document changes
  cancel it. Do not delay single-click routing.
- Enter adds a line, as in Text. Escape or clicking away finishes.
- A shape's options show Font, Font size, and Text color below its drawing options only when its label contains non-whitespace text. The controls appear as soon as the label qualifies, including while typing. They are not shown before drawing a shape.
- Labels default to the bundled body font at size 13 and follow the saved outline color. A label that follows the outline stays readable on a fill: work out the color people see, which is the fill over the canvas color with the label over that. Below a contrast of 4.5, the label is black or white instead, whichever reads better. Objects behind the shape are ignored. The editor, the preview and the picker show the same color. Picking a text color makes the label independent of the outline, never adjusted, and reveals **Use outline color**, which restores the link even when the label then shows as black or white. Font size offers 12, 13, 14, 16, 18, 24, 32, and 48. The Font picker uses the same catalog and bundled fallback as Text blocks.
- The label's style is saved on the shape and applies to both the editor and the preview. Changing it while typing follows the shared [typing rules](#typing). When a label becomes blank, its controls hide and any pending font choice is canceled. Retyping brings back the last saved style.
- Text wraps within the conservative bounds for its shape. Fitting preview text is vertically centered; overflowing preview content is clipped and top-aligned. The editor scrolls to keep the caret visible. Styling does not resize the shape, add an ellipsis, or truncate saved text.
- Shape copy and paste use the existing element serializer and preserve the label.
  The label editor follows the canvas wheel rules below.

### Appearance

- Settings → **Appearance** offers **Theme**. The themes are Starless Dark and Starless Light, in one list by name. New users start with Starless Dark.
- A choice applies everywhere at once, without a reload or a fade: the canvas, open dialogs and their backdrops, open menus and the browser bar. It is saved on this device. If saving fails, the choice stays until the app closes and Settings says so.
- The loading page uses the saved theme from its first frame. If the saved theme is missing, unknown or unreadable, the app and the loading page use Starless Dark.
- A shared canvas uses the viewer's own theme. Its Settings omits Appearance.
- Every panel, toolbar, menu and dialog is Glass. All glass surfaces use a faint, centered halo outside their rounded bounds; the shadow does not darken the translucent interior.
- [Surface animations](surface-animations.md) defines shared opening and closing motion, with live blur throughout the visible transition.
- [Selective canvas glass](selective-canvas-glass.md) permits Glass text and code blocks, link cards, and inline media URL cards to use a matching opaque fill instead of translucent live blur when only the canvas background can contribute. This is the sole exception to the block blur and translucency requirements below.
- Canvas colors are presets or custom colors. The presets are Default, Gray, Red, Orange, Yellow, Green, Blue, Purple and Pink. An object saves the preset's name, and each viewer sees it in the shade of their own theme. A custom color stays exact in every theme, even when it equals a preset, and the picker then marks no preset.
- New text, pen strokes, shape outlines, arrows and frames use Default. Shapes start without a fill.
- Switching themes changes how presets look. It never changes the canvas, adds an undo step or saves.
- The color picker shows a see-through color over the canvas color.
- New text and code blocks use a Glass background. Each block has its own Background option.

### Stroke width

- Pen, Arrow and Shape use the same width slider, from 1 to 20. New ones start at
  10. *Why:* people are not experts and width is relative, so the number is the same
  everywhere and the width most people want sits in the middle.
- Each tool gives 10 its own normal thickness: 2 canvas pixels for Shape and Arrow,
  8 for Pen. The other numbers scale in proportion. *Why:* a normal pen stroke is
  thicker than a normal outline.
- Width is measured on the canvas for all three. The zoom at which a pen stroke is
  drawn does not change its thickness.

### Rotation

- Text, Code, resolved images and links, PDFs and shapes can rotate. *Why:* the
  owner calls rotation a key part of the app and does not want it removed. They
  asked for shapes to share one rotation abstraction with the others instead of
  getting a copy.
- Frames, arrows and pen strokes do not rotate. *Why (review):* a frame's straight
  edges decide what is inside it.

### Text blocks

- Pasting ordinary text onto the canvas creates one Markdown block with the Text tool’s default size and background. Preserve the entire string, including surrounding whitespace and line breaks. Ignore whitespace-only text. Center the block at the captured pointer position or the viewport center if there is no pointer. One Undo removes it.

- In Select, primary mouse double-click on empty canvas creates a transparent text block at the second press position, above existing objects, and immediately focuses its Markdown editor. *Why:* a quick insert is usually a quick note, which should not look like a big text block. Both clicks must land on empty canvas; clicking an object or its controls cancels insertion. Normal Text-tool placement keeps its Glass default.
- Single clicks retain their normal target routing and timing. Any attached element-target pointer press cancels quick-text recognition, so object-to-empty and empty-to-object click pairs do not insert text. Gestures starting inside an already focused text, code, title, or media field retain native editing behavior. Menus, toolbars, option panels, transform controls, modifier selection, Space panning, and stylus input do not trigger insertion. Dragging, navigation, interruption, and tool or document changes cancel pending recognition.

- Clicking the preview opens the Markdown source editor and focuses it.
- Markdown links resolve addresses the same way as link cards.
- A Text block has a fixed height and scrolls longer text. *Why (review):* glass and
  centering need the height before the text is drawn.
- Fenced code inside Text recognizes the same language names as pasted code,
  including short ones such as `py` and `ts`.
- In the focused source editor, Cmd on macOS or Ctrl elsewhere plus B wraps a valid nonempty selection in `**`, and the same modifier plus I wraps it in `*`. The selected text and selection direction are retained; shortcuts do nothing without a valid selection or during IME composition.
- While the source editor is focused, Cmd/Ctrl+Z and Cmd/Ctrl+Shift+Z undo and redo its typing and formatting through Flutter's local text history. When typing ends, these shortcuts use canvas history.
- When typing ends, the block returns to its preview.
- Text options control font, font size, color, and background. New text blocks use the Default preset for both headings and body text; picking a preset or custom color applies it to both. The color can be translucent, as for every other object. Saved blocks without an explicit color continue to use the theme’s heading and body colors. Presets and custom colors follow the [Appearance](#appearance) rules when switching themes. The Background dropdown offers Transparent, Card, and Glass; new text blocks use Glass, and copied blocks keep their backgrounds. Transparent hides the surface, shadow, and preview border while preserving the editing border and the selection ring. Glass blurs the canvas behind its rounded bounds and retains a translucent surface, fine border, and faint exterior shadow during preview and editing. Card looks the same as Glass on an empty canvas, but it is solid, so it hides what is behind it.
- Font size appears below Font in a Text block's options after placement, including when the block is empty. The presets are 12, 13, 14, 16, 18, 24, 32, and 48, with 14 as the default. The saved size applies to the entire block. The Markdown preview uses the same base size and keeps headings and other Markdown typography distinct. The source keeps its existing font and color.
- **Outline item** adds or removes the Text block from the [canvas outline](canvas-outline.md) without changing its content or position on the canvas.
- Saved font names remain valid when a font is unavailable or absent from the current catalog. The picker preserves the saved name, and previews render the bundled font until the requested font can load.

### Code blocks

- Canvas Paste recognizes a single Markdown code fence surrounded only by whitespace. Open with at least three backticks or tildes and close with at least as many of the same character. The first word after the opening fence selects the language, defaulting to Plain Text for missing or unknown names. Preserve source indentation, internal line breaks, and blank lines. Multiple blocks or surrounding prose stay in one Markdown block.
- A new Code block starts as Plain Text, unless it was pasted from a fence with a known language.
- Use the Code tool’s fitted size and background from the start of the paste, an empty title, and visible line numbers. Center the block at the captured destination. One Undo removes it.

- Code lines never wrap; long lines scroll horizontally. Wrapping is fixed off and has no user option.
- Clicking the read-only code surface opens the source for typing. The title opens separately with a double-click.
- Dragging the read-only surface or title moves the block without leaving a code selection behind.
- The language picker shows with the block's options and buttons.
- The options panel controls line-number visibility and background. The Background dropdown offers Transparent, Card, and Glass; new code blocks use Glass, and copied blocks keep their backgrounds. The choice applies to the body, title, and line-number area. Transparent removes fills, shadows, and preview borders while retaining the editing border and the selection ring. Glass blurs the canvas behind the rounded body and visible title, with a translucent surface, fine border, and faint exterior shadow in preview and while typing. Card looks the same as Glass on an empty canvas, but it is solid, so it hides what is behind it. The line-number area never has a fill of its own. Each background change affects only that block and is one undoable operation.
- When typing ends, the block returns to its read-only preview. An empty title shows only while the block's buttons do. The title belongs to the block's layout and stacking layer; its strip remains reserved when hidden without changing the body's position, dimensions, or rotation pivot.

### Media blocks

- On Web and Linux, drag local images and PDFs onto the canvas to create new Media blocks, even over an existing block or editor. A highlighted canvas shows where drops are available. Ignore drops while the canvas is blocked, a picker, context menu, Find or Settings is open, or another route covers the canvas.
- Accept PNG, JPEG (.jpg or .jpeg), GIF, WebP and PDF within the [file size limit](size-limits.md). Skip unsupported, unreadable, oversized or corrupt items and report one error for the batch. Pasting accepts the same images and PDFs. Center the first successful file at the drop point and offset each subsequent center 24 screen pixels down and right. One Undo removes the batch.
- Following [ADR 0001](../adr/0001-cancel-unfinished-pastes.md), capture the session, position, scale and Media width before reading files. Ignore late results after session replacement or disposal. Store nothing once the target is gone; a file that was already being stored stays, unused.

- Image blocks save their aspect ratio. Importing a local image records it from the decoded file. Until the shape is known, use a 4:3 box, which is 480 by 360 at the default width, then measure the first frame and save the result without adding an undo step. A known shape keeps the block at its final size while the image loads. Changing the source clears the saved shape. An image that cannot load keeps its box and shows a broken-image icon. Its URL stays editable.
- Animated images play only while their block is mounted. They pause when the grid culls the block and resume when it returns.
- Media does not switch between separate preview and editor surfaces: its content remains visible in every state.
- Media elements save their raw source string and geometry, including the aspect ratio of images, plus [reading state and title for local PDFs](#pdf-viewing); there is no saved display kind, automatic mode, or manual Image/Link selector. Local attachments keep their exact path validation. At use time, the editor trims a copy of an external source, preserves explicit HTTP/HTTPS, maps `//host` to HTTPS, and defaults bare addresses to HTTPS. An image is shown only for a resolved HTTPS URI whose `URI.path` ends in `.png`, `.jpg`, `.jpeg`, `.gif`, or `.webp`, ignoring case; query and fragment do not affect the suffix. HTTP image-looking sources remain generic links. Unsupported schemes and unusable sources stay in the URL panel and are never loaded or opened. Do not probe remote content to infer image type. Uploading or pasting image bytes creates a local image attachment.
- Enter or leaving the URL field applies its exact text, including surrounding whitespace, as its own undo step; typing alone does not change saved content. Applying a link can change the block's size and view, so a drag that applies a changed link does nothing else. The next drag works normally. Device selection and image paste apply immediately. An image or PDF that finishes importing is its own undo step, even if you edited something else meanwhile. It never interrupts or splits a drag. Plain-text canvas paste recognizes explicit HTTP(S), protocol-relative, or link-like dotted-domain, IPv4, bracketed IPv6, or localhost text with an optional numeric port and path/query/fragment; recognition trims only for classification and stores the original clipboard string. A single fenced code block creates a Code block. Other nonblank text creates a Markdown block. Serialized clipboard, project, and library transfer preserve raw sources without URL rejection or rewriting; structural decoding and attachment validation remain enforced.
- An image shows its URL panel with its buttons; image clicks do not open links. Unresolved sources are never opened. For generic and provider link cards, a completed primary-button body click accepted by the canvas opens the resolved HTTP(S) destination in a new tab if the card was already the only selected object, and keeps it selected. Otherwise the click only selects the card. Opening uses the already resolved destination without awaiting metadata or another network request, and does not rewrite the raw source. The body cursor is click when a click would open the link, and default otherwise. URL fields and buttons retain their normal cursors and do not bubble interactions to the body. The card also keeps its accessible Open link action while it is the only selection.
- The device file button opens the picker with one click, including while the block is not selected. The URL field shows one line and scrolls sideways. Its height follows the text size. It supports normal caret movement and text selection, and pasting into it leaves out line breaks.
- A drag never opens a destination. Ctrl/Cmd selection clicks, Space panning, secondary/menu input, middle-button navigation, non-Select tools, blocked or canceled gestures, and stale targets never launch a destination. Enter or Space on a focused link card, including semantics activation, follows the same select-then-open behavior; key repeat is ignored, and Enter in the URL field only commits the edit. No double-click timing recognizer or delay is used: rapid two clicks naturally select then open once, and a later separate click opens again. If launching fails, the card stays selected; surface failures returned or thrown by the launcher, but do not promise detection of browser popup blocking or fall back to same-tab/blank-tab navigation. Returning to the canvas leaves its controls ready; browser focus switching is not guaranteed. Rotation is available for resolved images and links.
- Generic links display the resolved host and path without scheme, query, or fragment, while the full raw source remains saved. Raw text is only a display fallback when no usable URI exists. Only YouTube, Vimeo, Spotify, and SoundCloud links receive best-effort metadata from public CORS-enabled oEmbed endpoints. Use exact allowlisted hosts and one shared loader/parser and normalized metadata model. Automatic provider requests and thumbnails require normalized HTTPS URLs no longer than 2048 characters, no parsed user information, and either the default port or port 443. Bare provider addresses may be resolved to HTTPS for matching; explicit HTTP does not qualify. Build canonical provider requests without unrelated query parameters or fragments. Enforce bounded metadata sizes, accept only bounded plain-text metadata and explicitly HTTPS thumbnails from allowlisted hosts under the same URL, user-information, and port limits, and ignore returned HTML. Other links receive no metadata, network, or image-type probe.
- Provider metadata requests start only when a card is visible. Apply a five-second timeout with no retries; on failure, show generic host/path content in the unchanged provider footprint. Retain source-keyed runtime metadata and thumbnail resources across culling, and ignore completions for changed raw sources, removed cards, or replaced documents. Metadata and thumbnail results never change geometry or add history entries.
- Link cards do not play media or embed iframe players. Provider metadata and thumbnails are runtime-only, are not stored in canvas documents or ZIP exports, and may be unavailable offline. Requests to a supported provider disclose the canonical media URL to that provider.
- Enriched provider cards default to 480 by 360; generic links default to 480 by 80. Each footprint stays fixed while loading and after failure and scales proportionally with width. Images and links share their movement, rotation, and resize behavior; resizing these blocks enforces a 200px minimum width. Saved media widths from 120px remain valid and render unchanged until resized. Image and link resize preserves content proportions and follows the element's rotated axes.

#### PDF viewing

Implemented on web and Linux desktop. See the [verification record](../archive/pdf-media.md).

- Label the empty block **Media** with **Choose file** and the existing URL entry. Show the drop hint on hover and during a drag. Use a compact upload button at large text sizes. Pick or drop a local PDF to view it in the block. External PDF URLs stay generic links. Never fetch them to identify or render a PDF.
- Show continuous vertical pages in a 480 × 640 default viewport fitted to width. Resize width and height independently along the rotated axes, down to 280 × 160. Reader zoom ranges from 50% to 400%. Canvas zoom scales the entire block independently of reader zoom.
- The title and body look like a [Card](#code-blocks) around the pages.
- Use the Code title tab and its editing, dragging and empty-title behavior. Start with the original filename without its final extension. Renaming the title never renames the attachment.
- Keep the shared vertical buttons outside on the left and the resize handle at bottom right. Float previous page, editable current page and total, next page, zoom out, zoom percentage, zoom in and fit-to-width inside the top right. Show them with the block's buttons, fixed to the viewport as pages scroll underneath. Show the scrollbar during interaction. Hiding the controls does not move the page.
- Follow the wheel routing below even when the block is not selected. Dragging a page moves the block. Space-drag follows the [canvas rule](#drag-and-selection-rules). Reader controls and title edits consume their own input. The page number is a reader control: the block stays selected while it has keyboard focus.
- Save each block’s page, fractional position within the page and zoom relative to fit-to-width (100%). Keep the same passage visible across resize, culling, selection changes, file switches, restart, export and import. Reading does not add undo steps. A replacement PDF starts at the beginning. Show an in-block error for missing or unreadable attachments and preserve the reference.
- V1 is view-only. Exclude selection of PDF text, editing, annotations, highlighting, search, thumbnails, password entry and remote embedding.

### Pen strokes

- The pen remains enabled after each stroke until it is toggled off, another tool is chosen, or Escape is pressed.
- An existing stroke has the color and width options. Edits affect only that stroke. It has no resize handle.
- Strokes follow the shared [selection rules](#selecting-and-typing), including plain clicks, near their line.

### Undo and redo

- Undo and redo clear the selection and end typing while preserving surviving objects of the same ID and type, their controllers, scroll positions, and loaded images. Changed image sources and restored deleted objects load normally. File switching and imports replace the document completely.

- [Pending asynchronous edits follow the accepted decision](../adr/0001-cancel-unfinished-pastes.md). Field pastes use the target's live selection; canvas pastes keep their captured destination, and Cut uses its captured targets after a successful clipboard write while the session remains live. Field, selection, tool, focus, and undo/redo changes do not cancel pending clipboard reads or image uploads. Ignore completions after session end or target removal/disposal. Check the target before storing a file; one that was already being stored stays, unused. Live-operation failures keep their existing feedback. Ordinary image loads continue to use their separate source lifetimes.

- Canvas history groups text, code, shape-label and frame-name changes by logical field.
  Moving between code source and title, ending editing, or starting another
  document operation closes the group. Temporary browser focus loss does not
  split it. Opening or closing an unchanged shape editor creates no content
  history entry. Text saves through the session as it changes; undo restores
  saved label content and clears editing as required by document restoration.
  A placement is separate from subsequent typing.

- Undo and Redo cover canvas content only. Choosing a tool, drawing defaults and the
  selection are not undo steps and do not clear Redo. Undo and Redo keep the current
  tool. *Why:* the owner once included tool choices on purpose, but had no strong
  view on it and accepted dropping them because it simplifies the code.
  *Why (review):* undoing something and then picking the pen should not destroy Redo.
- Dragging a slider or picking in a color field previews live and becomes one undo
  step when you let go. Escape restores the old value. Ending on the value you
  started with adds no step. *Why:* as long as you are dragging, it doesn't count.
- An image, PDF or font that finishes loading while you do something else is its own
  undo step. It neither ends nor splits what you are doing, and Escape does not remove
  it. An image pasted into a text is part of the edit under way instead.
- Choosing the value an option already has does nothing, so it does not split typing
  into two undo steps.
- History keeps the latest 50 operations. A new edit clears Redo. Switching files or
  replacing a document resets history and tools.

### Arrows

- Arrow endpoints can attach to blocks and follow their geometry. See [arrow attachments](arrow-attachments.md) for snapping, editing, and clipboard behavior.
- Drawing an arrow returns to the select tool.
- Arrow options set the color, solid or dashed shaft style, and width for newly drawn arrows.
- An existing arrow has the same options; edits affect only that arrow and keep its arrowhead solid.
- Hold the primary mouse button and drag to draw an arrow. Each secondary-button press while the primary remains held fixes a Bézier control handle at the cursor; the arrowhead continues following the cursor. Holding the secondary button adds only one handle. Releasing the primary commits the arrow, even if the secondary remains held.
- Drawing without secondary clicks keeps the automatic bend. The first click replaces that bend with a fixed control handle; further clicks add handles in order. Added handles and guides appear during drawing.
- Curves use smooth quadratic Bézier sections joined at midpoints between controls. Handles pull the curve toward them and affect nearby bends; the curve does not have to pass through them.
- An arrow that is the only selection shows its start, all control handles, and arrowhead with Bézier guides. Primary-button dragging a point reshapes only that arrow and forms one undoable operation. Secondary dragging by itself still pans the canvas.
- Dashed gaps remain part of the arrow's pointer target.

### Duplicate objects

- Press Ctrl+D (Cmd+D on macOS) with no other modifiers to duplicate the
  selection. Each press places
  the copies 24 screen pixels down and right of their originals at any zoom.
  With no target, nothing changes. Focused editors and open menus keep keyboard
  priority. On the web this shortcut suppresses the browser bookmark action.
- In Select, hold Alt (Option on macOS) when pressing an object or its Move
  handle and drag to move a copy. Dragging a selected object copies its group.
  A click alone makes no copy. Releasing Alt during the drag keeps moving the
  same copies. Some Linux window managers reserve Alt-drag for moving windows.
  Use Ctrl+D there if the canvas does not receive the drag.
- Both actions leave the copies selected, reuse local attachment
  references and leave the clipboard unchanged. Each duplication takes one
  undo step, including movement and any drop into a frame. A copy joins the frame it
  lands on, with either action. *Why:* the owner was fine with either result and
  asked for the easiest. *Why (review):* Alt-drag already works this way, and a copy
  left out of the frame stays behind when the frame moves. See
  [Frames](frames.md#deletion-clipboard-and-undoredo) for membership, locks,
  arrow connections and Outline behavior.

### Drag and selection rules

- [Selecting and typing](#selecting-and-typing) covers what a click or drag
  selects. Strokes and arrows respond only near their line; empty space in their
  bounds belongs to whatever is below.
- While a menu or file picker is open, Escape follows that surface's dismissal
  rules first.
- Resizing affects one block. Past the minimum size the corner waits until the pointer
  comes back to it.
- Movement remains aligned with screen direction under canvas zoom and element rotation. Screen deltas are converted to canvas coordinates before persistence.
- Transform controls rotate with their block and remain anchored to its top-left corner.
- An unmodified vertical mouse wheel over a text block, code block, PDF viewport, or shape
  text editor scrolls its content if it can move in that direction. If there is
  no overflow or the content is already at that edge, the wheel pans the
  canvas instead. A single wheel event does not move both.
- Tool-option panels contain pointer scrolling, including at their scroll
  limits or when no scrolling is needed.
- Focused dropdown triggers open with Up, Down, Enter, or Space. Plain dropdowns focus the selected option and use Flutter's menu navigation. Searchable dropdowns keep typing focus in the search field: Enter would choose the first result until an arrow moves, so the first Down goes to the second result and the first Up to the last; subsequent arrows move one result and stop at the ends, scrolling it into view. Enter chooses the highlighted result, or the first match before navigation. While the keyboard is in use, an outline marks the result Enter would choose. Hovering results keeps search focused without moving the keyboard highlight. The search field stays visible while the results list shrinks to fit short windows. Typing resets navigation; no results makes arrows and Enter do nothing. Escape dismisses without changing the value and restores trigger focus. Open dropdowns own keyboard input before canvas commands.
- Dropdowns, context menus, and submenus absorb pointer scrolling over their contents, search fields, and padding, including at either scroll limit or when no scrolling is needed.
- Primary-button gestures select, open and move objects. In the Select tool, a secondary click opens the object menu; secondary dragging still pans. Drawing tools retain their secondary-button gestures.
- Holding Space and dragging with the primary button pans the canvas in every tool except Select, including over existing elements. A drag that starts this way never draws, places or erases, even if Space is released first. Pressing Space during a drawing does not interrupt it. Changing tools while Space is held does not release it. Open fields keep their own use of Space. In tools other than Select, Space pans even if a button has focus; Enter presses the button.
- Middle-button dragging pans the canvas. Middle clicks do not invoke browser defaults such as Linux primary-selection paste, including over fields; ordinary clicks and keyboard or menu paste remain unchanged.

### Stacking order

- Document order runs from back to front. New and pasted non-frame objects append at the front; pasted objects preserve their internal order.
- Typing in a non-frame object temporarily brings the whole block, including its title, above the stack for painting and pointer targeting. Selecting does not. Resize handles and arrow points always paint and respond above every object, so a covered object can still be resized.
- Auto is a saved per-object setting, enabled by default for every non-frame element, including elements loaded without an explicit setting. Clicks, right-clicks, typing, and transforms bring Auto-on objects permanently to the front. So does a Ctrl-click that adds an object. Hover, marquee selection, a Ctrl-click that removes an object, and canvas navigation do not change layers. Saving and reopening preserve document order. *Why:* the owner calls this crucial, because Auto should have no friction. If something is half covered and you want to see what it is, one click should show it. Dragging it to an empty spot, or a right-click and then Arrange, takes far too long.
- Interaction inside an open text or code editor and Markdown link clicks also promote the block without restarting editing or changing link behavior. Content edits, including completed pastes, promote the block; restoring saved content and changing only the text selection do not.
- Dragging a selected group promotes only its Auto-on members, retaining their relative order. Auto-off members keep their saved layers.
- Each automatic promotion is undoable. A drag or transform and its promotion share one undo step; interactions that do not change order add no history entry.
- Entering Arrange ends typing, which reveals the saved order before the menu opens or a shortcut changes it. Arrange changes stay visible after dismissal.
- The Layers control between Rotate and Delete opens a titled Arrange popover beside the object's buttons, preferring the left when it fits. The group popup's Arrange opens the same popover for the whole group. The popover stays upright and within the viewport under zoom and rotation and uses the app's Glass surface. Escape dismissal keeps the selection; outside clicks follow the normal click and drag rules.
- For non-frame targets, Arrange starts with an Auto switch using the same slider toggle as line numbers. For a group it shows on only when every target has Auto enabled; toggling applies to all selected targets and keeps the menu open. Enabling Auto immediately brings the targets to the front as one undo step; disabling it retains their order.
- Arrange also offers Bring Forward, Send Backward, Bring to Front, and Send to Back. Forward and Backward cross the nearest overlapping object; Front and Back move to the ends of the stack. Groups retain their internal order, and other objects retain theirs. A manual command or shortcut that changes order disables Auto for its targets.
- Both the right-click Arrange submenu and the Layers-control Arrange popover stay open after manual commands, Auto toggles, and keyboard activation, including arrangement shortcuts. Each action updates the visible saved order, Auto switch, and command availability immediately.
- Each successful Arrange command saves the order and Auto settings together as one undo step. Commands that cannot change order are disabled regardless of Auto; their shortcuts leave order and Auto unchanged and make no history entry. Use the Auto switch to disable Auto without changing order. If an object's layout size is not known, overlap commands are disabled; stack-end commands remain available when they can change order.
- Cmd on macOS, or Ctrl elsewhere, plus `]` brings forward and `[` sends backward. Adding Shift brings to front or sends to back. Shortcuts target the selection and support key repeat. Open text fields keep these keys while the menu is closed.

### Object context menu

- In the Select tool, secondary-button release on an object opens a menu containing Cut, Copy, Paste, Arrange, and Delete when movement stays within 4 logical pixels of the press position. The canvas stays still within that distance; crossing it commits to panning, even if the pointer returns to the press position. Right-clicking empty canvas clears the selection, ends typing and opens a Paste-only menu.
- The context menu alone offers **Convert to code** for one or more Text blocks or **Convert to text** for one or more Code blocks. Mixed selections and other objects offer neither action. Conversion keeps position, rotation, stacking order, Auto, background, and attached arrows. The converted blocks remain selected. One Undo restores the entire selection’s original blocks and outline entries.
- **Convert to code** unwraps a single fenced block just like Paste. Otherwise it keeps the Markdown source as Plain Text. Inline Markdown image references become literal text. Use the current dimensions with a minimum of 280 × 240, an empty title, and visible line numbers. Remove converted blocks from the [outline](canvas-outline.md) and promote surviving descendants in place.
- **Convert to text** uses raw source for Plain Text and a language-tagged backtick fence longer than any run of backticks in the source for other languages. Use the code body’s dimensions and the default Text font and color.
- Right-clicking a selected object targets its selected group. Right-clicking any other object, including the one being typed in, makes it the only selection.
- Right-clicking an editor preserves its content, ends typing, and transfers keyboard focus to the menu. Editor context menus do not compete with the canvas menu. Menu clicks count as object-control interaction.
- Menus stay upright and use screen coordinates under zoom and rotation. Hover, click, arrow keys, and Enter use Flutter's menu navigation. While open, the menu owns keyboard input and Cut, Copy, Delete, and Arrange shortcuts act on the selection. The menu closes if the selection changes in any other way. Paste uses the canvas location captured on opening, including under zoom. The first enabled item receives focus.
- Menu actions close the menu before dispatch, except Arrange commands, Auto toggles, and arrangement shortcuts, which keep it open for repeated use. Cut deletes its captured targets only after a successful clipboard write while the original session is live. If that session has ended, Cut leaves the originals untouched even if its system clipboard write finishes. Failed access shows the existing clipboard error. Copy leaves the document unchanged. Cut, Delete, and Paste each save as one undoable operation. Delete is immediate and Undo restores it.
- Paste checks for serialized canvas objects, image bytes, link-like text, a single fenced code block, then ordinary nonblank Markdown text, in that order. A malformed Elseplane payload shows a clipboard error and inserts nothing. Inserted content is centered at the captured menu location and follows the [new object rules](#new-objects). Pointer movement during a clipboard read does not change the destination; leaving the logical canvas context does not cancel pending insertion or cutting. Clipboard menu actions are disabled when direct clipboard access is unavailable, while browser clipboard events retain native shortcut access.
- Outside clicks dismiss object menus and the standalone Arrange popover and continue through normal interactions. On the canvas they follow the usual click and drag rules. Outside clicks on page controls keep the selection and perform the control action. Escape dismisses the current menu level while preserving selection. Navigation, tool changes, file-picker opening, target deletion, document replacement, and leaving the page close menus.

### Touch and supported input

- Canvas editing is supported with mouse, keyboard, touchpad, and stylus.
- Ordinary Flutter touch navigation and native control/editor interactions are best effort, not a supported canvas-editing workflow. Do not globally block touch on buttons, menus, text fields, scrolling, or accessibility surfaces.
- Finger input must not independently start Plane's custom canvas edits while Grid handles touch navigation. There is no touch-only Select mode or discovery, custom touch pan or marquee, finger drawing or erasing, object/control manipulation, touch-release placement, finger double-tap text insertion, or guaranteed two-finger takeover, anchoring, or frame behavior. Mouse double-click text insertion remains supported.

### Canvas files

- Clicking the canvas title or pressing Cmd+P on macOS, Ctrl+P elsewhere, opens the file picker, including while editing. Opening ends the current interaction and reads the latest file list. The picker also opens if the canvas can't be saved. Opening and switching do not wait for pending clipboard reads or image uploads. Pending work has no completion or persistence guarantee; switching or disposing the original session prevents late writes to that session. If saving fails on a switch, the current canvas stays open for retry. Hovering the title reveals its folder path. The shortcut ends editing just like clicking the title; open dropdowns and modal dialogs retain keyboard priority.
- The picker is titled **Explorer**. It initially focuses the current canvas and scrolls it into view. Up and Down move through visible rows without wrapping or switching files. Right expands a folder or enters its first child; Left collapses a folder or moves to its parent. Enter opens the focused canvas or toggles the focused folder. Keyboard focus is separate from the current-file marker; focused rows stay visible. Name fields retain normal editing keys, and menus and confirmation dialogs own keyboard navigation. Tree navigation is disabled while saving.
- Clicking a canvas saves the current file and opens the chosen one. Each file has separate contents; switching clears undo and selection state.
- Clicking a folder expands or collapses it. Header actions create root-level canvases and folders; right-click a folder to create items inside it.
- Debug builds also show a Demo header button beside New folder and Close. Activating it loads the bundled sample on demand (not at startup), including its image, into a new root-level canvas and opens it. Names use Demo, Demo 2, and the first available numbered suffix; existing canvases are preserved. The button and sample-loading action are debug-only; the ZIP asset is included in all build modes and is not loaded in release or profile builds.
- Names are edited inline. Enter or clicking away saves; Escape or an empty name cancels. After the existing whitespace handling, sibling names are compared case-sensitively: `School` and `school` are distinct, while exact duplicate sibling names are rejected. Clicking another canvas saves the edit and opens that canvas. Right-click an item to rename or delete it; deletion requires confirmation.
- Drag a file or folder above or below a row to place it beside that item. Drop on the center of a folder row to move inside it. A folder moves with its contents; moves that create a folder cycle or duplicate sibling name are rejected.
- While the picker is open, keyboard input belongs to the picker. Escape, the close button, or clicking outside dismisses it; a pending nonempty name is saved before click-away dismissal, while Escape in a name field cancels only that edit.
- Files, folders and the last-opened canvas persist in this browser or in the
  separate [Linux workspace](desktop-support.md). Failed saves keep the
  current canvas open and preserve entered names for retry.
- Settings > Data offers one Import action and exports the current canvas or whole library as ZIP. Current-canvas downloads remain `canvas.elseplane.zip`; whole-library downloads remain `library.elseplane.zip`; both use `application/zip`. Local input is a standalone `.canvas.json` or a ZIP. ZIPs contain one root-relative tree of direct versioned `CanvasDocument` JSON files and sibling `attachments/<uuid>.<ext>` files; references stay relative and external URLs stay external. ZIP is a container, not a document format. Base64 JSON transfers are unsupported. See the accepted [canvas document and media decision](../adr/0002-separate-documents-and-media.md) for the enduring separation rationale and the [folder-based transfer specification](folder-based-canvas-transfers.md) for the tree format.
- Import validates the complete candidate, paths, entry kinds, archive integrity, and [size limits](size-limits.md) before writes. It skips only a canvas with invalid UTF-8, JSON, or document schema; unsafe paths, structural conflicts, read failures, and size or archive failures reject preparation. Local import is additive: local extras and current selection remain. One confirmation lists all valid same-path canvas collisions; **Overwrite and import** keeps existing file IDs, and **Cancel** causes zero import writes. No collisions means no dialog. Available referenced attachments are stored without decoding; missing bytes preserve references. If a name already holds another file, both are kept: the imported canvases use a new name made from the contents, so importing twice gives the same result. A failed write or metadata save leaves the library and every stored file unchanged, and may leave unused new files. The current canvas is replaced only after an overwritten document is durably saved. An imported file that was missing loads in the open canvas without clearing its history.
- Imports and GitHub actions remain manual. First end the open field, so a link that was just typed is included, but do not wait for pending clipboard or image work. An import saves the open canvas before it starts. An export holds the open canvas with its unsaved changes, and exporting the canvas works even while saving fails.
- Block canvas input only while an edit could get lost, never for a whole upload or
  export. Input always comes back after a failure or a cancel, and when the person
  returns to the page with the browser's Back button.

### A canvas open in another window

In the browser, a canvas can be edited in one window at a time, the newest one that
opened it. See [several windows](browser-canvas-persistence.md#several-windows) for
what each window shows and when. This section covers the cover itself.

- The cover is a small dialog over the dimmed canvas. The canvas stays visible as it
  was, and reacts to nothing: no typing, shortcuts, drops, pastes, panning or zooming,
  and no Commit. Keyboard focus stays in the dialog and starts on its main button.
- Escape and clicks outside don't dismiss it. It goes away once this window has a
  canvas again.
- A drag or typing ends when the canvas is lost, and its result counts as unsaved work.
  A paste that is still running is dropped, as when
  [leaving a canvas](../adr/0001-cancel-unfinished-pastes.md).
- **Use here** takes the canvas back. If that fails, the cover stays and says **Could
  not open canvas. Please try again.**
- **Choose canvas** opens Explorer. Closing it without a choice returns to the cover.
  Choosing the covered canvas does the same as **Use here**.
- The cover waits behind an Explorer that is already open.

### GitHub canvas transfers

- Linux shows a GitHub Sync unavailable notice instead of GitHub controls.
  On the production web app, Settings shows [Sync](github-sync-ux.md) when an HTTPS
  mediator and a public GitHub App slug are configured. The Docker app uses
  its own HTTPS origin for the mediator. Sync handles OAuth, account, repository,
  and import actions. Transfers are manual, and GitHub does one thing at a time.
- Connecting ends the open field and saves the canvas before leaving the page. If
  saving fails or an import or export is still being stored, the page stays and says
  why. The authorization
  URL must use GitHub's expected HTTPS endpoint. On return, the completion marker
  opens Sync and the account is verified. Discovery covers all accessible
  installations and repositories without a broad repository-scope gate. Access
  tokens and installation IDs stay in memory. Direct logout retains the saved
  destination for reconnection with the same account. A failed logout offers an
  inline retry.
- The searchable dropdown filters authorized repositories. Choosing an entry
  validates and saves it for both Import and Commit. An invalid choice leaves
  the saved destination in place. Sync displays repository visibility and the
  default branch and offers an explicit refresh. After a valid choice, Sync
  offers the **Import from GitHub** action. Selecting a repository never starts
  an import automatically.
- **Manage GitHub access** shows installation choices in an
  [anchored menu](github-sync-ux.md#sync-settings) when applicable.
  The validated install or management URL opens in a separate tab. Refresh
  discovery after changing access on GitHub.
- Repository selection verifies the account, repository identity, selected
  installation membership and default branch. Import and Commit read the latest
  head of the saved branch without repeating installation discovery. A changed
  default requires reselection once detected by refresh or reload. An empty
  repository needs an initial commit on GitHub before use. Read access enables
  Import. Commit requires verified Contents write and push access and an active
  repository. GitHub enforces current permissions and branch rules.
- Import reads the whole repository from the saved branch and uses
  the shared additive merge. One [GitHub import dialog](github-sync-ux.md#import)
  handles preparation, confirmation, saving, and the result. Confirmation is
  required even without collisions; if any paths collide, list them. Canceling before saving leaves local data
  untouched. Keep the dialog open while saving. A successful import records
  baselines for the imported canvases. A truncated tree cannot be imported.
- The signed-in account's selected destination gives the current canvas an
  uncommitted-changes marker when its canvas path or document content
  differs from its local baseline, or when it has no baseline
  for that account, repository, and branch. Content includes stacking order,
  background, and outline but not pan and zoom. Undoing back to the committed
  content clears the marker. Autosave leaves that comparison intact. Clicking or tapping the title, its padding, or the asterisk opens
  the explorer. Hover or keyboard focus reveals **Commit** beside the title
  when it fits or directly below it without moving the title. The marked title
  shows a path tooltip only when clipped, with space between the tooltip and
  **Commit**. On touch-only browsers, **Commit** is visible whenever committing
  is available.
- Commit asks for a message, then captures the canvas as it is at that moment and
  publishes the full local `.canvas.json` path and included
  referenced attachments in one commit. If the branch already holds those
  exact files, report that and skip the commit. Existing regular blobs at output paths may be
  overwritten. Unrelated files and paths from before a rename or move stay in the
  repository. Structural conflicts stop before uploads or a branch update.
  External media URLs stay external.
- Once the message is submitted, let the user pan, zoom, edit and undo as usual. Later
  edits save locally and do not change what is being published.
- During a commit, switching canvases, Explorer, local import and export work as usual.
  Another commit shows a [workspace notification](notifications.md#github-commit-feedback)
  and is not queued. Keep the GitHub account and destination unchanged while
  committing.
- A confirmed commit records the captured version. The marker clears when the
  current version matches it. Canvas feedback reports confirmed success; if the
  local baseline save fails, a persistent warning reports both outcomes. Neither
  confirmed outcome offers a commit link. An uncertain branch update keeps the
  marker and offers **Check GitHub** with a duplicate-commit warning. Remote
  writes are never retried automatically.

### Frames and pinned elements

Follow [Frames](frames.md) for targeting, controls and membership. F draws a
hollow frame. Ctrl/Cmd+G wraps the selection and Ctrl/Cmd+Shift+G ungroups.
Only the tab and the border, with the shared [click margin](#clicks), target the wrapper. Double-click
the tab to rename. Frames start at the back with Arrange Auto fixed off and
never lift. Manual Arrange uses the same stack. Mixed Arrange Auto affects
only non-frames.

Click placement uses the insertion point. Centered placement and successful
drops resolve Auto membership by body center or both arrow ends, including
endpoint edits. Preview while dragging and commit with movement in one undo
step. Explicit membership freezes ownership until Auto is enabled. Resize and
frame motion never redetect. Delete or ungroup releases surviving members to
Auto without immediate adoption. Mixed Ungroup removes wrappers first.
The clipboard expands frames on Copy and Cut, preserves internal relationships
only and pastes unlocked without detection or Outline insertion. The wrapper
menu offers Cut like any other object's. Conversion preserves pins and membership.

Ctrl/Cmd+Shift+L toggles explicit pins, locking all unless all are pinned.
Locked owners prevent membership changes and pin members. Skip pinned items
during transforms and erasing. Selection, content edits and deliberate removal
remain available. Drawing can adopt an independently pinned Auto element.

## Decided against

Don't propose these again without a new argument. Reasons follow the
[same labels](#principles) as above.

| Idea | Why not | Reconsider if |
| --- | --- | --- |
| Remove rotation | *Why:* a key part of the app | The owner raises it |
| Keep shape labels, or any longer text, as plain text | *Why:* the owner does not want plain text anywhere | The owner raises it |
| Stop clicks from bringing Auto-on objects to the front | *Why:* one click should show a half-covered object, without moving it or opening Arrange | The owner raises it |
| Show the ring while typing | *Why:* the ring is for selected objects, and selecting and typing exclude each other | The owner raises it |
| Open Text and Code with a double-click, or labels and titles with one click | *Why:* common actions take one click, less common ones can take more, and changing it does not simplify the code | People often start typing by accident |
| Move Arrange, Lock and Delete to the top right | *Why:* layout stays beside the object; the top right is for formatting | |
| Leave new, pasted and duplicated objects unselected | *Why:* repeated Ctrl+D must work. The owner chose this first, then reversed it | |
| Shift-click to add to the selection | *Why:* what other apps do is not an argument. *Why (review):* Shift-click already extends a text selection, and one key with one meaning is simpler | People miss it |
| Restore the selection after Undo | *Why (review):* it has to be saved with every step | Undo and retry becomes a common complaint |
| Make tool choices undo steps | *Why:* leaving them out simplifies the code | |
| Pixel-precise marquee | *Why:* no point in being that precise, and boxes are easier | |
| Catch every thin line during a very fast Eraser drag | *Why:* not a big deal at that speed, and it adds code | A fix removes code |
| Let Space press a focused button while a drawing tool is on | *Why:* fine to live with unless the fix deletes code. *Why (review):* Enter still works | A fix removes code |
| Block Alt- or Shift-clicks on an already selected link card | *Why:* Alt-drag makes copies as expected. *Why (review):* only a perfectly still click opens the link, which is rare and harmless | |
| Wait for or cancel a slow paste that lands during a drag | *Why:* a rare case, so it is only [recorded](../backlog.md) | People run into it |
| Measure exact sizes before centering a paste | *Why:* the real size may not be known yet. *Why (review):* it almost always is, so little would improve | Pastes land visibly off center |
| Make a quick note a card, shorter, or the same as the Text tool's block | *Why:* it is meant to look like a quick note. The owner wants to leave it alone for now, and was unsure about making all Text transparent | The owner wants to revisit it |
| Title the options panel "This arrow" or "New arrows" | *Why:* keep text minimal. Someone drawing an arrow won't stop to read a title, so it adds confusion and tells them little | |
| Show real thickness on the width slider, or use 10 steps | *Why:* width is relative, and fewer steps save nothing | |
| Save slider changes after a delay | *Why:* one step when you let go is simpler to reason about | |
| Make deleting a frame delete its contents | *Why:* removing just the frame is easier to handle. See [Frames](frames.md#deletion-clipboard-and-undoredo) | |
| Convert or keep opening canvases in old formats | *Why:* there are none to keep | The app has users with saved canvases |
| Text blocks that grow with their text | *Why:* only old saved blocks did this, so it was backward compatibility | |
