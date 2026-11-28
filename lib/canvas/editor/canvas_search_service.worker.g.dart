// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'canvas_search_service.dart';

// **************************************************************************
// Generator: WorkerGenerator 9.3.2 (Squadron 7.4.5)
// **************************************************************************

// dart format width=80
/// Command ids used in operations map
const int _$matchesId = 1;
const int _$searchId = 2;
const int _$updateId = 3;

/// WorkerService operations for CanvasSearchService
extension on CanvasSearchService {
  OperationsMap _$getOperations() => OperationsMap({
    _$matchesId: ($req) async {
      final bool $res;
      try {
        final $dsr = _$Deser(contextAware: false);
        $res = await matches($dsr.$0($req.args[0]), $dsr.$1($req.args[1]));
      } finally {}
      return $res;
    },
    _$searchId: ($req) async {
      final String $res;
      try {
        final $dsr = _$Deser(contextAware: false);
        $res = await search($dsr.$0($req.args[0]));
      } finally {}
      return $res;
    },
    _$updateId: ($req) {
      final $dsr = _$Deser(contextAware: false);
      return update(
        removed: $dsr.$1($req.args[0]),
        markdown: $dsr.$2($req.args[1]),
        codeTitles: $dsr.$2($req.args[2]),
        codeSources: $dsr.$2($req.args[3]),
        shapeLabels: $dsr.$2($req.args[4]),
      );
    },
  });
}

/// Invoker for CanvasSearchService, implements the public interface to invoke the
/// remote service.
base mixin _$CanvasSearchService$Invoker on Invoker
    implements CanvasSearchService {
  @override
  Future<bool> matches(String phrase, List<String> fields) async {
    final dynamic $res = await send(_$matchesId, args: [phrase, fields]);
    try {
      final $dsr = _$Deser(contextAware: false);
      return $dsr.$3($res);
    } finally {}
  }

  @override
  Future<String> search(String phrase) async {
    final dynamic $res = await send(_$searchId, args: [phrase]);
    try {
      final $dsr = _$Deser(contextAware: false);
      return $dsr.$0($res);
    } finally {}
  }

  @override
  Future<void> update({
    required List<String> removed,
    required Map<String, String> markdown,
    required Map<String, String> codeTitles,
    required Map<String, String> codeSources,
    required Map<String, String> shapeLabels,
  }) => send(
    _$updateId,
    args: [removed, markdown, codeTitles, codeSources, shapeLabels],
  );
}

/// Facade for CanvasSearchService, implements other details of the service unrelated to
/// invoking the remote service.
base mixin _$CanvasSearchService$Facade implements CanvasSearchService {
  @override
  void _updateField(CanvasSearchField field, Map<String, String> changes) =>
      throw UnimplementedError();

  @override
  // ignore: unused_element
  Map<String, Map<CanvasSearchField, _SearchText>> get _blocks =>
      throw UnimplementedError();
}

/// WorkerClient for CanvasSearchService
final class $CanvasSearchService$Client extends WorkerClient
    with _$CanvasSearchService$Invoker, _$CanvasSearchService$Facade
    implements CanvasSearchService {
  $CanvasSearchService$Client(PlatformChannel channelInfo)
    : super(Channel.deserialize(channelInfo)!);
}

/// Local worker extension for CanvasSearchService
extension $CanvasSearchServiceLocalWorkerExt on CanvasSearchService {
  // Get a fresh local worker instance.
  LocalWorker<CanvasSearchService> getLocalWorker([
    ExceptionManager? exceptionManager,
  ]) => LocalWorker.create(this, _$getOperations(), exceptionManager);
}

/// WorkerService class for CanvasSearchService
base class _$CanvasSearchService$WorkerService extends CanvasSearchService
    implements WorkerService {
  _$CanvasSearchService$WorkerService() : super();

  @override
  OperationsMap get operations => _$getOperations();
}

/// Service initializer for CanvasSearchService
WorkerService $CanvasSearchServiceInitializer(WorkerRequest $req) =>
    _$CanvasSearchService$WorkerService();

/// Worker for CanvasSearchService
base class CanvasSearchServiceWorker extends Worker
    with _$CanvasSearchService$Invoker, _$CanvasSearchService$Facade
    implements CanvasSearchService {
  // ignore: use_super_parameters
  CanvasSearchServiceWorker({
    PlatformThreadHook? threadHook,
    ExceptionManager? exceptionManager,
  }) : super(
         $CanvasSearchServiceActivator(Squadron.platformType),
         threadHook: threadHook,
         exceptionManager: exceptionManager,
       );

  // ignore: use_super_parameters
  CanvasSearchServiceWorker.vm({
    PlatformThreadHook? threadHook,
    ExceptionManager? exceptionManager,
  }) : super(
         $CanvasSearchServiceActivator(SquadronPlatformType.vm),
         threadHook: threadHook,
         exceptionManager: exceptionManager,
       );

  // ignore: use_super_parameters
  CanvasSearchServiceWorker.js({
    PlatformThreadHook? threadHook,
    ExceptionManager? exceptionManager,
  }) : super(
         $CanvasSearchServiceActivator(SquadronPlatformType.js),
         threadHook: threadHook,
         exceptionManager: exceptionManager,
       );

  // ignore: use_super_parameters
  CanvasSearchServiceWorker.wasm({
    PlatformThreadHook? threadHook,
    ExceptionManager? exceptionManager,
  }) : super(
         $CanvasSearchServiceActivator(SquadronPlatformType.wasm),
         threadHook: threadHook,
         exceptionManager: exceptionManager,
       );

  @override
  List? getStartArgs() => null;
}

final class _$Deser extends MarshalingContext {
  _$Deser({super.contextAware});
  late final $0 = value<String>();
  late final $1 = list<String>($0);
  late final $2 = map<String, String>(kcast: $0, vcast: $0);
  late final $3 = value<bool>();
}
