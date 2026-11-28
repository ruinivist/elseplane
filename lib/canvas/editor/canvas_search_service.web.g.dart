// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// **************************************************************************
// Generator: WorkerGenerator 9.3.2 (Squadron 7.4.5)
// **************************************************************************

import 'package:squadron/squadron.dart';

import 'canvas_search_service.dart';

void main() {
  /// Web entry point for CanvasSearchService
  run($CanvasSearchServiceInitializer);
}

EntryPoint $getCanvasSearchServiceActivator(SquadronPlatformType platform) {
  if (platform.isJs) {
    return Squadron.uri('~/workers/canvas_search_service.web.g.dart.js');
  } else if (platform.isWasm) {
    return Squadron.uri('~/workers/canvas_search_service.web.g.dart.wasm');
  } else {
    throw UnsupportedError('${platform.label} not supported.');
  }
}
