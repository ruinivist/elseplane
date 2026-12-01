// Enables Skwasm on any browser that passes Flutter's capability checks.
// Flutter expands this template for the bootstrap script loaded by index.html.
{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    wasmAllowList: { blink: true, gecko: true, webkit: true, unknown: true },
  },
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
