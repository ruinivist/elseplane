// What released versions stored, written by hand. Never build these texts with app code.

import 'dart:async';
import 'dart:convert';

import 'package:elseplane/app/app_platform.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------- Texts ----------

const storedPicture = 'attachments/123e4567-e89b-42d3-a456-426614174000.png';
const storedPictureBytes = [1, 2, 3];

/// The file list, which names the canvas `a`.
const storedList = '''
{
  "version": 2,
  "currentId": "a",
  "githubDestination": {"accountId": 1, "repositoryId": 2, "owner": "me", "repository": "notes", "branch": "main"},
  "entries": [
    {"id": "f", "name": "School", "parentId": null, "kind": "folder"},
    {"id": "a", "name": "Plan", "parentId": "f", "kind": "canvas", "githubBaseline": {
      "destination": {"accountId": 1, "repositoryId": 2, "owner": "me", "repository": "notes", "branch": "main"},
      "path": "School/Plan.canvas.json"}}
  ]
}
''';

/// Holds every element type, and every optional field at least once. Set a new field here too.
const storedCanvas =
    '''
{
  "version": 15,
  "background": "plain",
  "viewport": {"x": -31.25, "y": 20, "scale": 1.5},
  "outline": [{"elementId": "frame", "children": [{"elementId": "text"}]}],
  "elements": [
    {"id": "frame", "type": "frame", "autoArrange": false, "locked": true, "position": {"x": 1, "y": 2},
     "size": {"width": 800, "height": 600}, "color": "blue", "name": "Week"},
    {"id": "text", "type": "text", "autoArrange": false, "locked": true, "frameId": "frame", "autoFrame": false,
     "rotation": 0.5, "position": {"x": 3, "y": 4}, "size": {"width": 320, "height": 180}, "markdown": "# Plan",
     "style": {"fontFamily": "Inter", "fontSize": 24, "color": "red", "background": "glass"}},
    {"id": "code", "type": "code", "autoArrange": true, "locked": true, "frameId": "frame", "autoFrame": false,
     "rotation": 0.5, "position": {"x": 5, "y": 6}, "size": {"width": 600, "height": 400}, "language": "dart",
     "source": "void main() {}", "title": "main.dart", "showLineNumbers": true, "background": "transparent"},
    {"id": "picture", "type": "media", "autoArrange": true, "locked": true, "frameId": "frame", "autoFrame": false,
     "rotation": 0.5, "position": {"x": 7, "y": 8}, "width": 480, "url": "$storedPicture", "aspectRatio": 1.5},
    {"id": "pdf", "type": "media", "autoArrange": true, "rotation": 0, "position": {"x": 7, "y": 8}, "width": 480,
     "url": "attachments/123e4567-e89b-42d3-a456-426614174001.pdf",
     "pdf": {"title": "Book", "height": 640, "page": 4, "offset": 0.25, "zoom": 1.5}},
    {"id": "shape", "type": "shape", "autoArrange": true, "locked": true, "frameId": "frame", "autoFrame": false,
     "rotation": 0.5, "kind": "ellipse", "position": {"x": 9, "y": 10}, "size": {"width": 80, "height": 90},
     "strokeColor": 4278190335, "fillColor": "default", "strokeWidth": 3, "text": "Label", "labelFontSize": 18,
     "labelFontFamily": "Inter", "labelColor": "green"},
    {"id": "pen", "type": "pen", "autoArrange": true, "locked": true, "frameId": "frame", "autoFrame": false,
     "position": {"x": 11, "y": 12}, "points": [{"x": 0, "y": 0, "pressure": 0.5}, {"x": 5, "y": 6, "pressure": 1}],
     "color": "pink", "width": 8, "streamline": 0.75},
    {"id": "arrow", "type": "arrow", "autoArrange": true, "locked": true, "frameId": "frame", "autoFrame": false,
     "start": {"x": 1, "y": 1}, "controls": [{"x": 20, "y": 30}], "end": {"x": 90, "y": 80}, "color": "gray",
     "strokeStyle": "dashed", "strokeWidth": 2, "startAttachment": {"targetId": "text", "side": "right"},
     "endAttachment": {"targetId": "shape", "side": "left"}}
  ]
}
''';

// ---------- Checks ----------

/// Starts the app's storage on the texts above, which the test put where released versions keep them.
Future<void> expectStoredLibraryOpens() => checkStoredData(() async {
  final services = await initializePlatform();
  addTearDown(() => closeLibrary(services.library, startupFailed: true));
  final opened = await services.library.open(null);
  expect(opened, isNotNull, reason: 'The app found no library.');
  expect(opened!.library.toJson(), jsonDecode(storedList));
  expect(opened.canvas.document.toJson(), jsonDecode(storedCanvas));
  expect(opened.canvas.committed?.toJson(), jsonDecode(storedCanvas), reason: 'The canvas as GitHub has it.');
  expect(await services.attachments.readIfExists(storedPicture), storedPictureBytes, reason: 'The picture.');
});

/// Runs [check]. If it fails, says what to decide.
Future<void> checkStoredData(FutureOr<void> Function() check) async {
  try {
    await check();
  } on Object catch (error) {
    fail('''
$error

This change breaks what released versions stored: the app no longer finds it, reads it or writes it the same way.
People have real canvases in this format. If you did not mean to change it, undo that. If you did, stop and ask the
owner what happens to those canvases. Only then raise the version and change the stored data in this test by hand.
''');
  }
}
