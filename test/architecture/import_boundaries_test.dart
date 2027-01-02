// Holds the one table of which folder in lib/ may import which.
// Runs on the VM because it reads source directives on disk.

@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ---------- Groups ----------

const _ui = {'theme', 'ui/common'};
// It parses Markdown, so it has an entry of its own. The rest of the folder holds plain values.
const _attachmentReferences = 'canvas/document/attachment_references.dart';
const Set<String> _document = {'canvas/document', _attachmentReferences};
const Set<String> _editing = {..._document, 'canvas/geometry', 'canvas/session'};
const _input = {'canvas/input', 'canvas/input/gestures'};
const _elementTypes = {
  'canvas/elements/arrow',
  'canvas/elements/code',
  'canvas/elements/frame',
  'canvas/elements/media',
  'canvas/elements/pen',
  'canvas/elements/shape',
  'canvas/elements/text',
};
// These copy and paste without drawing, unlike the rest of their folder.
const _clipboard = 'canvas/view/canvas_clipboard.dart';
const _clipboardPayload = 'canvas/view/canvas_clipboard_payload.dart';
// This is compiled on its own, as a worker.
const _searchWorker = 'canvas/search/canvas_search_service.dart';
// Only the platform files open the stores. Everything else uses LibraryController and Attachments.
const _webCanvasStore = 'library/canvas_store_web.dart';
const _nativeCanvasStore = 'library/canvas_store_native.dart';
const _webAttachmentStore = 'attachments/attachment_store_web.dart';
const _nativeAttachmentStore = 'attachments/attachment_store_native.dart';
// Only these know which sync there is.
const _webPlatform = 'app/app_platform_web.dart';
const _nativePlatform = 'app/app_platform_native.dart';
const _sharedCanvas = 'app/shared_canvas.dart';
// What element types and the view both build on.
const Set<String> _shared = {
  ..._editing,
  ..._input,
  'canvas/widgets',
  'canvas/elements',
  'canvas/elements/markdown',
  'attachments',
  ..._ui,
};
const Set<String> _library = {'library', 'project', 'attachments', ..._document};
const Set<String> _app = {
  'canvas/document',
  'canvas/session',
  'canvas/input',
  'canvas/search',
  'canvas/widgets',
  'canvas/view',
  'project',
  'library',
  'library/widgets',
  'sync',
  'attachments',
  'settings',
  ..._ui,
};

// ---------- Tables ----------

/// What each folder may import from lib/, besides itself. Only the owner adds a folder or allows more.
/// Every folder that holds code has an entry. A file with its own entry doesn't count as part of its folder.
final Map<String, Set<String>> _mayImport = {
  'theme': {},
  'ui/common': {'theme'},
  'ui/previews': _ui,
  'attachments/attachment_reference.dart': {},
  'attachments': {'attachments/attachment_reference.dart'},
  _webAttachmentStore: {'attachments'},
  _nativeAttachmentStore: {'attachments'},
  'canvas/document': {'attachments/attachment_reference.dart'},
  _attachmentReferences: {'attachments/attachment_reference.dart', 'canvas/document'},
  'canvas/geometry': {'canvas/document'},
  'canvas/session': {..._document, 'canvas/geometry'},
  'canvas/search': {..._editing, _searchWorker},
  _searchWorker: {},
  for (final path in _input) path: {..._editing, ..._input},
  'canvas/widgets': {..._editing, ..._input, ..._ui},
  'canvas/elements': _editing,
  'canvas/elements/markdown': _shared,
  // Element types never import each other.
  for (final path in _elementTypes) path: _shared,
  'canvas/elements/previews': {..._shared, ..._elementTypes, 'ui/previews'},
  _clipboardPayload: {'canvas/document'},
  _clipboard: {..._editing, 'attachments', _clipboardPayload},
  'canvas/view': {..._shared, ..._elementTypes, 'canvas/search', _clipboard},
  'project': {'attachments', ..._document},
  'library': _library,
  _webCanvasStore: {'library'},
  _nativeCanvasStore: {'library'},
  'library/widgets': {..._library, ..._ui},
  'library/previews': {..._library, 'library/widgets', ..._ui, 'ui/previews'},
  'sync': {'library', 'project', 'attachments', 'ui/common'},
  'sync/github': {'sync', ..._library, ..._ui},
  'sync/publishing': {'sync', ..._library, ..._ui},
  'settings': {'canvas/document', ..._ui},
  'app': {..._app, _webPlatform, _nativePlatform, _sharedCanvas},
  _webPlatform: {'app', 'library', 'project', 'attachments', 'sync/github', _webCanvasStore, _webAttachmentStore},
  _nativePlatform: {
    'app',
    'library',
    'project',
    'attachments',
    'sync/publishing',
    _nativeCanvasStore,
    _nativeAttachmentStore,
  },
  _sharedCanvas: {'app', ..._app, _attachmentReferences, 'sync/github'},
  'main.dart': {'app', 'settings'},
};

