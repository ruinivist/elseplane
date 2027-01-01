import 'package:elseplane/library/canvas_library.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('derives root-relative canvas parent and serialized paths', () {
    final library = CanvasLibrary(
      currentId: 'map',
      files: [
        CanvasFile(id: 'root', name: 'Root', document: CanvasLibrary.emptyDocument),
        const CanvasFile(id: 'school', name: 'School'),
        const CanvasFile(id: 'room', name: 'Room 2', parentId: 'school'),
        CanvasFile(id: 'map', name: 'Map', parentId: 'room', document: CanvasLibrary.emptyDocument),
      ],
    );

    expect(library.parentDirectory('root'), '');
    expect(library.parentDirectory('map'), 'School/Room 2');
    expect(library.serializedPath('map'), 'School/Room 2/Map.canvas.json');
    expect(() => library.serializedPath('school'), throwsArgumentError);
    library.validatePaths();
  });

  test('allows literal case variants and reserved words as canvas titles', () {
    final library = CanvasLibrary(
      currentId: 'canvas',
      files: [
        CanvasFile(id: 'canvas', name: 'attachments', document: CanvasLibrary.emptyDocument),
        const CanvasFile(id: 'folder1', name: 'School'),
        const CanvasFile(id: 'folder2', name: 'school'),
      ],
    )..validatePaths();
    expect(library.serializedPath('canvas'), 'attachments.canvas.json');
    expect(library.nameError('attachments', null, isFolder: true), isNotNull);
    expect(library.nameError('.git', null, isFolder: true), isNotNull);
  });

  test('path validation preserves literal imported whitespace while local names trim', () {
    final literalLibrary = _library(name: '  Map  ')..validatePaths();

    expect(literalLibrary.serializedPath('canvas'), '  Map  .canvas.json');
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
          const CanvasFile(id: 'folder', name: 'Map.canvas.json'),
        ],
      ).validatePaths,
      throwsFormatException,
    );
  });

  test('sibling names must differ exactly, in creation, renames and moves', () {
    final library = CanvasLibrary(
      currentId: 'map',
      files: [
        CanvasFile(id: 'map', name: 'Map', document: CanvasLibrary.emptyDocument),
        const CanvasFile(id: 'folder', name: 'Folder'),
        CanvasFile(id: 'nested-map', name: 'Map', parentId: 'folder', document: CanvasLibrary.emptyDocument),
        CanvasFile(id: 'nested-lower', name: 'map', parentId: 'folder', document: CanvasLibrary.emptyDocument),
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
    final files = [CanvasFile(id: 'canvas', name: 'Map', document: CanvasLibrary.emptyDocument)];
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
          const CanvasFile(id: 'folder', name: 'Projects'),
          const CanvasFile(id: 'reserved', name: '.git', parentId: 'folder'),
          CanvasFile(id: 'canvas', name: 'Map', parentId: 'reserved', document: CanvasLibrary.emptyDocument),
        ],
      ).validatePaths(),
      throwsFormatException,
    );

    final library = CanvasLibrary(
      currentId: 'canvas',
      files: [
        CanvasFile(id: 'canvas', name: 'Project', document: CanvasLibrary.emptyDocument),
        const CanvasFile(id: 'folder', name: 'Destination'),
        const CanvasFile(id: 'collision', name: 'Project.canvas.json', parentId: 'folder'),
      ],
    );
    expect(() => library.move('canvas', parentId: 'folder'), throwsFormatException);
  });
}

CanvasLibrary _library({required String name}) => CanvasLibrary(
  currentId: 'canvas',
  files: [CanvasFile(id: 'canvas', name: name, document: CanvasLibrary.emptyDocument)],
);
