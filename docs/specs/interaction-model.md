# Interaction model

Status: accepted. The rules in [Selecting and typing](#selecting-and-typing) are
accepted but not implemented yet. The [one selection plan](../plans/one-selection.md)
tracks the change.

## Scope

This specification governs supported canvas editing, controls, history,
stacking, and file workflows. Ordinary touch navigation and native control or
editor interactions are best effort; full touchscreen canvas editing is not a
supported workflow.

The [notification spec](notifications.md) governs workspace feedback cards.
The [browser canvas persistence spec](browser-canvas-persistence.md) governs
local browser saves.
The [Find in canvas spec](find-in-canvas.md) governs current-canvas text
search and viewport jumps.
The [viewport restoration spec](canvas-viewport-restoration.md) governs
saving and restoring a canvas's pan and zoom across browser saves and transfers.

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

| State | Ring | Its own buttons and options | Keyboard |
| --- | --- | --- | --- |
| Neither | No | Hidden | Canvas shortcuts |
| Selected | Yes | Shown when it is the only selected object | Commands act on the selection |
| Typing | No | Shown | Goes to the text |

An object's buttons are Move, Rotate where supported, Arrange, Lock and Delete,
beside the object. Its formatting options are in the panel at the top right.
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

- Pressing the mouse button changes nothing. A click takes effect on release, a
  drag once it passes the drag distance.
- Clicking a member of a group selects only that member.
- Ctrl-click, or Cmd-click on macOS, adds an object to the selection or removes
  it, on release. It never starts typing and works on every object, including its
  handles. Dragging with Ctrl or Cmd held on an object or handle does nothing.
  While typing, the object being typed in counts as selected: Ctrl-clicking
  another object selects both, and Ctrl-clicking the same one selects it.
- Clicking empty canvas clears the selection or ends typing with nothing selected.
- Keyboard and screen-reader activation follow the click rules.
- Locking does not affect selecting or typing.

#### Ring

- Every selected object shows the same accent ring just outside its visible edge.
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
  the group is visible.

#### New objects

- Anything drawn, placed, pasted, dropped, duplicated or converted becomes the
  only selection. The exception is a Text, Code or empty Media block placed with
  its tool, or a Text made by double-clicking empty canvas. Those open for typing.
- A pen stroke is not selected, because the pen stays on.
- Copies of a frame select the frame without its copied contents.
- Starting a canvas paste or file drop chooses Select, clears the selection and
  ends typing. The result is selected only if, when it lands, Select is still on,
  nothing is selected or being typed in, and no press is in progress. Otherwise it
  is added unselected and leaves everything else alone. If nothing was added, the
  cleared selection does not come back.

#### Tools, Undo and Escape

- Only the Select tool can have a selection. Choosing another tool clears it and
  ends typing. Select all in another tool chooses Select first.
- Undo and Redo always clear the selection and end typing.
- Each Escape does the first of these that applies: cancel a drag, end typing,
  clear the selection, return to Select. An open menu, dialog, dropdown or focused
  outline panel handles Escape before the canvas does.

### Typing

- While typing, the keyboard belongs to the text, or to an option that has focus.
  No canvas shortcut acts on objects or canvas history, even if the field has
  lost focus. Opening the file picker and Find still work. To undo a formatting
  change made while typing, end typing first.
- Ending typing keeps the text. Typing ends when you:
  - press Escape, or Enter in a title, media URL or shape label, unless an IME
    composition is active. The object becomes selected.
  - click or start a drag outside the field. The click or drag then acts as usual.
  - use a move, resize, rotate, Arrange or Lock control. The object becomes
    selected.
  - Ctrl-click, right-click an object or choose a tool.
- Using an option never ends typing, for any object. This covers everything in the
  top-right panel, including **Outline item** and **Fit to contents**, and Code's
  language picker. Choosing a value returns focus to the text and keeps its caret
  or selection. A color picker or search field keeps focus while in use.
- Panning, zooming, the outline and presses the canvas ignores leave the field
  open.
- The buttons beside a media URL count as part of its field. Choosing a file there
  ends typing and selects the block; closing the file picker without one doesn't.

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
| S17 | With the pen on, paste | Select turns on and the pasted object is selected. Undo removes it, and another Undo returns to the pen |
| S18 | Start a slow paste, then select B before it lands | The paste is added unselected; B stays selected |
| S19 | Start a slow paste, then type in a Text until it lands | Typing continues; the paste is added unselected |
| S20 | Undo and Redo a change, and a tool choice, with a selection | The selection clears each time |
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

- Shapes keep a plain-text label in their saved value. In Select, a single click
  selects the shape at once and does not enter editing. Primary-mouse
  double-click on a shape enters or re-enters editing and places the caret at the
  end. A double-click inside an already focused editor keeps native word
  selection.
- Modifiers, controls, Space navigation, other tools, dragging, and click pairs
  that cross between empty canvas or different shapes do not enter editing.
  Both presses must resolve to the same live shape. Controls invalidate pending
  recognition; navigation, interruption, tool changes, and document changes
  cancel it. Do not delay single-click routing.
- Labels are plain text, not Markdown. A shape's options show Font, Font size, and Text color below its drawing options only when its label contains non-whitespace text. The controls appear as soon as the label qualifies, including while typing. They are not shown before drawing a shape.
- Labels default to the bundled body font at size 13 and follow the saved outline color. Picking a text color makes it independent of the outline and reveals **Use outline color** to restore that link. Font size offers 12, 13, 14, 16, 18, 24, 32, and 48. The Font picker uses the same catalog and bundled fallback as Text blocks.
- The label's style is saved on the shape and applies to both the editor and the preview. Changing it while typing follows the shared [typing rules](#typing). When a label becomes blank, its controls hide and any pending font choice is canceled. Retyping brings back the last saved style.
- Text wraps within the conservative bounds for its shape. Fitting preview text is vertically centered; overflowing preview content is clipped and top-aligned. The editor scrolls to keep the caret visible. Styling does not resize the shape, add an ellipsis, or truncate saved text.
- Enter finishes editing unless an IME composition is active; Shift+Enter
  inserts a newline. Shape text editing adds no rotation control
  or new rotation behavior.
- While focused, native selection, cut, copy, paste, delete, and local undo take
  priority. Plain-text paste inserts label text, including URL-looking content;
  it does not start media URL handling or attachment workflows. Shape copy and
  paste use the existing element serializer and preserve the label. The shape
  text editor follows the canvas wheel rules below.

### Appearance

- New users start in Dark theme and Glass surface style.
- Compile-time flags independently control theme and surface-style selection. With a flag disabled, the app uses Dark or Glass and omits that selector. With both disabled, Settings omits the Appearance section. Enabling a flag restores its selector and normal preference persistence.
- All glass surfaces, including toolbars, menus, and dialogs, use a faint, centered halo outside their rounded bounds; the shadow does not darken the translucent interior.
- [Surface animations](surface-animations.md) defines shared opening and closing motion for Glass and Solid, with live blur throughout the visible transition.
- [Selective canvas glass](selective-canvas-glass.md) permits Glass text and code blocks, link cards, and inline media URL cards to use a matching opaque fill instead of translucent live blur when only the canvas background can contribute. This is the sole exception to the block blur and translucency requirements below.
- The first color preset is White, matching the Dark theme’s body-text shade. New text, pen strokes, shape outlines, and arrows default to this fixed color; shapes start without a fill. Existing objects retain their saved colors.
- App-wide surface style controls the backgrounds of future text and code blocks. Existing and pasted blocks retain their backgrounds and per-block options.

### Text blocks

- Pasting ordinary text onto the canvas creates one Markdown block with the Text tool’s default size and the app-wide background in effect when paste started. Preserve the entire string, including surrounding whitespace and line breaks. Ignore whitespace-only text. Center the block at the captured pointer position or the viewport center if there is no pointer. One Undo removes it.

- In Select, primary mouse double-click on empty canvas creates a transparent text block at the second press position, above existing objects, and immediately focuses its Markdown editor. Both clicks must land on empty canvas; clicking an object or its controls cancels insertion. Normal Text-tool placement keeps its app-wide background default.
- Single clicks retain their normal target routing and timing. Any attached element-target pointer press cancels quick-text recognition, so object-to-empty and empty-to-object click pairs do not insert text. Gestures starting inside an already focused text, code, title, or media field retain native editing behavior. Menus, toolbars, option panels, transform controls, modifier selection, Space panning, and stylus input do not trigger insertion. Dragging, navigation, interruption, and tool or document changes cancel pending recognition.

- Clicking the preview opens the Markdown source editor and focuses it.
- In the focused source editor, Cmd on macOS or Ctrl elsewhere plus B wraps a valid nonempty selection in `**`, and the same modifier plus I wraps it in `*`. The selected text and selection direction are retained; shortcuts do nothing without a valid selection or during IME composition.
- While the source editor is focused, Cmd/Ctrl+Z and Cmd/Ctrl+Shift+Z undo and redo its typing and formatting through Flutter's local text history. When typing ends, these shortcuts use canvas history.
- When typing ends, the block returns to its preview.
- Text options control font, font size, color, and background. New text blocks use the first color preset for both headings and body text; picking a color applies that fixed color to both. Saved blocks without an explicit color continue to use the theme’s heading and body colors. Existing saved custom colors remain fixed when switching themes. The Background dropdown offers Transparent, Card, and Glass; new text blocks use Glass in app-wide Glass mode and Card in Solid mode. Changing the app mode affects only future blocks; existing and pasted blocks retain their backgrounds. Transparent hides the surface, shadow, and preview border while preserving the editing border and the selection ring. Glass blurs the canvas behind its rounded bounds and retains a translucent surface, fine border, and faint exterior shadow during preview and editing.
- Font size appears below Font in a Text block's options after placement, including when the block is empty. The presets are 12, 13, 14, 16, 18, 24, 32, and 48, with 14 as the default. The saved size applies to the entire block. The Markdown preview uses the same base size and keeps headings and other Markdown typography distinct. The source keeps its existing font and color.
- **Outline item** adds or removes the Text block from the [canvas outline](canvas-outline.md) without changing its content or position on the canvas.
- Saved font names remain valid when a font is unavailable or absent from the current catalog. The picker preserves the saved name, and previews render the bundled font until the requested font can load.

### Code blocks

- Canvas Paste recognizes a single Markdown code fence surrounded only by whitespace. Open with at least three backticks or tildes and close with at least as many of the same character. The first word after the opening fence selects the language, defaulting to Plain Text for missing or unknown names. Preserve source indentation, internal line breaks, and blank lines. Multiple blocks or surrounding prose stay in one Markdown block.
- Use the Code tool’s fitted size and background from the start of the paste, an empty title, and visible line numbers. Center the block at the captured destination. One Undo removes it.

- Code lines never wrap; long lines scroll horizontally. Wrapping is fixed off and has no user option.
- Clicking the read-only code surface opens the source for typing. The title opens separately with a double-click.
- Dragging the read-only surface or title moves the block without leaving a code selection behind.
- The language picker shows with the block's options and buttons.
- The options panel controls line-number visibility and background. The Background dropdown offers Transparent, Card, and Glass; new code blocks use Glass in app-wide Glass mode and Card in Solid mode. Changing the app mode affects only future blocks; existing and pasted blocks retain their backgrounds. The choice applies to the body, title, and line-number area. Transparent removes fills, shadows, and preview borders while retaining the editing border and the selection ring. Glass blurs the canvas behind the rounded body and visible title, with a translucent surface, fine border, and faint exterior shadow in preview and while typing. Each background change affects only that block and is one undoable operation.
- When typing ends, the block returns to its read-only preview. An empty title shows only while the block's buttons do. The title belongs to the block's layout and stacking layer; its strip remains reserved when hidden without changing the body's position, dimensions, or rotation pivot.

### Media blocks

- On Web and Linux, drag local images and PDFs onto the canvas to create new Media blocks, even over an existing block or editor. A highlighted canvas shows where drops are available. Ignore drops while the canvas is blocked, a picker, context menu, Find or Settings is open, or another route covers the canvas.
- Accept PNG, JPEG (.jpg or .jpeg), GIF, WebP and PDF up to 10 MiB each. Skip unsupported, unreadable, oversized or corrupt items and report one error for the batch. Center the first successful file at the drop point and offset each subsequent center 24 screen pixels down and right. One Undo removes the batch.
- Following [ADR 0001](../adr/0001-cancel-unfinished-pastes.md), capture the session, canvas directory, position, scale and Media width before reading files. Ignore late results after session replacement or disposal and clean up newly written, unpublished attachments.

- Image blocks save their aspect ratio. Importing a local image records it from the decoded file. Until the shape is known, use a 4:3 box, which is 480 by 360 at the default width, then measure the first frame and save the result without adding an undo step. A known shape keeps the block at its final size while the image loads. Changing the source clears the saved shape. An image that cannot load shows the URL panel.
- Animated images play only while their block is mounted. They pause when the grid culls the block and resume when it returns.
- Media does not switch between separate preview and editor surfaces: its content remains visible in every state.
- Media elements save their raw source string and geometry, including the aspect ratio of images, plus [reading state and title for local PDFs](#pdf-viewing); there is no saved display kind, automatic mode, or manual Image/Link selector. Local attachments keep their exact path validation. At use time, the editor trims a copy of an external source, preserves explicit HTTP/HTTPS, maps `//host` to HTTPS, and defaults bare addresses to HTTPS. An image is shown only for a resolved HTTPS URI whose `URI.path` ends in `.png`, `.jpg`, `.jpeg`, `.gif`, or `.webp`, ignoring case; query and fragment do not affect the suffix. HTTP image-looking sources remain generic links. Unsupported schemes and unusable sources stay in the URL panel and are never loaded or opened. Do not probe remote content to infer image type. Uploading or pasting image bytes creates a local image attachment.
- Enter or leaving the URL field applies its exact text, including surrounding whitespace, as its own undo step; typing alone does not change saved content. Applying a link can change the block's size and view, so a drag that applies a changed link does nothing else. The next drag works normally. Device selection and image paste apply immediately. Plain-text canvas paste recognizes explicit HTTP(S), protocol-relative, or link-like dotted-domain, IPv4, bracketed IPv6, or localhost text with an optional numeric port and path/query/fragment; recognition trims only for classification and stores the original clipboard string. A single fenced code block creates a Code block. Other nonblank text creates a Markdown block. Serialized clipboard, project, and library transfer preserve raw sources without URL rejection or rewriting; structural decoding and attachment validation remain enforced.
- An image shows its URL panel with its buttons; image clicks do not open links. Unresolved sources are never opened. For generic and provider link cards, a completed, unmodified primary-button body click accepted by the canvas opens the resolved HTTP(S) destination in a new tab if the card was already the only selected object, and keeps it selected. Otherwise the click only selects the card. Opening uses the already resolved destination without awaiting metadata or another network request, and does not rewrite the raw source. The body cursor is click when a click would open the link, and default otherwise. URL fields and buttons retain their normal cursors and do not bubble interactions to the body. The card also keeps its accessible Open link action while it is the only selection.
- The device file button opens the picker with one click, including while the block is not selected. The URL field supports normal caret movement and text selection.
- A drag never opens a destination. Ctrl/Cmd selection clicks, Space panning, secondary/menu input, middle-button navigation, non-Select tools, blocked or canceled gestures, and stale targets never launch a destination. Enter or Space on a focused link card, including semantics activation, follows the same select-then-open behavior; key repeat is ignored, and Enter in the URL field only commits the edit. No double-click timing recognizer or delay is used: rapid two clicks naturally select then open once, and a later separate click opens again. If launching fails, the card stays selected; surface failures returned or thrown by the launcher, but do not promise detection of browser popup blocking or fall back to same-tab/blank-tab navigation. Returning to the canvas leaves its controls ready; browser focus switching is not guaranteed. Rotation is available for resolved images and links.
- Generic links display the resolved host and path without scheme, query, or fragment, while the full raw source remains saved. Raw text is only a display fallback when no usable URI exists. Only YouTube, Vimeo, Spotify, and SoundCloud links receive best-effort metadata from public CORS-enabled oEmbed endpoints. Use exact allowlisted hosts and one shared loader/parser and normalized metadata model. Automatic provider requests and thumbnails require normalized HTTPS URLs no longer than 2048 characters, no parsed user information, and either the default port or port 443. Bare provider addresses may be resolved to HTTPS for matching; explicit HTTP does not qualify. Build canonical provider requests without unrelated query parameters or fragments. Enforce bounded metadata sizes, accept only bounded plain-text metadata and explicitly HTTPS thumbnails from allowlisted hosts under the same URL, user-information, and port limits, and ignore returned HTML. Other links receive no metadata, network, or image-type probe.
- Provider metadata requests start only when a card is visible. Apply a five-second timeout with no retries; on failure, show generic host/path content in the unchanged provider footprint. Retain source-keyed runtime metadata and thumbnail resources across culling, and ignore completions for changed raw sources, removed cards, or replaced documents. Metadata and thumbnail results never change geometry or add history entries.
- Link cards do not play media or embed iframe players. Provider metadata and thumbnails are runtime-only, are not stored in canvas documents or ZIP exports, and may be unavailable offline. Requests to a supported provider disclose the canonical media URL to that provider.
- Enriched provider cards default to 480 by 360; generic links default to 480 by 80. Each footprint stays fixed while loading and after failure and scales proportionally with width. Images and links share their movement, rotation, and resize behavior; resizing these blocks enforces a 200px minimum width. Saved media widths from 120px remain valid and render unchanged until resized. Image and link resize preserves content proportions and follows the element's rotated axes.

#### PDF viewing

Implemented on web and Linux desktop. See the [verification record](../archive/pdf-media.md).

- Label the empty block **Media** with **Choose file** and the existing URL entry. Show the drop hint on hover and during a drag. Use a compact upload button at large text sizes. Pick or drop a local PDF to view it in the block. External PDF URLs stay generic links. Never fetch them to identify or render a PDF.
- Show continuous vertical pages in a 480 × 640 default viewport fitted to width. Resize width and height independently along the rotated axes, down to 280 × 160. Reader zoom ranges from 50% to 400%. Canvas zoom scales the entire block independently of reader zoom.
- Use the Code title tab and its editing, dragging and empty-title behavior. Start with the original filename without its final extension. Renaming the title never renames the attachment.
- Keep the shared vertical buttons outside on the left and the resize handle at bottom right. Float previous page, editable current page and total, next page, zoom out, zoom percentage, zoom in and fit-to-width inside the top right. Show them with the block's buttons, fixed to the viewport as pages scroll underneath. Show the scrollbar during interaction. Hiding the controls does not move the page.
- Follow the wheel routing below even when the block is not selected. Dragging a page moves the block. Space-drag follows the [canvas rule](#drag-and-selection-rules). Reader controls and title edits consume their own input. The page number is a reader control: the block stays selected while it has keyboard focus.
- Save each block’s page, fractional position within the page and zoom relative to fit-to-width (100%). Keep the same passage visible across resize, culling, selection changes, file switches, restart, export and import. Reading does not add undo steps. A replacement PDF starts at the beginning. Show an in-block error for missing or unreadable attachments and preserve the reference.
- V1 is view-only. Exclude selection of PDF text, editing, annotations, highlighting, search, thumbnails, password entry and remote embedding.

### Pen strokes

- The pen remains enabled after each stroke until it is toggled off, another tool is chosen, or Escape is pressed.
- Existing strokes have buttons but no formatting options or resize handle. Pen options apply only to newly drawn strokes.
- Strokes follow the shared [selection rules](#selecting-and-typing), including plain clicks, near their line.

### Undo and redo

- Undo and redo clear the selection and end typing while preserving surviving objects of the same ID and type, their controllers, scroll positions, and loaded images. Changed image sources and restored deleted objects load normally. File switching and imports replace the document completely.

- [Pending asynchronous edits follow the accepted decision](../adr/0001-cancel-unfinished-pastes.md). Field pastes use the target's live selection; canvas pastes keep their captured destination, and Cut uses its captured targets after a successful clipboard write while the session remains live. Field, selection, tool, focus, and undo/redo changes do not cancel pending clipboard reads or image uploads. Ignore completions after session end or target removal/disposal, and clean up only new unpublished attachment paths on failure or target loss. Live-operation failures keep their existing feedback. Ordinary image loads continue to use their separate source lifetimes.

- Canvas history groups text, code, shape-label and frame-name changes by logical field.
  Moving between code source and title, ending editing, or starting another
  document operation closes the group. Temporary browser focus loss does not
  split it. Opening or closing an unchanged shape editor creates no content
  history entry. Text saves through the session as it changes; undo restores
  saved label content and clears editing as required by document restoration.
  A placement is separate from subsequent typing; its automatic return to
  Select remains part of placement.

- Explicit tool choices, switching tools, toggling a tool off, and Escape disabling a tool each form one undo step.
- Undoing a stroke keeps the pen enabled. Another Undo reverses choosing the pen. Redo restores these actions in order.
- Undoing object placement re-enables its placement tool. Automatically returning to Select belongs to the placement operation and does not add a separate step.
- Tool-only undo and redo preserve canvas contents without saving the document. Drawing defaults and object selection are not history operations. Choosing Select for a paste, drop or Select all is an ordinary tool choice.
- New tool choices or document edits clear redo. Tool choices share the latest 50 operations with document edits; switching files or replacing a document resets history and tools.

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
  undo step, including movement and any drop into a frame. See
  [Frames](frames.md#deletion-clipboard-and-undoredo) for membership, locks,
  arrow connections and Outline behavior.

### Drag and selection rules

- [Selecting and typing](#selecting-and-typing) covers what a click or drag
  selects. Strokes and arrows respond only near their line; empty space in their
  bounds belongs to whatever is below.
- While a menu or file picker is open, Escape follows that surface's dismissal
  rules first.
- Resizing affects one block.
- Movement remains aligned with screen direction under canvas zoom and element rotation. Screen deltas are converted to canvas coordinates before persistence.
- Transform controls rotate with their block and remain anchored to its top-left corner.
- An unmodified vertical mouse wheel over a text block, code block, PDF viewport, or shape
  text editor scrolls its content if it can move in that direction. If there is
  no overflow or the content is already at that edge, the wheel pans the
  canvas instead. A single wheel event does not move both.
- Tool-option panels contain pointer scrolling, including at their scroll
  limits or when no scrolling is needed.
- Focused dropdown triggers open with Up, Down, Enter, or Space. Plain dropdowns focus the selected option and use Flutter's menu navigation. Searchable dropdowns keep typing focus in the search field: Down initially highlights the first result and Up the last; subsequent arrows move one result and stop at the ends, scrolling it into view. Enter chooses the highlighted result, or the first match before navigation. Hovering results keeps search focused without moving the keyboard highlight. The search field stays visible while the results list shrinks to fit short windows. Typing resets navigation; no results makes arrows and Enter do nothing. Escape dismisses without changing the value and restores trigger focus. Open dropdowns own keyboard input before canvas commands.
- Dropdowns, context menus, and submenus absorb pointer scrolling over their contents, search fields, and padding, including at either scroll limit or when no scrolling is needed.
- Primary-button gestures select, open and move objects. In the Select tool, a secondary click opens the object menu; secondary dragging still pans. Drawing tools retain their secondary-button gestures.
- Holding Space and dragging with the primary button pans the canvas in every tool except Select, including over existing elements. A drag that starts this way never draws, places or erases, even if Space is released first. Pressing Space during a drawing does not interrupt it. Changing tools while Space is held does not release it. Focused fields and controls keep their own use of Space.
- Middle-button dragging pans the canvas. Middle clicks do not invoke browser defaults such as Linux primary-selection paste, including over fields; ordinary clicks and keyboard or menu paste remain unchanged.

### Stacking order

- Document order runs from back to front. New and pasted non-frame objects append at the front; pasted objects preserve their internal order.
- Typing in a non-frame object temporarily brings the whole block, including its title, above the stack for painting and pointer targeting. Selecting does not. Resize handles and arrow points always paint and respond above every object, so a covered object can still be resized.
- Auto is a saved per-object setting, enabled by default for every non-frame element, including elements loaded without an explicit setting. Clicks, right-clicks, typing, and transforms bring Auto-on objects permanently to the front. So does a Ctrl-click that adds an object. Hover, marquee selection, a Ctrl-click that removes an object, and canvas navigation do not change layers. Saving and reopening preserve document order.
- Interaction inside an open text or code editor and Markdown link clicks also promote the block without restarting editing or changing link behavior. Content edits, including completed pastes, promote the block; restoring saved content and changing only the text selection do not.
- Dragging a selected group promotes only its Auto-on members, retaining their relative order. Auto-off members keep their saved layers.
- Each automatic promotion is undoable. A drag or transform and its promotion share one undo step; interactions that do not change order add no history entry.
- Entering Arrange ends typing, which reveals the saved order before the menu opens or a shortcut changes it. Arrange changes stay visible after dismissal.
- The Layers control between Rotate and Delete opens a titled Arrange popover beside the object's buttons, preferring the left when it fits. The group popup's Arrange opens the same popover for the whole group. The popover stays upright and within the viewport under zoom and rotation and uses the app's Solid or Glass surface. Escape dismissal keeps the selection; outside clicks follow the normal click and drag rules.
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
- Menus stay upright and use screen coordinates under zoom and rotation. Hover, click, arrow keys, Enter, and Escape use Flutter's menu navigation. While open, the menu owns keyboard input and Cut, Copy, Delete, and Arrange shortcuts act on the selection. The menu closes if the selection changes in any other way. Paste uses the canvas location captured on opening, including under zoom. The first enabled item receives focus.
- Menu actions close the menu before dispatch, except Arrange commands, Auto toggles, and arrangement shortcuts, which keep it open for repeated use. Cut deletes its captured targets only after a successful clipboard write while the original session is live. If that session has ended, Cut leaves the originals untouched even if its system clipboard write finishes. Failed access shows the existing clipboard error. Copy leaves the document unchanged. Cut, Delete, and Paste each save as one undoable operation. Delete is immediate and Undo restores it.
- Paste checks for serialized canvas objects, image bytes, link-like text, a single fenced code block, then ordinary nonblank Markdown text, in that order. A malformed Elseplane payload shows a clipboard error and inserts nothing. Inserted content is centered at the captured menu location and follows the [new object rules](#new-objects). Pointer movement during a clipboard read does not change the destination; leaving the logical canvas context does not cancel pending insertion or cutting. Clipboard menu actions are disabled when direct clipboard access is unavailable, while browser clipboard events retain native shortcut access.
- Outside clicks dismiss object menus and the standalone Arrange popover and continue through normal interactions. On the canvas they follow the usual click and drag rules. Outside clicks on page controls keep the selection and perform the control action. Escape dismisses the current menu level while preserving selection. Navigation, tool changes, file-picker opening, target deletion, document replacement, and leaving the page close menus.

### Touch and supported input

- Canvas editing is supported with mouse, keyboard, touchpad, and stylus.
- Ordinary Flutter touch navigation and native control/editor interactions are best effort, not a supported canvas-editing workflow. Do not globally block touch on buttons, menus, text fields, scrolling, or accessibility surfaces.
- Finger input must not independently start Plane's custom canvas edits while Grid handles touch navigation. There is no touch-only Select mode or discovery, custom touch pan or marquee, finger drawing or erasing, object/control manipulation, touch-release placement, finger double-tap text insertion, or guaranteed two-finger takeover, anchoring, or frame behavior. Mouse double-click text insertion remains supported.

### Canvas files

- Clicking the canvas title or pressing Cmd+P on macOS, Ctrl+P elsewhere, opens the file picker, including while editing. Opening blocks new canvas input and saves completed edits before showing the picker, but does not wait for pending clipboard reads or image uploads. Pending work has no completion or persistence guarantee; switching or disposing the original session prevents late writes to that session. Failed saves leave the current canvas open for retry. Hovering the title reveals its folder path. The shortcut saves and ends editing just like clicking the title; open dropdowns and modal dialogs retain keyboard priority.
- The picker initially focuses the current canvas and scrolls it into view. Up and Down move through visible rows without wrapping or switching files. Right expands a folder or enters its first child; Left collapses a folder or moves to its parent. Enter opens the focused canvas or toggles the focused folder. Keyboard focus is separate from the current-file marker; focused rows stay visible. Name fields retain normal editing keys, and menus and confirmation dialogs own keyboard navigation. Tree navigation is disabled while saving.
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
- Import validates the complete candidate, paths, entry kinds, archive integrity, and finite budgets before writes. It skips only a canvas with invalid UTF-8, JSON, or document schema; unsafe paths, structural conflicts, read failures, and budget or archive failures reject preparation. Local import is additive: local extras and current selection remain. One confirmation lists all valid same-path canvas collisions and warns that shared attachments may change; **Overwrite and import** keeps existing file IDs, and **Cancel** causes zero import writes. No collisions means no dialog. Available referenced attachment bytes write to exact full keys without decoding; missing bytes preserve references. Attachment-write or metadata-save failure can leave byte changes while metadata remains unpublished; no rollback is promised. The current canvas is replaced only after an overwritten document is durably saved. Attachment-only changes refresh affected resources without clearing editor history.
- Imports and GitHub actions remain manual. Finish the initiating interaction, use the existing transfer interlock, and flush completed edits, but do not wait for pending clipboard or image work. File switching retains its separate save-before-switch behavior and does not gain a pending-work barrier.

### GitHub canvas transfers

- Linux shows a GitHub Sync unavailable notice instead of GitHub controls.
  On the production web app, Settings shows [Sync](github-sync-ux.md) when an HTTPS
  mediator and a public GitHub App slug are configured. The Docker app uses
  its own HTTPS origin for the mediator. Sync handles OAuth, account, repository,
  and import actions. Transfers are manual and block conflicting workspace
  actions while busy.
- Connecting saves completed canvas edits before navigation. The authorization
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
  The validated install or management URL opens in a separate tab. Finish
  interactions and save completed edits before opening the link. Refresh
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
  required even without collisions; if any paths collide, list them and warn
  that shared attachments may change. Canceling before saving leaves local data
  untouched and does not leave the workspace locked. Keep the dialog open and
  hold the transfer interlock while saving. A successful import records
  baselines for the imported canvases. A truncated tree cannot be imported.
- The signed-in account's selected destination gives the current canvas an
  uncommitted-changes marker when its canvas path, document content, or
  referenced bytes differ from its local baseline, or when it has no baseline
  for that account, repository, and branch. Content includes stacking order,
  background, and outline but not pan and zoom. Undoing back to the committed
  content clears the marker. Autosave leaves that comparison intact. Clicking or tapping the title, its padding, or the asterisk opens
  the explorer. Hover or keyboard focus reveals **Commit** beside the title
  when it fits or directly below it without moving the title. The marked title
  shows a path tooltip only when clipped, with space between the tooltip and
  **Commit**. On touch-only browsers, **Commit** is visible whenever committing
  is available.
- Commit saves completed edits, captures the canvas, and asks for a commit
  message before publishing the full local `.canvas.json` path and included
  referenced attachments in one commit. If the branch already holds those
  exact files, report that and skip the commit. Existing regular blobs at output paths may be
  overwritten. Unrelated files and paths from before a rename or move stay in the
  repository. Structural conflicts stop before uploads or a branch update.
  External media URLs stay external.
- Block canvas input through the commit dialog and while preparing the captured
  document, path, and attachment bytes. Once the package is ready, let the user pan,
  zoom, edit, and undo as usual while GitHub processes the commit. Later edits
  autosave locally and do not change the package being published.
- Keep the transfer interlock until the commit finishes, including the attempt
  to save the local baseline. During that time, attempts to commit again, open
  the canvas picker, import, or export show a
  [workspace notification](notifications.md#github-commit-feedback). Do not
  start or queue the requested action. Keep the GitHub account and destination
  unchanged while committing.
- A confirmed commit records the captured version. The marker clears when the
  current version matches it. Canvas feedback reports confirmed success; if the
  local baseline save fails, a persistent warning reports both outcomes. Neither
  confirmed outcome offers a commit link. An uncertain branch update keeps the
  marker and offers **Check GitHub** with a duplicate-commit warning. Remote
  writes are never retried automatically.

### Frames and pinned elements

Follow [Frames](frames.md) for targeting, controls and membership. F draws a
hollow frame. Ctrl/Cmd+G wraps the selection and Ctrl/Cmd+Shift+G ungroups.
Only the tab and seven-screen-pixel edge strips target the wrapper. Double-click
the tab to rename. Frames start at the back with Arrange Auto fixed off and
never lift. Manual Arrange uses the same stack. Mixed Arrange Auto affects
only non-frames.

Click placement uses the insertion point. Centered placement and successful
drops resolve Auto membership by body center or both arrow ends, including
endpoint edits. Preview while dragging and commit with movement in one undo
step. Explicit membership freezes ownership until Auto is enabled. Resize and
frame motion never redetect. Delete or ungroup releases surviving members to
Auto without immediate adoption. Mixed Ungroup removes wrappers first.
Clipboard v5 expands frames on Copy and Cut, preserves internal relationships
only and pastes unlocked without detection or Outline insertion. The wrapper
menu omits Cut. Conversion preserves pins and membership.

Ctrl/Cmd+Shift+L toggles explicit pins, locking all unless all are pinned.
Locked owners prevent membership changes and pin members. Skip pinned items
during transforms and erasing. Selection, content edits and deliberate removal
remain available. Drawing can adopt an independently pinned Auto element.