/// The only outside libraries these may import. Anything without an entry may import all of them.
final Map<String, Set<String>> _onlyOutside = {
  'attachments/attachment_reference.dart': {},
  'attachments': {
    'dart:async',
    'dart:typed_data',
    'dart:ui',
    'package:crypto/crypto.dart',
    _foundation,
    'package:pdfrx/pdfrx.dart',
    'package:super_clipboard/super_clipboard.dart',
    'package:uuid/data.dart',
    _uuid,
  },
  _webAttachmentStore: {'dart:async', 'dart:js_interop', 'dart:typed_data', 'package:web/web.dart'},
  _nativeAttachmentStore: {'dart:io', 'dart:typed_data', 'package:path/path.dart', _uuid},
  'canvas/document': {..._values, 'package:json_annotation/json_annotation.dart'},
  'canvas/geometry': {..._values, 'package:perfect_freehand/perfect_freehand.dart'},
  _attachmentReferences: {'package:flutter_markdown_plus/latex.dart', 'package:markdown/markdown.dart'},
  'canvas/session': {'dart:ui', 'dart:math', _foundation, _uuid},
  _searchWorker: {'dart:async', 'dart:convert', 'package:squadron/squadron.dart'},
  // Input reacts without drawing, so it uses no Material, rendering or grid.
  for (final path in _input)
    path: {
      'dart:async',
      'dart:ui',
      _foundation,
      'package:flutter/gestures.dart',
      'package:flutter/services.dart',
      'package:flutter/widgets.dart',
      _uuid,
    },
  _clipboardPayload: {'dart:convert'},
  _clipboard: {'dart:async', 'dart:ui', 'package:super_clipboard/super_clipboard.dart'},
  'project': {
    'dart:convert',
    'dart:typed_data',
    'package:archive/archive.dart',
    'package:file_selector/file_selector.dart',
    _foundation,
    'package:flutter/services.dart',
  },
  'library': {'dart:async', 'dart:convert', _foundation, _uuid},
  _webCanvasStore: {'dart:async', 'dart:js_interop', 'package:web/web.dart'},
  _nativeCanvasStore: {'dart:io', _foundation, 'package:sqlite3/sqlite3.dart'},
};
const _values = {'dart:ui', 'dart:math', 'dart:typed_data'};
const _foundation = 'package:flutter/foundation.dart';
const _uuid = 'package:uuid/uuid.dart';

/// Imports that only certain files may use, whatever their folder may import.
final List<({RegExp imports, RegExp files, String why})> _reserved = [
  (
    imports: RegExp(r'^dart:(js|html$)|^package:(web/|http/browser_client\.dart$)|(_web|github_browser)\.dart$'),
    files: RegExp(r'_web\.dart$|^sync/github/github_browser\.dart$|^app/app_platform\.dart$'),
    why: 'is browser code, which only *_web.dart files may import',
  ),
  (
    imports: RegExp(r'^dart:io$|^package:sqlite3/|_native\.dart$'),
    files: RegExp(r'_native\.dart$|^app/app_platform\.dart$'),
    why: 'is native code, which only *_native.dart files may import',
  ),
  (
    imports: RegExp('^package:shared_preferences'),
    files: RegExp(r'^main\.dart$|^app/app\.dart$|^settings/appearance_controller\.dart$'),
    why: 'keeps settings, which belong to AppearanceController. Canvases belong to the library',
  ),
];

