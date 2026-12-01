# Web renderer selection

Reviewed December 1, 2026, on Linux with Flutter 3.50.1 and Elseplane `6592ee0` plus the bootstrap change.

## Scope and method

The [build target](../../Makefile) already runs `flutter build web --wasm` and produces both the Dart Wasm build with Skwasm and the JavaScript build with CanvasKit. The [bootstrap template](../../web/flutter_bootstrap.js) opts every browser engine into Wasm while preserving the build's service-worker settings. Flutter checks browser capabilities at startup and selects CanvasKit when the Wasm build cannot run. [Flutter WebAssembly support](https://docs.flutter.dev/platform-integration/web/wasm)

Run the release build and serve it on loopback.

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

## Limits

Safari verification remains pending until a supported Safari installation is available. The Sync recording covers single-threaded Skwasm on the local server. The signed-in Sync view remains unverified.
