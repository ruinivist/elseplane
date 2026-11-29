# Selective canvas updates implementation

Status: active.

Implements the [selective canvas updates specification](../specs/selective-canvas-updates.md)
within the existing [editor lifecycle](../arch/editor-lifecycles.md).

## Goal and non-goals

Stop broad editor and presentation notifications from waking unrelated
element content. Grid's repaint boundaries already isolate paint; they
do not prevent a mounted builder from marking itself dirty.

Keep the existing drag and document publication paths. Do not change Grid's
repaint policy, add no-op geometry or order guards, coalesce pointer events,
or introduce transient drag geometry or a spatial index. Leave already-held
presses during control deactivation out of scope. Reconciliation may
still scan the board; this plan does not promise a particular speedup.

## Design

- **`EditorSession`** remains the authority for saved data and interaction
  state. Expose read-only tool and active-ID listenables that emit only when
  their values change, including on restoration and tool changes. Keep the
  existing general and document-change notifications for their other
  consumers, and publish narrow signals only from a consistent session state.
- **`CanvasView`** owns a private, typed `_ElementRenderState` and a
  `ValueNotifier` per live element lifetime, retained outside the culled
  widget. The snapshot holds the existing immutable element value, selected
  and active flags, the element's editing field, and applicable resolved
  arrow geometry and glass eligibility. For arrows only, reuse the existing
  resolved geometry cache: it keeps the same object when the points are
  unchanged, so the snapshot can compare references. Keep snap feedback
  separate. The snapshot is a presentation value, not another writable model.
- Reconcile the projection before publishing changed snapshots. Publish
  through the same comparison from document and interaction changes, arrow
  endpoint drafts and measured layout updates, and changes in glass
  eligibility driven by geometry, order, active lift, resources, or theme.
  Resource synchronization and layout callbacks may arrive after the initial
  session reconciliation; they must still resolve affected arrows, calculate
  glass using the new bounds, and only then publish the affected snapshots.
  Keep independent resource signals local to their consumers.
- Move broad subscriptions out of mounted element content. Let
  `_CanvasElementHost` use tool and modifier signals with stable content.
  Keep transform-control anchoring and exit animation separate from the
  content builder; use the active-ID signal for control hit testing.
  Keep marquee, creation previews, and active arrow handles on their
  presentation paths rather than fanning their updates out to object views.
- **`CanvasInput`** owns gesture binding and retirement. Keep the element's
  input entry point stable for its live element lifetime. `CanvasInput`
  arbitrates pointer-down and captures pre-press selection as it does now.
  Use the existing gesture record as the binding identity. The recognizer
  takes the binding for that press, not whichever binding is newest for that
  object. Use the stock recognizers' arbitration and thresholds, but track
  only one press in a widget recognizer for an object edit. Leave Grid
  viewport recognizers alone. Drag movement still starts at recognition.
  Updates, activation on release, cancel, and finish check the captured
  binding. Raw whole-arrow drags still finish in `CanvasInput.pointerUp`;
  widget recognizers retain their binding through release. An arrow endpoint
  preview belongs to its initiating sequence, not just the arrow ID. Discrete keyboard or
  accessibility actions validate the live target at dispatch without
  borrowing a pointer sequence.
  Cancellation, restoration, tool changes, and lifetime end still retire
  stale work. Do not put the input generation in the render snapshot, rebuild
  element content to renew bindings, or broadcast a binding refresh.
- **`ElementResources`** retains its own controllers, loads, and lifecycle.
  In `_synchronize`, compare saved data, restoration generation, selection,
  activation, and the element's editing field before synchronizing or
  notifying. Preserve lifetime checks ahead of that comparison. Preserve code
  deselection on deactivation, media draft reset on restoration, and
  independent resource notifications such as image load completion.
  Retire snapshots with the corresponding Grid children and resources;
  invalidate the old lifetime immediately and dispose after consumers detach.

## Steps and verification

1. Add a focused widget test using a real mouse drag with an unrelated,
   continuously mounted neighbor. Count element content builds, not root
   builds or paint calls. Verify that the position assertion passes and that
   the no-neighbor-build assertion detects the current broadcast. Keep the
   test off the resource-loading and culling boundaries. Capture the Chrome
   drag baseline before changing notifications.
2. Pin down gesture renewal independently of rendering. Cancel and restart a
   real drag on the same mounted object without rebuilding its content
   between gestures, and exercise a late callback while a newer binding is
   live. Exercise body release (including media link activation), raw
   whole-arrow dragging, transform completion and stale endpoint cancellation
   separately. Check that a second pointer neither moves the object nor ends
   the first pointer's edit. Verify movement, preview, stale callback
   rejection, and undo grouping. Run selection, cancellation, and tool-only
   undo tests, including preservation of selection and no document publication
   on tool-only undo.
3. Verify those paths with selective rendering enabled. Keep the narrow
   signals and resource equality gate and check that no unchanged
   resource-backed view or arrow is refreshed through a broad signal.
4. Verify the positive paths with focused Chrome tests: attached-arrow
   movement and endpoint drafts, glass eligibility changing behind a
   stationary card, late resource measurements, editing-field changes,
   outgoing controls, and culling, restoration, and session replacement.
   Run the relevant existing selection, input, stacking, and history tests,
   plus `flutter analyze` and `make build`.
5. Repeat the baseline for the same dense-board drag in Chrome with
   the current Grid revision and fixed zoom, viewport, and drag path. Include
   a simple drag and a drag involving an attached arrow and overlapping
   glass. Report unrelated content builds separately from frame timing; use
   timing evidence to decide whether any remaining board-wide work warrants
   a follow-up. Do not add production instrumentation for the comparison.

## Drag measurements

Matched release Wasm builds, headless Chromium, 1440 × 900 at 100% zoom,
73 canvas objects (75 with the attached arrow and glass card), three trials
per case. The path delivered 96 move events per trial. These are browser
animation callback intervals, not presented-frame or GPU timings.

| Drag | Before median / p95 | After median / p95 |
| --- | ---: | ---: |
| Single object | 33.3 / 50.0 ms | 33.3 / 33.4–50.0 ms |
| With attached arrow and glass | 33.3–33.4 / 50.0–50.1 ms | 33.3 / 33.4–50.0 ms |

The median did not improve in this setup and the tail varied across runs.
This comparison does not justify changing the drag publication path.
