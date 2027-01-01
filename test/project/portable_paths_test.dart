import 'package:elseplane/project/portable_paths.dart';
import 'package:flutter_test/flutter_test.dart';

const _image = '123e4567-e89b-42d3-a456-426614174000.png';

void main() {
  test('says what each file is, or refuses it', () {
    const canvas = PortableFileKind.canvas;
    const attachment = PortableFileKind.attachment;
    const other = PortableFileKind.other;
    for (final (path, kind) in <(String, PortableFileKind?)>[
      ('Map.canvas.json', canvas),
      ('A/B/Map.canvas.json', canvas),
      (' A / Map .canvas.json', canvas),
      ('attachments.canvas.json', canvas),
      ('.git.canvas.json', canvas),
      ('Attachments/Map.canvas.json', canvas),
      ('Map.CANVAS.JSON', other),
      ('README.md', other),
      ('A/attachments/$_image', attachment),
      ('Attachments/$_image', other),
      // Git's own files never become canvases or pictures.
      ('A/.git/Map.canvas.json', other),
      ('.git/attachments/$_image', other),
      // Importing these would lose or misplace a file, so the whole import stops.
      ('.canvas.json', null),
      ('A/ .canvas.json', null),
      ('attachments/Map.canvas.json', null),
      ('attachments/A/Map.canvas.json', null),
      ('attachments/photo.png', null),
      ('attachments/A/attachments/$_image', null),
      // Unsafe to store.
      ('', null),
      ('/Map.canvas.json', null),
      ('A//Map.canvas.json', null),
      ('A/Map.canvas.json/', null),
      ('./Map.canvas.json', null),
      ('A/../Map.canvas.json', null),
      (r'A\Map.canvas.json', null),
      ('A\u0001/Map.canvas.json', null),
      ('A\u0085/Map.canvas.json', null),
      ('https://example.com/Map.canvas.json', null),
      ('C:/Map.canvas.json', null),
      ('A/C:/Map.canvas.json', null),
    ]) {
      if (kind == null) {
        expect(() => portableFileKind(path), throwsFormatException, reason: path);
      } else {
        expect(portableFileKind(path), kind, reason: path);
      }
    }
  });

  test('a tree keeps names that differ in case or Unicode form and adds implied folders', () {
    expect(
      checkPortableTree(
        files: ['School/Maps/Map.canvas.json', 'school/Map.canvas.json', 'Caf\u00e9', 'Cafe\u0301'],
        folders: ['School', 'Empty'],
      ),
      {'School', 'School/Maps', 'school', 'Empty'},
    );
  });

  test('a tree refuses paths that cannot exist together', () {
    for (final (files, folders) in [
      (['Map.canvas.json', 'Map.canvas.json'], <String>[]),
      (['A', 'A/Map.canvas.json'], <String>[]),
      (['A'], ['A']),
      (['A'], ['A/B']),
      (<String>[], ['../A']),
    ]) {
      expect(
        () => checkPortableTree(files: files, folders: folders),
        throwsFormatException,
        reason: '$files $folders',
      );
    }
  });

  test('an exported tree holds only canvases, attachments and ordinary folders', () {
    expect(
      checkLibraryTree(files: ['A/Map.canvas.json', 'A/attachments/$_image'], folders: ['A']),
      {'A', 'A/attachments'},
    );
    for (final (files, folders) in [
      (['README.md'], <String>[]),
      (['.git/Map.canvas.json'], <String>[]),
      (<String>[], ['A/attachments']),
      (<String>[], ['.git']),
    ]) {
      expect(
        () => checkLibraryTree(files: files, folders: folders),
        throwsFormatException,
        reason: '$files $folders',
      );
    }
  });
}
