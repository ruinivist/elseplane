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
// It edits without drawing, unlike the rest of its folder.
const _clipboard = 'canvas/view/canvas_clipboard.dart';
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

// ---------- Tables ----------

/// What each folder may import from lib/, besides itself. `*` is everything.
/// List every folder that holds code. A file with its own entry doesn't count as part of its folder.
final Map<String, Set<String>> _mayImport = {
  'theme': {},
  'ui/common': {'theme'},
  'ui/previews': _ui,
  'attachments/attachment_reference.dart': {},
  'attachments': {'attachments/attachment_reference.dart'},
  'canvas/document': {'attachments/attachment_reference.dart'},
  _attachmentReferences: {'attachments/attachment_reference.dart', 'canvas/document'},
  'canvas/geometry': {'canvas/document'},
  'canvas/session': {..._document, 'canvas/geometry'},
  'canvas/search': _editing,
  for (final path in _input) path: {..._editing, ..._input},
  'canvas/widgets': {..._editing, ..._input, ..._ui},
  'canvas/elements': _editing,
  'canvas/elements/markdown': _shared,
  // Element types never import each other.
  for (final path in _elementTypes) path: _shared,
  'canvas/elements/previews': {..._shared, ..._elementTypes, 'ui/previews'},
  _clipboard: {..._editing, 'attachments'},
  'canvas/view': {..._shared, ..._elementTypes, 'canvas/search', _clipboard},
  'project': {'attachments', ..._document},
  'library': _library,
  'library/widgets': {..._library, ..._ui},
  'library/previews': {..._library, 'library/widgets', ..._ui, 'ui/previews'},
  'github': {..._library, ..._ui},
  'publishing': {..._library, ..._ui},
  'settings': {'canvas/document', ..._ui},
  'app': {'*'},
  'main.dart': {'*'},
};

/// Imports the table forbids but the code still needs: (file or folder, what it imports): reason.
const Map<(String, String), String> _exceptions = {
  ('canvas/elements/markdown', _clipboard): 'Markdown fields read pasted pictures with it.',
  ('canvas/elements/media', _clipboard): 'Media reads picked and pasted files with it.',
  ('project/canvas_transfer.dart', 'library/canvas_library.dart'): 'It encodes files from a whole library.',
};

/// The only outside libraries these may import.
const Map<String, Set<String>> _onlyOutside = {
  'canvas/document': {..._values, 'package:json_annotation/json_annotation.dart'},
  'canvas/geometry': {..._values, 'package:perfect_freehand/perfect_freehand.dart'},
  _attachmentReferences: {'package:flutter_markdown_plus/latex.dart', 'package:markdown/markdown.dart'},
  'canvas/session': {'dart:ui', 'dart:math', 'package:flutter/foundation.dart', 'package:uuid/uuid.dart'},
};
const _values = {'dart:ui', 'dart:math', 'dart:typed_data'};

/// These react to input without drawing, so they use no Material, rendering or grid, and no `part` files.
const Set<String> _noPresentation = {'canvas/session', ..._input, _clipboard};
final _presentation = RegExp(r'^package:(material_ui/|infinite_lazy_grid/|flutter/(material|rendering)\.dart)');

final _browser = RegExp(r'^dart:(js|html$)|^package:(web/|http/browser_client\.dart$)|(_web|github_browser)\.dart$');
final _mayUseBrowser = RegExp(r'_web\.dart$|^github/github_browser\.dart$|^app/app_platform\.dart$');
final _native = RegExp(r'^dart:io$|^package:sqlite3/|_native\.dart$');
final _mayUseNative = RegExp(r'_native\.dart$|^app/app_platform\.dart$');

// ---------- Test ----------

void main() {
  test('every import follows the boundary tables', () {
    final problems = <String>{};
    final usedKeys = <String>{};
    final usedExceptions = <(String, String)>{};

    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = file.path.substring('lib/'.length);
      final source = file.readAsStringSync();
      if (!path.endsWith('.dart') || path.endsWith('.g.dart') || _partOf.hasMatch(source)) continue;
      final owner = _owner(path);
      if (!_mayImport.containsKey(owner)) {
        problems.add('$owner is not in the table. Add it with the folders it may import.');
        continue;
      }
      usedKeys.add(owner);
      if (_noPresentation.contains(owner) && _hasPart.hasMatch(source)) {
        problems.add('$path has a part file, which $owner may not.');
      }

      // A conditional import has one URI per branch.
      final uris = _directive.allMatches(source).expand((a) => _string.allMatches(a[0]!)).map((a) => a[1]!);
      for (final uri in uris) {
        void problem(String why) => problems.add('$path: $uri $why');

        if (_browser.hasMatch(uri) && !_mayUseBrowser.hasMatch(path)) {
          problem('is browser code, which only *_web.dart files may import');
        }
        if (_native.hasMatch(uri) && !_mayUseNative.hasMatch(path)) {
          problem('is native code, which only *_native.dart files may import');
        }

        final resolved = Uri.parse('$_package$path').resolve(uri).toString();
        if (!resolved.startsWith(_package)) {
          if (!(_onlyOutside[owner]?.contains(uri) ?? true)) problem('is not an outside library $owner may import');
          if (_noPresentation.contains(owner) && _presentation.hasMatch(uri)) {
            problem('is presentation, which $owner may not import');
          }
          continue;
        }
        final target = resolved.substring(_package.length);
        final targetOwner = _owner(target);
        final allowed = _mayImport[owner]!;
        if (targetOwner == owner || allowed.contains(targetOwner) || allowed.contains('*')) continue;
        final exception = _exceptions.keys.where((a) => _covers(a.$1, path) && _covers(a.$2, target)).firstOrNull;
        if (exception == null) {
          problem('belongs to $targetOwner, which $owner may not import');
        } else {
          usedExceptions.add(exception);
        }
      }
    }

    for (final key in _mayImport.keys.toSet().difference(usedKeys)) {
      problems.add('$key is in the table but has no code. Remove it.');
    }
    final named = {..._mayImport.values.expand((a) => a), ..._onlyOutside.keys, ..._noPresentation};
    for (final name in named.difference({..._mayImport.keys, '*'})) {
      problems.add('$name is named in a rule but has no entry in the table.');
    }
    for (final (from, to) in _exceptions.keys.toSet().difference(usedExceptions)) {
      problems.add('The exception $from -> $to is no longer needed. Remove it.');
    }
    if (problems.isNotEmpty) fail(problems.join('\n'));
  });

  test('the platform export picks native or web code at compile time', () {
    expect(
      File('lib/app/app_platform.dart').readAsStringSync().trim(),
      "export 'app_platform_native.dart' if (dart.library.js_interop) 'app_platform_web.dart';",
    );
  });
}

// ---------- Source files ----------

const _package = 'package:elseplane/';
final _partOf = RegExp(r'^part of\s', multiLine: true);
final _hasPart = RegExp(r'^part\s', multiLine: true);
final _directive = RegExp(r'^\s*(?:import|export|part)\s[^;]+;', multiLine: true);
final _string = RegExp('''['"]([^'"]+)['"]''');

/// The table entry for [path]: its own, or its folder's. Generated files belong to their source.
String _owner(String path) {
  final source = path.replaceFirst(RegExp(r'(\.\w+)?\.g\.dart$'), '.dart');
  if (_mayImport.containsKey(source) || !source.contains('/')) return source;
  return source.substring(0, source.lastIndexOf('/'));
}

bool _covers(String rule, String path) => path == rule || path.startsWith('$rule/');
