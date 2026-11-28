import 'package:elseplane/canvas/editor/canvas_search_service.dart';
import 'package:flutter/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final worker = CanvasSearchServiceWorker();
  var started = false;
  String result;
  try {
    await worker.start().timeout(const Duration(seconds: 10));
    started = true;
    await worker
        .update(
          removed: [],
          markdown: {'note': 'Ship **today**'},
          codeTitles: {'code': 'Ship today'},
          codeSources: {'code': 'ship today();'},
          shapeLabels: {},
        )
        .timeout(const Duration(seconds: 10));
    final hits = decodeCanvasSearchHits(await worker.search(' SHIP TODAY ').timeout(const Duration(seconds: 10)));
    result = hits.length == 1 && hits['code']?.first == 'codeTitle' ? 'FIND_WORKER_OK' : 'FIND_WORKER_BAD_RESULT';
  } on Object catch (error) {
    result = '${started ? 'FIND_WORKER_QUERY_FAILED' : 'FIND_WORKER_UNAVAILABLE'}: $error';
  } finally {
    worker.stop();
  }
  debugPrint(result);
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: Text(result)),
    ),
  );
}
