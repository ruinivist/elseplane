# Development

## Browser-debug quick start

Run commands from the repository root with one fresh, unique lowercase task
slug of at most 48 characters. Reuse that `TASK` for the run's commands.

| Command | Effect |
| --- | --- |
| `make debug-start TASK=shape-resize-1` | Start one owned incognito Flutter/Chrome debug run. |
| `make debug-status TASK=shape-resize-1` | Read-only ownership and runner-readiness check. |
| `make debug-reload TASK=shape-resize-1` | Request hot reload for that run. |
| `make debug-restart TASK=shape-resize-1` | Request hot restart for that run. |
| `make debug-stop TASK=shape-resize-1` | Safely stop that run after debugging is finished. |

Start the run, copy the literal lowercase `browser_session` from its successful
JSON output, then [attach CDP to the existing app tab](../../.agents/skills/elseplane-debug/SKILL.md#attach-to-the-running-app).
For authenticated work only, follow the skill's [optional authentication
checkpoint](../../.agents/skills/elseplane-debug/SKILL.md#optional-authentication-checkpoint).
Debug the task UI, using reload or restart only as needed; run
`make debug-stop TASK=shape-resize-1` only when finished. `state: ready` means
runner readiness, not app UI or authentication readiness. On failure, parse the
first JSON error line on stderr (`error_code`, `message`, `next_action`), not
Make's following error banner. See the [self-contained debug
skill](../../.agents/skills/elseplane-debug/SKILL.md) for the complete workflow
and safety details.

## Prerequisites

For local GitHub App authorization, follow the [GitHub setup
playbook](github-setup.md) before starting the app.

Install Flutter with a Dart SDK satisfying the constraint in `pubspec.yaml`,
then fetch project dependencies:

```sh
flutter pub get
```

The Makefile's browser run targets require Chrome. `make deploy` additionally
requires Wrangler configuration and credentials.

The owned browser-debug targets require native Linux, `python3`, `make`, `tmux`,
Flutter, `/usr/bin/chromium`, `agent-browser`, Go, Docker Engine and Compose,
and trusted local HTTPS. Caddy and the configured native Go mediator must
already be running. These targets do not install or start shared services; they
manage only the owned Flutter/Chrome run and attached browser session. See
[`local-mediator/README.md`](../../local-mediator/README.md) for setup.

These are separate targets; the defaults for `make run`, `make run-release`,
and `make build` remain unchanged.

## Commands

| Command | Effect |
| --- | --- |
| `make run` | Run the app in Chrome with the current Git SHA. |
| `make run-release` | Run a release build in Chrome with the current Git SHA. |
| `make build` | Build the web app with the current Git SHA. |
| `make test-vm` | Run portable and native tests on the Flutter VM. Set `VM_TEST_ARGS` to pass extra `flutter test` flags. |
| `make test-web` | Run files marked `@TestOn('browser')` in Chrome. |
| `make test-js` | Test the inline script in `web/index.html`. Needs Node. |
| `make test` | Run all three suites locally. CI runs them in parallel, except for pushes and pull requests that change only `docs/` or root Markdown files. |
| `make test-tools` | Test the `elseplane-debug` scripts. Not part of `make test` or CI. |
| `make test-lints` | Check and test the theme lint rules in `tool/theme_lints`. Not part of `make test`, but CI runs it. |
| `make workers` | Generate Squadron bindings and compile the worker assets for JavaScript and WebAssembly. |
| `make deploy` | Build, then run `wrangler deploy`. |
| `make fmt` | Format Dart files under `lib/`, `test/` and `tool/theme_lints/`. |
| `make preview` | Start Flutter's widget preview tool. |

The five `make debug-*` commands are listed in the quick start above.

`make run`, `make run-release`, and `make build` prepare worker assets before starting Flutter. For a direct JavaScript build, run `make workers` before `flutter build web`; Flutter does not generate these assets, and Find is unavailable without them. After changing a worker service, restart the run so the browser loads the rebuilt worker. Add the service entry point to `WORKER_SERVICES` in `Makefile` when adding an approved worker; see [ADR 0011](../adr/0011-use-squadron-for-background-workers.md).

To check the Find worker on its own, run `make workers`, then build `tool/canvas_search_worker_smoke.dart` with `flutter build web --target=tool/canvas_search_worker_smoke.dart`. Repeat with `--wasm` for WebAssembly. Serve each output over loopback HTTP. In Chromium, look for `FIND_WORKER_OK` in Console and a successful worker script request in Network. On a separate served copy with `workers/` absent, expect a failed asset request and `FIND_WORKER_UNAVAILABLE`, not a successful search.

Run a focused test on the VM unless its file is marked `@TestOn('browser')`.
For Chromium, set `CHROME_EXECUTABLE=/usr/bin/chromium` for the browser
command or Make target.

```sh
flutter analyze
flutter test test/canvas/document/canvas_document_test.dart
CHROME_EXECUTABLE=/usr/bin/chromium flutter test --platform chrome test/app/app_web_test.dart
make build
```

Follow the [project testing guidance](../../AGENTS.md#project-guidance): run
focused tests for the behavior your change affects. The full Chrome suite is
not a routine pre-commit step. Documentation-only changes need link and diff
checks, not a Flutter test or build.

## Theme lint rules

`flutter analyze` also checks app widgets against the [theme guide](../arch/theme.md), using the
analyzer plugin in `tool/theme_lints`. CI runs both `flutter analyze` and `make test-lints`. Turn a
rule on or off with its line under `plugins` in `analysis_options.yaml`. The folders it skips are
listed in `tool/theme_lints/lib/src/scope.dart`. For a real exception, write
`// ignore: theme_lints/raw_color, <reason>` above the line. When upgrading Flutter, also move
`analysis_server_plugin` in `tool/theme_lints/pubspec.yaml` to the release that matches, then run
`make test-lints`: `flutter analyze` reports no issues when the plugin fails to load.

The plugin adds a while to each run. For a quick local check, use `flutter analyze --no-plugins`, which
skips these rules. The full `flutter analyze` is the real check, and it is what CI runs.

## Feature flags

Edit the `static const` values in `lib/app/feature_flags.dart` and rebuild.
`themeSelection` and `surfaceStyleSelection` default to `false`: the app uses
Dark and Glass and hides their settings. New users start in Dark and Glass even
when selection is enabled.

App composition owns these flags and passes them to `AppearanceController`.
Settings shows only the choices the controller offers. Future tool flags must
guard activation and keyboard shortcuts as well as toolbar buttons.
