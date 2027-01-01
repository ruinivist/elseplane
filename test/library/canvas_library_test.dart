import 'package:elseplane/library/canvas_library.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('derives the path of every canvas and folder', () {
    final library = CanvasLibrary(
      currentId: 'map',
      files: [
        _canvas('root', 'Root'),
        _folder('school', 'School'),
        _folder('room', 'Room 2', parentId: 'school'),
        _canvas('map', 'Map', parentId: 'room'),
      ],
    );

    expect(library.canvasPath('map'), 'School/Room 2/Map.canvas.json');
    expect(library.canvasPaths, {'Root.canvas.json': 'root', 'School/Room 2/Map.canvas.json': 'map'});
    expect(library.folderPaths, {'School': 'school', 'School/Room 2': 'room'});
    library.validatePaths();
  });

  test('allows literal case variants and reserved words as canvas titles', () {
    final library = CanvasLibrary(
      currentId: 'canvas',
      files: [
        _canvas('canvas', 'attachments'),
        _folder('folder1', 'School'),
        _folder('folder2', 'school'),
      ],
    )..validatePaths();
    expect(library.canvasPath('canvas'), 'attachments.canvas.json');
    expect(library.nameError('attachments', null, isFolder: true), isNotNull);
    expect(library.nameError('.git', null, isFolder: true), isNotNull);
  });

  test('path validation preserves literal imported whitespace while local names trim', () {
    final literalLibrary = _library(name: '  Map  ')..validatePaths();

    expect(literalLibrary.canvasPath('canvas'), '  Map  .canvas.json');
    expect(_library(name: 'Map').nameError('  Map  ', null), 'This name is already in use');
  });

  test('rejects unsafe literal names', () {
    final library = _library(name: 'Map');
    expect(library.nameError('Room 2', null), isNull);
    for (final name in ['', ' ', '.', '..', 'School/Room', r'School\Room', 'https:Map', 'C:Map']) {
      expect(library.nameError(name, null), isNotNull, reason: name);
      expect(_library(name: name).validatePaths, throwsFormatException, reason: name);
    }
  });

  test('a folder cannot take the serialized path of a canvas', () {
    expect(_library(name: 'Map').nameError('Map.canvas.json', null, isFolder: true), isNotNull);
    expect(
      CanvasLibrary(
        currentId: 'canvas',
        files: [
          ..._library(name: 'Map').files,
          _folder('folder', 'Map.canvas.json'),
        ],
      ).validatePaths,
      throwsFormatException,
    );
  });

  test('sibling names must differ exactly, in creation, renames and moves', () {
    final library = CanvasLibrary(
      currentId: 'map',
      files: [
        _canvas('map', 'Map'),
        _folder('folder', 'Folder'),
        _canvas('nested-map', 'Map', parentId: 'folder'),
        _canvas('nested-lower', 'map', parentId: 'folder'),
      ],
    );
    expect(library.nameError('Map', null), 'This name is already in use');
    expect(library.nameError('map', null), isNull);
    expect(library.nameError('Map', null, exceptId: 'map'), isNull);
    expect(library.nameError('Map', 'folder', exceptId: 'nested-lower'), 'This name is already in use');
    expect(library.move('nested-lower', parentId: null).file('nested-lower').parentId, isNull);
    expect(() => library.move('nested-map', parentId: null), throwsFormatException);
  });

  test('files are an unmodifiable copy of the given list', () {
    final files = [_canvas('canvas', 'Map')];
    final library = CanvasLibrary(files: files, currentId: 'canvas');
    files.clear();
    expect(library.files, hasLength(1));
    expect(library.files.clear, throwsUnsupportedError);
  });

  test('rejects reserved folders anywhere in a hierarchy and canvas path prefixes', () {
    expect(
      () => CanvasLibrary(
        currentId: 'canvas',
        files: [
          _folder('folder', 'Projects'),
          _folder('reserved', '.git', parentId: 'folder'),
          _canvas('canvas', 'Map', parentId: 'reserved'),
        ],
      ).validatePaths(),
      throwsFormatException,
    );

    final library = CanvasLibrary(
      currentId: 'canvas',
      files: [
        _canvas('canvas', 'Project'),
        _folder('folder', 'Destination'),
        _folder('collision', 'Project.canvas.json', parentId: 'folder'),
      ],
    );
    expect(() => library.move('canvas', parentId: 'folder'), throwsFormatException);
  });
}

CanvasLibrary _library({required String name}) => CanvasLibrary(
  currentId: 'canvas',
  files: [_canvas('canvas', name)],
);

LibraryEntry _canvas(String id, String name, {String? parentId}) =>
    LibraryEntry(id: id, name: name, isFolder: false, parentId: parentId);
LibraryEntry _folder(String id, String name, {String? parentId}) =>
    LibraryEntry(id: id, name: name, isFolder: true, parentId: parentId);
