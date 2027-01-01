// Merges imported canvases, folders and pictures into the library.
// Used by the import dialog and for the Demo canvas.

import 'package:elseplane/attachments/attachments.dart';
import 'package:elseplane/canvas/document/attachment_references.dart';
import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/library/canvas_library.dart';
import 'package:elseplane/library/canvas_store.dart';
import 'package:elseplane/library/github_metadata.dart';
import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/project/canvas_transfer.dart';
import 'package:elseplane/project/demo_canvas.dart';
import 'package:elseplane/project/portable_paths.dart';
import 'package:uuid/uuid.dart';

// ---------- Plan ----------

/// What an import does to one list of files.
typedef ImportPlan = ({
  /// The list with everything that the import adds.
  CanvasLibrary library,

  /// The ID of every imported canvas by its path.
  Map<String, String> canvases,

  /// The paths of the canvases that get replaced.
  Set<String> replaced,

  /// What does not fit beside the other canvases and folders.
  List<TransferIssue> skipped,
});

/// Merges [candidate] into [library]. A canvas with the same path is replaced and keeps its ID. Everything else in the
/// library stays. With a [destination], records that GitHub has the canvases.
ImportPlan planImport(CanvasLibrary library, TransferCanvases candidate, {GitHubDestination? destination}) {
  final folderIds = library.folderPaths;
  final canvasIds = library.canvasPaths;
  final canvases = <String, String>{};
  final folders = <String>{};
  final skipped = <TransferIssue>[];

  // A canvas and a folder in one place need different names, and a folder cannot have the file name of a canvas.
  bool isFolder(String path) => folderIds.containsKey(path) || folders.contains(path);
  bool isCanvas(String path) => canvasIds.containsKey(path) || canvases.containsKey(path);
  bool folderFits(String path) => !isCanvas(path) && !isCanvas('$path$canvasFileSuffix');
  bool canvasFits(String path) => !isFolder(path) && !isFolder(joinPath(parentPath(path), canvasNameFromPath(path)));

  // The deepest come first, so that a folder with canvases wins over one canvas with its name.
  int depth(String path) => '/'.allMatches(path).length;
  final deepestFirst = candidate.documents.keys.toList()
    ..sort((a, b) => depth(a) == depth(b) ? a.compareTo(b) : depth(b) - depth(a));
  for (final path in deepestFirst) {
    if (!foldersAbove(path).every(folderFits)) {
      skipped.add(TransferIssue(path: path, reason: 'A canvas has the same name as its folder'));
    } else if (!canvasFits(path)) {
      skipped.add(TransferIssue(path: path, reason: 'A folder has the same name'));
    } else {
      folders.addAll(foldersAbove(path));
      canvases[path] = canvasIds[path] ?? const Uuid().v4();
    }
  }
  for (final path in candidate.directories) {
    final parts = [...foldersAbove(path), path];
    if (parts.every(folderFits)) {
      folders.addAll(parts);
    } else {
      skipped.add(TransferIssue(path: path, reason: 'A canvas has the same name'));
    }
  }

  GitHubBaseline? baseline(String path) => destination == null ? null : (destination: destination, path: path);
  final replaced = {
    for (final path in canvases.keys)
      if (canvasIds.containsKey(path)) canvases[path]!: path,
  };
  // A folder sorts before everything inside it.
  final newFolders = folders.where((path) => !folderIds.containsKey(path)).toList()..sort();
  for (final path in newFolders) {
    folderIds[path] = const Uuid().v4();
  }
  final newCanvases = canvases.keys.where((path) => !canvasIds.containsKey(path)).toList()..sort();
  final merged = library.copyWith(
    files: [
      for (final file in library.files)
        if (replaced[file.id] case final path?) file.copyWith(githubBaseline: baseline(path)) else file,
      for (final path in newFolders)
        LibraryEntry(
          id: folderIds[path]!,
          name: path.split('/').last,
          isFolder: true,
          parentId: folderIds[parentPath(path)],
        ),
      for (final path in newCanvases)
        LibraryEntry(
          id: canvases[path]!,
          name: canvasNameFromPath(path),
          isFolder: false,
          parentId: folderIds[parentPath(path)],
          githubBaseline: baseline(path),
        ),
    ],
  )..validatePaths();
  return (library: merged, canvases: canvases, replaced: replaced.values.toSet(), skipped: skipped);
}

