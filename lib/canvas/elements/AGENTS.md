# Element presentation

- Follow [editor lifecycle ownership](../../../docs/arch/editor-lifecycles.md),
  [UI ownership](../../../docs/arch/ui.md), the
  [interaction model](../../../docs/specs/interaction-model.md), and the
  [documentation map](../../../docs/README.md).
- Before adding a click, drag, handle or key to an element, check
  [what to use](../input/gestures/AGENTS.md#what-to-use) in the gesture guide.
- Views receive immutable element values and session-derived interaction flags.
  Request saved changes through `EditorSession` operations.
- `MountedElements` retains resources by ID and type outside lazily culled widgets.
  Text, code, media, shape, frame, and pen have resource owners; arrows render directly
  from values. Typing state survives culling.
  Removal invalidates resources immediately; dispose controllers and focus nodes
  after consumers detach.
- Add a new type to every switch in `../view/element_types.dart`.
- Text blocks and shape labels share one Markdown field in `markdown/`:
  `TextMarkdownField` holds its state, `TextMarkdownEditor` and `TextMarkdownPreview` show it. Give them a
  parameter where the two differ, not a second version.
- Inline Markdown attachments and HTTPS image loads belong to the retained
  `TextMarkdownField`. Load lazily, retain surviving sources across culling and
  restoration, and keep storage reads out of preview widgets.
- Keep clipboard and device-image edit workflows with their editor. Resource
  owners retain controllers, drafts, image display loads, and geometry caches.
- Keep element option panels and presentation mappings beside their element.
  `CanvasToolOptions` in `../view/` selects the panel, its current values or
  creation defaults, and binds guarded session edits. Panels are plain
  widgets that take those values and report choices through callbacks, so an
  outgoing panel keeps its look while it animates away. Shared stroke controls belong in `../widgets/`.
- Keep annotated panel and shared-control previews in `previews/`. Use
  ordinary imports and component-local geometry; shared canvas controls belong
  in `../widgets/`, app-wide Flutter primitives in `lib/ui/common/`.
- Keep element presentation, resource, and editor tests under
  `test/canvas/elements/` by element type. Test cross-element selection,
  history, navigation, and clipboard policy under `test/canvas/view/`.
