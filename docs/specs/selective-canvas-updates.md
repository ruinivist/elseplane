# Selective canvas updates

Status: accepted.

## Scope

Limit which mounted canvas objects rebuild in response to editor updates.
Keep the [interaction model](interaction-model.md), [arrow attachment
behavior](arrow-attachments.md), and [selective glass
behavior](selective-canvas-glass.md) unchanged.

## Behavior

- An editor update does not rebuild an already-mounted object's content if
  its render inputs are unchanged. Moving one object updates its position.
  Stationary objects update only if a render input changes, such as
  selection, editing state, resolved arrow geometry, or glass treatment.
  Restoration, resource completion, and theme changes can also update content.
- Attached arrows follow their targets during the drag. Glass treatment
  follows effective paint order and backdrop geometry during the drag, not
  just when the pointer is released. A topmost object that stays topmost does
  not change the backdrop of objects below it.
- Changing tools or modifiers can update pointer handling independently of
  content. Outgoing controls may finish animating but must not accept new
  presses when their object no longer shows controls.
- A new accepted gesture works after cancellation or interruption even if the
  object has not rebuilt. Ending a gesture does not refresh other objects'
  input bindings. Late callbacks from a retired gesture cannot edit the
  canvas or finish a newer gesture.
- Clicks, including modifier clicks, take effect on release, and drags once
  recognized, as the [interaction model](interaction-model.md#clicks) requires. A late arrow endpoint callback
  cannot change or clear another gesture's preview.
- Only the accepted press updates or finishes an object drag or resize.
  A second pointer does not join or take over that edit. Viewport navigation
  keeps its existing pointer policy.
- Resource and layout changes still reach the affected objects without a
  document edit. A late image measurement, for example, can update the image,
  its attached arrows, and glass cards that sample its paint. Culling still
  preserves retained resources, and a remounted view shows the current state.
- Ending typing still clears code-editor selection. Restoration still resets
  unsaved media URL drafts when required, even if the saved URL is unchanged.
  Removed or replaced objects cannot receive updates from a retired lifetime.
- Drag publication, stacking, hit testing, undo grouping, and autosave
  timing stay unchanged.

## Acceptance criteria

- Drag a topmost non-glass block with no attachments on a stable board.
  While the gesture is in progress, its position changes and unrelated,
  continuously mounted object content builders do not run because of the
  move. The check excludes initial mounting and unrelated events such as
  resource completion or a theme change.
- Move a target with an attached arrow and move a blocker behind glass.
  The arrow endpoint and glass treatment update before release, while
  unaffected neighbors do not rebuild.
- Change the selection and the editing field without changing saved data. Only the affected objects update their content. Tool and modifier
  changes still affect hit testing, and outgoing controls reject new presses.
- Cancel a drag and start another on the same mounted object without
  rebuilding its content in between. The second drag works and keeps its own
  undo boundary; callbacks from the first drag cannot move the object or end
  the second drag.
- When a late image measurement moves an attached arrow into a glass card's
  backdrop, glass treatment updates without a document edit.
- Verify resource-driven geometry, culling and remount, restoration, and
  session replacement without changing the existing interaction or lifetime
  guarantees.
