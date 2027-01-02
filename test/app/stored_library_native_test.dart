// Starts the app on files as released Linux versions left them. Write them by hand, never with app code.

@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/stored_data.dart';

void main() {
  test('a stored library opens with its canvas and its picture', () async {
    final root = Directory.systemTemp.createTempSync('elseplane-stored-');
    addTearDown(() => root.deleteSync(recursive: true));
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    // Never go on with the real library.
    expect((await getApplicationSupportDirectory()).path, root.path);

    sqlite3.open('${root.path}/library.sqlite3')
      ..execute('CREATE TABLE metadata (id INTEGER PRIMARY KEY CHECK (id = 1), json TEXT NOT NULL)')
      ..execute('CREATE TABLE documents (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)')
      ..execute('CREATE TABLE committed_documents (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)')
      ..execute('PRAGMA user_version = 2')
      ..execute('INSERT INTO metadata VALUES (1, ?)', [storedList])
      ..execute("INSERT INTO documents VALUES ('a', ?)", [storedCanvas])
      ..execute("INSERT INTO committed_documents VALUES ('a', ?)", [storedCanvas])
      ..close();
    File('${root.path}/media/$storedPicture')
      ..createSync(recursive: true)
      ..writeAsBytesSync(storedPictureBytes);

    await expectStoredLibraryOpens();
  });
}
