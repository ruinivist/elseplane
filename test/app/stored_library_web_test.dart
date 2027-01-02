// Starts the app on browser storage as released web versions left it. Write it by hand, never with app code.
// The browser of a test run has a temporary profile, so this never meets a real library.

@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart';

import '../support/stored_data.dart';

void main() {
  // Startup turns off the browser's menu, which nothing in a test answers.
  TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.contextMenu,
    (_) async => null,
  );

  test('a stored library opens with its canvas and its picture', () async {
    const name = 'elseplane.canvas.library';
    final root = await window.navigator.storage.getDirectory().toDart;
    addTearDown(() async {
      window.sessionStorage.clear();
      await root.removeEntry('attachments', FileSystemRemoveOptions(recursive: true)).toDart;
      await _done(window.indexedDB.deleteDatabase(name));
    });

    final request = window.indexedDB.open(name, 3);
    request.onupgradeneeded = ((Event _) {
      final database = request.result! as IDBDatabase;
      database.createObjectStore('metadata').put(storedList.toJS, 'library'.toJS);
      database.createObjectStore('documents').put(storedCanvas.toJS, 'a'.toJS);
      database.createObjectStore('committedDocuments').put(storedCanvas.toJS, 'a'.toJS);
      database.createObjectStore('claims').put('an older window'.toJS, 'a'.toJS);
    }).toJS;
    await _done(request);
    (request.result! as IDBDatabase).close();

    final [folder, file] = storedPicture.split('/');
    final directory = await root.getDirectoryHandle(folder, FileSystemGetDirectoryOptions(create: true)).toDart;
    final handle = await directory.getFileHandle(file, FileSystemGetFileOptions(create: true)).toDart;
    final writer = await handle.createWritable().toDart;
    await writer.write(Uint8List.fromList(storedPictureBytes).toJS).toDart;
    await writer.close().toDart;

    await expectStoredLibraryOpens();
  });
}

Future<void> _done(IDBRequest request) {
  final result = Completer<void>();
  request.onsuccess = ((Event _) => result.complete()).toJS;
  request.onerror = ((Event _) => result.completeError(request.error!)).toJS;
  return result.future;
}