// ---------- Test ----------

void main() {
  test('every import follows the boundary tables', () {
    final problems = <String>{};
    final usedKeys = <String>{};

    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = file.path.substring('lib/'.length);
      final source = file.readAsStringSync();
      if (!path.endsWith('.dart')) continue;
      final owner = _owner(path);
      if (!_mayImport.containsKey(owner)) {
        problems.add('$owner is not in the table. Put $path in a folder that is.');
        continue;
      }
      usedKeys.add(owner);

      // A conditional import has one URI per branch.
      final uris = _directive.allMatches(source).expand((a) => _string.allMatches(a[0]!)).map((a) => a[1]!);
      for (final uri in uris) {
        void problem(String why) => problems.add('$path: $uri $why');

        for (final (:imports, :files, :why) in _reserved) {
          if (imports.hasMatch(uri) && !files.hasMatch(path)) problem(why);
        }

        final resolved = Uri.parse('$_package$path').resolve(uri).toString();
        if (!resolved.startsWith(_package)) {
          if (!(_onlyOutside[owner]?.contains(uri) ?? true)) problem('is not an outside library $owner may import');
          continue;
        }
        final target = resolved.substring(_package.length);
        final targetOwner = _owner(target);
        final allowed = _mayImport[owner]!;
        if (targetOwner == owner || allowed.contains(targetOwner)) continue;
        problem('belongs to $targetOwner, which $owner may not import');
      }
    }

    for (final key in _mayImport.keys.toSet().difference(usedKeys)) {
      problems.add('$key is in the table but has no code. Remove it.');
    }
    final named = {..._mayImport.values.expand((a) => a), ..._onlyOutside.keys};
    for (final name in named.difference(_mayImport.keys.toSet())) {
      problems.add('$name is named in a rule but has no entry in the table.');
    }
    final circle = _mayImport.keys.map(_folder).where((a) => _reachable(a).contains(a)).toSet();
    if (circle.isNotEmpty) problems.add('The table lets these folders import each other in a circle: $circle');

    if (problems.isNotEmpty) fail('${problems.join('\n')}\n\n$_advice');
  });
}

const _advice = '''
Move the code to the folder it belongs to, or pass in what it needs. Never loosen the tables to make this pass.
Only the owner loosens them, adds a folder or accepts an exception. If you think one is right, for example because new
code has a responsibility that no folder has, suggest it with the reason and wait for a clear yes.
See "Where code belongs" in AGENTS.md and "Exceptions" in docs/arch/ownership.md.''';

// ---------- Circles ----------

/// The folder of a table entry. Input and its gestures need each other, so they count as one.
String _folder(String name) => switch (name) {
  'canvas/input/gestures' => 'canvas/input',
  _ when name.endsWith('.dart') && name.contains('/') => name.substring(0, name.lastIndexOf('/')),
  _ => name,
};

/// Every folder that [folder] may import, directly or through others.
Set<String> _reachable(String folder) {
  final found = <String>{};
  void follow(String from) {
    for (final MapEntry(:key, :value) in _mayImport.entries) {
      if (_folder(key) != from) continue;
      for (final to in value.map(_folder)) {
        if (to != from && found.add(to)) follow(to);
      }
    }
  }

  follow(folder);
  return found;
}

// ---------- Source files ----------

const _package = 'package:elseplane/';
final _directive = RegExp(r'^\s*(?:import|export|part)\s[^;]+;', multiLine: true);
final _string = RegExp('''['"]([^'"]+)['"]''');

/// The table entry for [path]: its own, or its folder's. Generated files belong to their source.
String _owner(String path) {
  final source = path.replaceFirst(RegExp(r'(\.\w+)?\.g\.dart$'), '.dart');
  if (_mayImport.containsKey(source) || !source.contains('/')) return source;
  return source.substring(0, source.lastIndexOf('/'));
}
