# Surface animations

Status: accepted; implemented on web, pending visual verification.

## Scope

This specification sets the animation rule for Glass surfaces. The current
rollout covers Settings, the canvas file picker (Explorer), the Delete
confirmation in Explorer, the local Overwrite canvases and Import result
dialogs, the GitHub import and commit dialogs, and the floating URL editor
below an image or link card. It does not require changing other surfaces or
the inline URL card.

## Behavior

- Animate the panel's geometry rather than fading the whole surface. Wherever
  a panel is visible, its backdrop is blurred at full strength within its
  current bounds, from the first visible frame through the last. Keep the
  normal glass tint; do not fade it or the blur in separately.
- The dialogs in scope use a shared subtle scale-in and scale-out. They
  share the theme's backdrop color, which follows a theme change while the
  dialog is open. Dimming animates independently of the panel. Explorer and
  Find keep a clear backdrop.
- The floating media URL editor keeps its anchored scale motion on open and
  close, without a whole-panel fade.
- Keep existing focus, dismissal, keyboard navigation, and save behavior.
  Clicking outside the GitHub import dialog still does not dismiss it.

## Acceptance criteria

- Open and close each surface over sharp text or a detailed image. The panel
  visibly scales, and content inside its visible bounds stays frosted
  throughout. Sharp content outside those bounds is expected.
- Dimmed backdrops animate independently of the panel, and Explorer and Find
  never dim the background.
