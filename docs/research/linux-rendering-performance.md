# Why does panning feel slow on a 165 Hz Linux display?

Measured: 2026-12-20 at Elseplane `76dbc23`, Flutter 3.50.1 (`ae9b586f34`).

Flutter targeted **60 Hz** on a 165 Hz display. During a nearly empty canvas
pan and zoom test, the app started **56.2 frames per second** on average.
Most frames took little time to build or rasterize. Optimizing the canvas
alone cannot change the engine's scheduling target.

## Method and results

The original report concerned a release build. For measurement, run
`flutter run -d linux --profile`, let the workspace settle, then pan and zoom
continuously for about 15 seconds. This run used KDE and Impeller OpenGL ES
(`OpenGLESSDF`). The GTK display backend was not confirmed for this capture.

The Dart VM timeline recorded 919 `Frame` starts over 16.337 seconds.
Dividing the 918 intervals by elapsed time gives the average above. A separate
timeline snapshot from the run contained 168 `PlatformVsync` events with
target timestamps. Every target was 16,666 or 16,667 microseconds after its
scheduled start. A 165 Hz refresh takes 6.06 ms.

| Timeline measurement | Median | 95th percentile | 99th percentile |
| --- | ---: | ---: | ---: |
| Time between frame starts during movement | 16.70 ms | 17.57 ms | 33.77 ms |
| UI work (`Frame`) | 0.44 ms | 0.65 ms | 1.67 ms |
| Raster thread (`GPURasterizer::Draw`) | 0.57 ms | 0.85 ms | 6.39 ms |

The percentiles cover the first 918 frames, before the final pause. Across
the full sample, 43 intervals exceeded 25 ms. Pointer events arrived during
42 of them. The longest interval during movement was about 50 ms.
`FlutterCompositorPresentLayers` occasionally took up to 20 ms. The trace
does not establish why each long interval occurred.

These are engine timings, not counts of frames presented by the monitor.
At fixed 165 Hz, even a steady 60 FPS can leave successive frames visible
for different numbers of refreshes. No presentation timestamps, matched
web run or populated-canvas comparison were collected. The raw trace was
temporary; only the summary is retained. See the separate
[web pan measurements](canvas-pan-performance.md) for low-zoom workloads.

## Where the 60 Hz target comes from

Flutter's Linux GTK integration [reads monitor refresh rates](https://github.com/flutter/flutter/blob/3.50.1/engine/src/flutter/shell/platform/linux/fl_display_monitor.cc#L55)
but [does not set `FlutterProjectArgs.vsync_callback`](https://github.com/flutter/flutter/blob/3.50.1/engine/src/flutter/shell/platform/linux/fl_engine.cc#L866-L905).
Without that callback, the [embedder](https://github.com/flutter/flutter/blob/3.50.1/engine/src/flutter/shell/platform/embedder/platform_view_embedder.cc#L181-L188)
uses a [timer fixed at 1/60 second](https://github.com/flutter/flutter/blob/3.50.1/engine/src/flutter/shell/common/vsync_waiter_fallback.cc#L33-L37).
GTK constructs those arguments inside Flutter, not in Elseplane's
[Linux runner](../../linux/runner/my_application.cc). No supported runner
setting or Dart flag to override the interval was found. Changing the
renderer alone would not replace the scheduler.

The same SDK's [Windows embedder](https://github.com/flutter/flutter/blob/3.50.1/engine/src/flutter/shell/platform/windows/flutter_windows_engine.cc#L732-L757)
queries Desktop Window Manager timing, with a fallback if the query fails.
The [macOS embedder](https://github.com/flutter/flutter/blob/3.50.1/engine/src/flutter/shell/platform/darwin/macos/framework/Source/FlutterDisplayLink.mm#L105-L133)
uses `CVDisplayLink`. Neither platform was benchmarked here.

## Upstream findings as of 2026-12-20

- Flutter's [Linux frame pacing tracker](https://github.com/flutter/flutter/issues/191245)
  reports that 3.50.2 reduced redundant GTK redraws on Wayland and fixed a
  presentation deadlock. Version 3.50.3 fixed stale buffer scaling after
  monitor changes. Both stable 3.50.3 and master still used the 60 Hz
  fallback when checked. Master had improved timer precision.
- [PR 196776](https://github.com/flutter/flutter/pull/196776) proposed
  scheduling at the display rate. An early build reportedly presented
  144 FPS at 144 Hz. A [smaller Wayland proposal](https://github.com/flutter/flutter/pull/196776#issuecomment-7709830129)
  reported a separate XWayland result: the engine produced 240 FPS while
  GTK painted about 60 FPS. Neither result measures Elseplane.
- Canonical's experimental [Linux Next embedder](https://github.com/canonical/flutter/blob/39250f6b59ab50d6f71ec8f915f9be8b3c68bf03/engine/src/flutter/shell/platform/linux_next/flutter_linux_engine.cc#L635-L680)
  uses presentation feedback. No engine fork or embedder change was adopted.

## Next comparison

Repeat on a stable SDK containing the Wayland fixes, keeping the display,
window size, scale, canvas and gestures comparable. Test native Wayland
and XWayland separately. Record the refresh mode, Flutter target intervals,
frame-start spacing, UI and raster times, and presented frames where the
compositor exposes them. Compare an empty and a populated canvas. If stalls
remain, compare Impeller and Skia where supported. A reduction in stalls
and a change in the 60 Hz target are separate outcomes.
