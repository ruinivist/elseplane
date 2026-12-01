# Web renderer selection

Reviewed December 1, 2026, on Linux and macOS with Flutter 3.50.1.

## Scope and method

The build runs `flutter build web --wasm` and produces both the Dart Wasm build with Skwasm and the JavaScript build with CanvasKit. Flutter's generated bootstrap selects Skwasm on Chromium when its capability checks pass. Firefox and Safari use CanvasKit. [Build target](../../Makefile) · [Flutter browser compatibility](https://docs.flutter.dev/platform-integration/web/wasm#learn-more-about-browser-compatibility)

The original startup and Sync checks used a release build served on loopback without cross-origin isolation.

```sh
make build
python3 -m http.server 41937 --bind 127.0.0.1 --directory build/web
```

Open `http://127.0.0.1:41937/` in a fresh browser session. Wait for `#startup-loader` to disappear and verify that the canvas controls are visible. In the browser's Network panel, look for `main.dart.wasm` and `skwasm.wasm` or `skwasm_heavy.wasm` for Skwasm, or `main.dart.js` and `canvaskit.wasm` for CanvasKit.

For the visual check, build with `GITHUB_MEDIATOR_URL` and `GITHUB_APP_SLUG` configured so Settings shows **Sync**. Confirm **Dot grid** under **Settings → Canvas**, then record the switch to **Sync** and back. Review the frames around each switch for a flash.

## All-browser opt-in startup results

The initial startup check used Elseplane `6592ee0` with the bootstrap override that became `e069777`. The override opted all browser engines into Wasm.

| Browser | Startup result |
| --- | --- |
| Chromium 158.0.8127.36 | Loaded `skwasm.wasm` and reached the canvas. |
| Firefox 161.0 | Loaded `skwasm_heavy.wasm` and reached the canvas. |
| Chromium 136.0.7103.25 | Failed Flutter's Wasm capability check, loaded `canvaskit.wasm`, and reached the canvas. |

A 60 fps Chromium recording showed no visible flash while switching between **Canvas** and **Sync** with **Dot grid** enabled. The GitHub session service was unreachable from the test origin, so the check covered the signed-out error state.

## Linux Firefox panning

Commit `e069777` opted Firefox into Skwasm. The production page served neither isolation header at the time, so Skwasm rasterized on the browser's main thread. Firefox still opened the canvas and loaded the expected Wasm files. The startup check missed the panning slowdown.

The follow-up used one release build at `4d85219` on Linux in Firefox 161.0. It ran the same scripted middle-button pan at 100% zoom twice per configuration, with 240 animation callback intervals per run. The dense test canvas had 48 Glass text blocks overlapping shapes.

| Renderer | Demo median / p95 | Demo gaps over 20 ms | Dense median / p95 | Dense gaps over 20 ms |
| --- | ---: | ---: | ---: | ---: |
| CanvasKit | 6 / 13 ms | 0% | 18 / 37 ms | 40% |
| Skwasm, single-threaded | 18 / 25 ms | 21% | 30 / 37 ms | 99% |
| Skwasm, raster worker enabled | 6 / 7 ms | 0% | 6 / 12 ms | 0% |

On the same isolated origin, setting `forceSingleThreadedSkwasm: true` brought the demo result back to 18 / 25 ms. With the raster worker enabled, the demo returned to 6 / 7 ms. This isolated the threading change from the response headers.

Commit `f48d81a` added `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless`. When serving Skwasm, those headers let Firefox and Chromium report `window.crossOriginIsolated === true` and start the raster worker. Safari requires `require-corp` for cross-origin isolation. [Hosting headers](../../web/_headers) · [Cloudflare static asset headers](https://developers.cloudflare.com/workers/static-assets/headers/) · [Flutter WebAssembly threading](https://docs.flutter.dev/platform-integration/web/wasm#serve-the-built-output-with-an-http-server)

The release build served through local Wrangler returned both headers on the workspace and shared-canvas routes. Firefox loaded `skwasm_heavy.wasm`, and its raster worker returned image bitmaps during the demo pan. The callback gaps were again 6 / 7 ms. Chromium loaded `skwasm.wasm` under isolation.

## macOS Firefox panning

On a MacBook Air (MacBookAir10,1) with Firefox 161.0, the production build at `f48d81a` served both isolation headers and returned rendered bitmaps from the Skwasm worker. The comparison imported the same 52-element canvas, including its image attachments, into the production build and the pre-opt-in CanvasKit build at `6592ee0`. Each result aggregates three warmed middle-button pans with the same scripted gesture and viewport.

| Zoom | CanvasKit updates/s | Threaded Skwasm updates/s |
| --- | ---: | ---: |
| 100% | 54 | 47 |
| 50% | 53 | 43 |

At 50% zoom on the same `f48d81a` build, forcing CanvasKit reproduced the gap. CanvasKit produced 53 updates/s, threaded Skwasm produced 43, and single-threaded Skwasm produced 39. The 95th-percentile browser animation callback gap rose from about 17 ms with the worker to 33 ms without it.

The Skwasm worker took a median of about 20 ms to rasterize and capture a frame at 50% zoom. The finished bitmap reached the main thread in about 0.1 ms at the median. Changing the three Glass blocks to Card in a test copy raised threaded Skwasm to about 46 updates/s. Blur contributed to the cost, and the worker's rasterization and capture still accounted for most of the measured frame time. [Flutter raster worker source](https://github.com/flutter/flutter/blob/4d35714800b9266b6693a58e1225ecd7e9e45ed7/engine/src/flutter/skwasm/surface.cc#L219-L243)

## Renderer selection

Firefox returns to CanvasKit because it produced more render updates on the reported canvas even with the Skwasm worker active. Safari also uses CanvasKit because the deployed `credentialless` policy cannot start its Skwasm worker and Safari panning performance remains unmeasured. Removing the bootstrap override restores both of Flutter's defaults. Supported Chromium browsers continue to use Skwasm with the raster worker. [Flutter renderer configuration](https://docs.flutter.dev/platform-integration/web/initialization#webassembly-and-build-selection)

With the generated bootstrap and local Wrangler, Firefox 161.0 and macOS WebKit opened the canvas with CanvasKit. Chrome 158 loaded Skwasm under cross-origin isolation, and its worker returned bitmaps during a pan.

## Regression check

1. Run `make build` and serve the release build through local Wrangler with a runtime that supports the project's compatibility date. Check both isolation headers on the workspace and shared-canvas document responses. Repeat those header checks on the deployed URL.
2. In Firefox and Safari, wait for `#startup-loader` to disappear and check that the canvas controls are visible. Verify `main.dart.js` and `canvaskit.wasm` in the Network panel. On a supported Chromium browser, verify `main.dart.wasm`, `skwasm.wasm`, and `window.crossOriginIsolated === true`. Swipe or pan the canvas and confirm that the raster worker returns rendered bitmaps.
3. Before opting a browser back into Skwasm, warm up the same canvas in both renderers and repeat a fixed pan. Match the zoom, viewport, and surface settings. Check for visible hitching and record render updates as well as animation callback gaps.

## Limits

The Linux results measure browser animation callbacks on two local canvases. The macOS results also count CanvasKit WebGL drawing intervals and Skwasm bitmap submissions. These are render updates before display presentation. Input-to-display latency, Safari panning performance, and signed-in Sync remain unmeasured. The original Sync recording covered single-threaded Skwasm.