// ---------- Apply ----------

/// Saves the open canvas and returns what the person looks at while agreeing to an import.
Future<SeenLibrary> seeBeforeImport(LibraryController library) async {
  await library.look();
  await _save(library);
  return await library.see();
}

/// Stores the canvases of [plan] with their pictures, and returns the plan as it fits the latest list.
///
/// Throws a [CanvasChanged] and leaves the library alone if that would replace another canvas than [plan] does, or newer
/// work than the person has [seen]. Any failure may leave unused new pictures.
Future<ImportPlan> applyImport(
  LibraryController library,
  TransferImport source,
  ImportPlan plan, {
  required SeenLibrary seen,
  GitHubDestination? destination,
}) async {
  await _save(library);
  return await library.attachments.holdAdded(() async {
    final documents = await _storePictures(library.attachments, source, plan.canvases.keys);
    // Another window may have taken the open canvas meanwhile. The import must not take it back.
    await library.look();
    late ImportPlan applied;
    await library.change((latest) {
      applied = planImport(
        latest,
        (documents: documents, directories: source.directories),
        destination: destination,
      );
      final (library: merged, :canvases, :replaced, skipped: _) = applied;
      if (replaced.any((path) => !plan.replaced.contains(path) || plan.canvases[path] != canvases[path])) {
        throw const CanvasChanged();
      }
      final replacesOpen = replaced.any((path) => canvases[path] == library.openId);
      return LibraryChange(
        merged,
        documents: canvases.map((path, id) => MapEntry(id, documents[path]!)),
        expected: {for (final path in replaced) canvases[path]!: ?_seenText(canvases[path]!, seen)},
        // The baseline keeps the document as GitHub has it.
        committed: {
          if (destination != null)
            for (final MapEntry(key: path, value: id) in canvases.entries) id: source.canvases[path]!,
        },
        open: replacesOpen && library.state == OpenCanvasState.open ? library.openId : null,
      );
    });
    return applied;
  });
}

/// The stored text that the person saw. An untouched first canvas is not stored yet. Null if nobody can read it.
String? _seenText(String id, SeenLibrary seen) {
  final stored = seen.stored;
  if (stored == null || !stored.library.hasCanvas(id)) return encodeStoredCanvas(CanvasDocument.empty());
  return stored.has(id) ? stored.text(id) : null;
}

Future<void> _save(LibraryController library) async {
  try {
    await library.save();
  } on Object {
    throw const TransferException('Could not save the open canvas');
  }
}

/// Stores the pictures and PDFs of [canvases] and returns the documents. Where a name already holds another file, the
/// documents that use it get the name that the new file was stored under.
Future<Map<String, CanvasDocument>> _storePictures(
  Attachments attachments,
  TransferImport source,
  Iterable<String> canvases,
) async {
  final documents = {for (final canvas in canvases) canvas: source.canvases[canvas]!};
  final users = <String, List<String>>{};
  for (final MapEntry(key: canvas, value: document) in documents.entries) {
    for (final path in transferImagePaths(canvas, document).intersection(source.attachmentPaths)) {
      (users[path] ??= []).add(canvas);
    }
  }
  for (final path in users.keys.toList()..sort()) {
    try {
      final reference = attachmentReference(path);
      final used = await attachments.adopt(reference, await source.readAttachment(path));
      if (used == reference) continue;
      for (final canvas in users[path]!) {
        documents[canvas] = renameAttachment(documents[canvas]!, from: reference, to: used);
      }
    } on Object {
      throw TransferException('Image write failed: $path');
    }
  }
  return documents;
}

// ---------- Demo ----------

/// Adds the bundled Demo canvas under a free name and opens it.
Future<void> createDemo(LibraryController library) async {
  await library.save();
  final demo = await loadDemoCanvas();
  final document = (await _storePictures(library.attachments, demo, demo.canvases.keys)).values.single;
  final id = const Uuid().v4();
  await library.change(
    (latest) => LibraryChange(
      latest.add(LibraryEntry(id: id, name: latest.freeName('Demo'), isFolder: false)),
      documents: {id: document},
      open: id,
    ),
  );
}
