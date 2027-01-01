import 'dart:convert';

import 'package:elseplane/library/canvas_library.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/error_matchers.dart';
import '../support/library_fixtures.dart';

void main() {
  Map<String, Object?> entry(String id, {String kind = 'canvas', String? parentId, Object? githubBaseline}) => {
    'id': id,
    'name': id,
    'parentId': parentId,
    'kind': kind,
    'githubBaseline': ?githubBaseline,
  };
  Map<String, Object?> library(List<Object?> entries, [Map<String, Object?> change = const {}]) => {
    'version': 2,
    'currentId': 'a',
    'githubDestination': null,
    'entries': entries,
    ...change,
  };
  final baseline = {'destination': testGitHubDestination.toJson(), 'path': 'a.canvas.json'};

  test('a stored list keeps its format', () {
    final json = library(
      [entry('folder', kind: 'folder'), entry('a', parentId: 'folder', githubBaseline: baseline)],
      {'githubDestination': testGitHubDestination.toJson()},
    );
    expect(CanvasLibrary.fromJson(jsonDecode(jsonEncode(json))).toJson(), json);
  });

  test('refuses invalid lists', () {
    for (final (json, message) in [
      (<Object?>[], 'library metadata must be an object'),
      (library([entry('a')], {'version': 3}), 'Invalid library metadata version'),
      (library([entry('a')], {'unknown': false}), 'Invalid library metadata fields'),
      (library([entry('a')], {'entries': null}), 'Library entries must be a list'),
      (library([entry('a')..['unknown'] = false]), 'Invalid library entry fields'),
      (library([entry('a')..remove('name')]), 'Invalid library entry name'),
      (library([entry('a')..remove('parentId')]), 'Library entry without a parent id'),
      (library([entry('a', kind: 'other')]), 'Invalid library entry kind'),
      (library([entry('a'), entry('a')]), 'Invalid file name or id'),
      (library([entry('a', parentId: 'missing')]), 'Invalid parent folder'),
      (library([entry('a'), entry('b', parentId: 'a')]), 'Invalid parent folder'),
      (
        library([
          entry('a'),
          entry('x', kind: 'folder', parentId: 'y'),
          entry('y', kind: 'folder', parentId: 'x'),
        ]),
        'Folder cycle',
      ),
      (library([entry('a', kind: 'folder')]), 'Current file must be a canvas'),
      (library([entry('a'), entry('x', kind: 'folder', githubBaseline: baseline)]), 'Folder has a GitHub baseline'),
      (
        library([
          entry('a', githubBaseline: {...baseline, 'path': 'a.txt'}),
        ]),
        'Invalid GitHub baseline canvas path',
      ),
    ]) {
      expect(
        () => CanvasLibrary.fromJson(jsonDecode(jsonEncode(json))),
        throwsFormatExceptionWith(message),
        reason: message,
      );
    }
  });
}
