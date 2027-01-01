// The path rules of the portable file tree.
// Paths are literal: case, spaces and Unicode forms are kept and compared as they are.

import 'package:elseplane/attachments/attachment_store.dart';

const canvasFileSuffix = '.canvas.json';

// ---------- Paths ----------

final _uriSchemePattern = RegExp('^[A-Za-z][A-Za-z0-9+.-]*:');
final _drivePrefixPattern = RegExp('^[A-Za-z]:');
final _controlCharactersPattern = RegExp(r'[\u0000-\u001F\u007F-\u009F]');

/// Rejects an empty, absolute or relative (`..`) path, an empty part, a backslash, a control character and a
/// leading `name:`.
void validatePortablePath(String path) {
  if (path.contains(r'\') ||
      _controlCharactersPattern.hasMatch(path) ||
      _uriSchemePattern.hasMatch(path) ||
      path
          .split('/')
          .any((part) => part.isEmpty || part == '.' || part == '..' || _drivePrefixPattern.hasMatch(part))) {
    throw const FormatException('Invalid attachment path');
  }
}

/// Whether a canvas or folder can have [name], which must be a valid path by itself.
bool isUsableName(String name) {
  try {
    validatePortablePath(name);
    return name.trim().isNotEmpty && !name.contains('/');
  } on FormatException {
    return false;
  }
}

/// The folder that holds [path], or '' for the root.
String parentPath(String path) => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

/// The reference that canvases use for the attachment at [path].
String attachmentReference(String path) => 'attachments/${path.split('/').last}';

String joinPath(String parent, String name) => parent.isEmpty ? name : '$parent/$name';

/// Every folder above [path], outermost first.
Iterable<String> foldersAbove(String path) sync* {
  for (var slash = path.indexOf('/'); slash >= 0; slash = path.indexOf('/', slash + 1)) {
    yield path.substring(0, slash);
  }
}

String canvasNameFromPath(String path) =>
    path.substring(path.lastIndexOf('/') + 1, path.length - canvasFileSuffix.length);

// ---------- Meaning ----------

/// `attachments` holds pictures and PDFs, and `.git` belongs to Git. Other spellings, such as `Attachments`, are
/// ordinary folders.
bool isReservedFolder(String name) => name == 'attachments' || name == '.git';

enum PortableFileKind {
  canvas,
  attachment,

  /// Anything else, such as a README or a file in `.git`. Imports ignore it and exports never hold it.
  other,
}

/// What the file at [path] is. Throws if it looks like a canvas or attachment but is misplaced or misnamed.
PortableFileKind portableFileKind(String path) {
  validatePortablePath(path);
  final folders = path.split('/')..removeLast();
  final inGit = folders.contains('.git');
  if (folders.lastOrNull == 'attachments') {
    if (!isCanvasAttachmentReference(attachmentReference(path))) throw const FormatException('Invalid attachment path');
    if (folders.indexOf('attachments') != folders.length - 1) throw FormatException('Invalid attachment path: $path');
    return inGit ? PortableFileKind.other : PortableFileKind.attachment;
  }
  if (inGit || !path.endsWith(canvasFileSuffix)) return PortableFileKind.other;
  if (folders.contains('attachments')) throw FormatException('Canvas inside attachments namespace: $path');
  if (canvasNameFromPath(path).trim().isEmpty) throw FormatException('Invalid canvas path: $path');
  return PortableFileKind.canvas;
}

/// Whether an import has to mention the file at [path] if it skips it. The path may be unusable, and a ZIP from Windows
/// may hold backslashes. Anything that is no canvas and not in an `attachments` folder is ignored like a README.
bool belongsToCanvases(String path) {
  final folders = path.split(RegExp(r'[/\\]'))..removeLast();
  return !folders.contains('.git') && (path.endsWith(canvasFileSuffix) || folders.contains('attachments'));
}

// ---------- Trees ----------

/// Checks that the paths can exist together, and returns every folder, named or implied.
Set<String> checkPortableTree({required Iterable<String> files, required Iterable<String> folders}) {
  final seen = <String>{};
  final allFolders = {...folders};
  for (final path in [...folders, ...files]) {
    validatePortablePath(path);
    if (!seen.add(path)) throw FormatException('Duplicate transfer path: $path');
    allFolders.addAll(foldersAbove(path));
  }
  final conflicts = files.where(allFolders.contains).toList()..sort();
  if (conflicts.isNotEmpty) throw FormatException('Conflicting transfer path: ${conflicts.first}');
  return Set.unmodifiable(allFolders);
}

/// Also checks that the tree holds only what Elseplane writes: canvases, attachments and ordinary folders.
Set<String> checkLibraryTree({required Iterable<String> files, required Iterable<String> folders}) {
  for (final path in folders) {
    final reserved = path.split('/').where(isReservedFolder).firstOrNull;
    if (reserved != null) throw FormatException('Reserved folder name: $reserved');
  }
  for (final path in files) {
    if (portableFileKind(path) == PortableFileKind.other) throw FormatException('Unsupported transfer file: $path');
  }
  return checkPortableTree(files: files, folders: folders);
}
