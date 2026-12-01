# Web renderer selection

Reviewed December 1, 2026, on Linux with Flutter 3.50.1 and Elseplane `6592ee0` plus the bootstrap change.

## Scope and method

The [build target](../../Makefile) already runs `flutter build web --wasm` and produces both the Dart Wasm build with Skwasm and the JavaScript build with CanvasKit. The [bootstrap template](../../web/flutter_bootstrap.js) opts every browser engine into Wasm while preserving the build's service-worker settings. Flutter checks browser capabilities at startup and selects CanvasKit when the Wasm build cannot run. [Flutter WebAssembly support](https://docs.flutter.dev/platform-integration/web/wasm)

The original startup and Sync checks used a release build served on loopback without cross-origin isolation.

```sh
make build
python3 -m http.server 41937 --bind 127.0.0.1 --directory build/web
```

Open `http://127.0.0.1:41937/` in a fresh browser session. Wait for `#startup-loader` to disappear and verify that the canvas controls are visible. In the browser's Network panel, look for `main.dart.wasm` and `skwasm.wasm` or `skwasm_heavy.wasm` for Skwasm, or `main.dart.js` and `canvaskit.wasm` for CanvasKit.

For the visual check, build with `GITHUB_MEDIATOR_URL` and `GITHUB_APP_SLUG` configured so Settings shows **Sync**. Confirm **Dot grid** under **Settings → Canvas**, then record the switch to **Sync** and back. Review the frames around each switch for a flash.

## Findings

| Browser | Startup result |
| --- | --- |
| Chromium 158.0.8127.36 | Loaded `skwasm.wasm` and reached the canvas. |
| Firefox 161.0 | Loaded `skwasm_heavy.wasm` and reached the canvas. |
| Chromium 136.0.7103.25 | Failed Flutter's Wasm capability check, loaded `canvaskit.wasm`, and reached the canvas. |

A 60 fps Chromium recording showed no visible flash while switching between **Canvas** and **Sync** with **Dot grid** enabled. The GitHub session service was unreachable from the test origin, so the check covered the signed-out error state.

## Firefox panning regression

Commit `e069777` opted Firefox into Skwasm. The production page served neither isolation header at the time, so Skwasm rasterized on the browser's main thread. Firefox still opened the canvas and loaded the expected Wasm files. The startup check missed the panning slowdown.

The follow-up used one release build at `4d85219` on Linux in Firefox 161.0. It ran the same scripted middle-button pan at 100% zoom twice per configuration, with 240 animation callback intervals per run. The dense test canvas had 48 Glass text blocks overlapping shapes.

| Renderer | Demo median / p95 | Demo gaps over 20 ms | Dense median / p95 | Dense gaps over 20 ms |
| --- | ---: | ---: | ---: | ---: |
| CanvasKit | 6 / 13 ms | 0% | 18 / 37 ms | 40% |
| Skwasm, single-threaded | 18 / 25 ms | 21% | 30 / 37 ms | 99% |
| Skwasm, raster worker enabled | 6 / 7 ms | 0% | 6 / 12 ms | 0% |

On the same isolated origin, setting `forceSingleThreadedSkwasm: true` brought the demo result back to 18 / 25 ms. With the raster worker enabled, the demo returned to 6 / 7 ms. This isolated the threading change from the response headers.

The [hosting headers](../../web/_headers) set `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless`. Cloudflare Workers applies them to the built assets. The browser reports `window.crossOriginIsolated === true`, and Flutter starts the Skwasm raster worker automatically in Firefox and Chromium. The `credentialless` setting leaves Safari without cross-origin isolation. [Cloudflare static asset headers](https://developers.cloudflare.com/workers/static-assets/headers/) · [Flutter WebAssembly threading](https://docs.flutter.dev/platform-integration/web/wasm)

The release build served through local Wrangler returned both headers on the workspace and shared-canvas routes. Firefox loaded `skwasm_heavy.wasm`, and its raster worker returned image bitmaps during the demo pan. The callback gaps were again 6 / 7 ms. Chromium loaded `skwasm.wasm` under isolation.

## Regression check

1. Run `make build` and serve the release build through local Wrangler with a runtime that supports the project's compatibility date. Use the deployed URL to check the production response. Python's static file server ignores `_headers` and can serve as the single-threaded control.
2. In a fresh Firefox session, check both isolation headers on the document response for the workspace and a shared-canvas URL. Wait for `#startup-loader` to disappear and verify that the canvas controls are visible. Check that `window.crossOriginIsolated` is `true` and the Network panel shows `main.dart.wasm` and `skwasm_heavy.wasm`. Firefox's performance profiler can confirm Skwasm raster activity on a worker during a pan.
3. Warm up a dense canvas and record several passes along the same pan path. Keep the canvas, zoom, viewport, and surface settings fixed when comparing changes. Check for visible hitching and compare animation callback gaps. A successful startup covers renderer selection. Smooth panning also depends on the raster worker and the workload.

## Limits

The timings measure browser animation callback gaps on two local canvases. Presented frames, input latency, and the originally reported canvas remain unmeasured. The hosting change was verified locally, and production and signed-in Sync verification remain pending. The original Sync recording covered single-threaded Skwasm. Safari verification remains pending until a supported Safari installation is available.
