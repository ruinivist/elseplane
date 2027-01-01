// Holds the one table of which folder in lib/ may import which.
// Runs on the VM because it reads source directives on disk.

@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ---------- Groups ----------

const _ui = {'theme', 'ui/common'};
const _document = {'canvas/document', 'canvas/attachment_references.dart'};
const _session = {
  'canvas/editor/editor_session.dart',
  'canvas/editor/editor_history.dart',
  'canvas/editor/element_cloning.dart',
  'canvas/editor/code_fence.dart',
};
const _search = {'canvas/editor/canvas_search_client.dart', 'canvas/editor/canvas_search_service.dart'};
const _input = {
  'canvas/editor/canvas_input.dart',
  'canvas/editor/canvas_input_viewport.dart',
  'canvas/editor/canvas_shortcuts.dart',
  'canvas/editor/gestures',
};
const _widgets = {'canvas/editor/canvas_actions.dart', 'canvas/editor/canvas_colors.dart', 'canvas/editor/widgets'};
const _resources = 'canvas/editor/element_resources.dart';
const _elementTypes = {
  'canvas/editor/elements/arrow',
  'canvas/editor/elements/code',
  'canvas/editor/elements/frame',
  'canvas/editor/elements/media',
  'canvas/editor/elements/pen',
  'canvas/editor/elements/shape',
  'canvas/editor/elements/text',
};
const Set<String> _editing = {..._document, 'canvas/geometry', ..._session};
const _mediaSource = 'canvas/editor/media_source.dart';
const _clipboard = 'canvas/editor/canvas_clipboard.dart';
// What element types and the view both build on.
const Set<String> _shared = {..._editing, ..._input, ..._widgets, _resources, _mediaSource, 'attachments', ..._ui};
const Set<String> _library = {'library', 'library/transfer', 'attachments', ..._document};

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
  'canvas/attachment_references.dart': {'attachments/attachment_reference.dart', 'canvas/document'},
  'canvas/geometry': {'canvas/document'},
  'canvas/editor/editor_history.dart': {'canvas/document', 'canvas/geometry'},
  'canvas/editor/editor_session.dart': {'canvas/document', 'canvas/geometry', 'canvas/editor/editor_history.dart'},
  'canvas/editor/element_cloning.dart': _editing,
  'canvas/editor/code_fence.dart': _editing,
  _mediaSource: {'attachments'},
  for (final path in _search) path: {..._editing, ..._search},
  for (final path in _input) path: {..._editing, ..._input},
  for (final path in _widgets) path: {..._editing, ..._input, ..._widgets, ..._ui},
  _resources: _editing,
  // Element types never import each other.
  for (final path in _elementTypes) path: _shared,
  _clipboard: {..._editing, _mediaSource, 'attachments'},
  'canvas/editor': {..._shared, ..._elementTypes, ..._search, _clipboard},
  'canvas/editor/previews': {..._shared, ..._elementTypes, 'ui/previews'},
  'library/transfer': {'attachments', ..._document},
  'library/debug': {'library/transfer'},
  'library': {..._library, 'library/debug'},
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
  ('canvas/editor/canvas_page.dart', 'library/widgets/canvas_title.dart'): 'The page shows the canvas title.',
  ('canvas/editor/canvas_page.dart', 'settings/settings_dialog.dart'): 'The page opens Settings.',
  ('canvas/editor/widgets/canvas_chrome.dart', 'library/widgets/canvas_title.dart'): 'It sizes the bar to the title.',
  ('canvas/editor/widgets/canvas_find_dialog.dart', 'canvas/editor/canvas_search_client.dart'): 'It lists the matches.',
  ('canvas/editor/elements/code', _clipboard): 'Code fields share the paste code.',
  ('canvas/editor/elements/media', _clipboard): 'Media reads picked and pasted files with it.',
  ('canvas/editor/elements/text', _clipboard): 'Text fields share the paste code.',
  ('canvas/editor/elements/text', 'canvas/editor/elements/code/code_language.dart'): 'Code in Text is highlighted too.',
  ('canvas/editor/elements/shape', 'canvas/editor/elements/text'): 'Shape labels use the Markdown field and preview.',
  ('library/transfer/canvas_transfer.dart', 'library/canvas_library.dart'): 'It encodes files from a whole library.',
  ('ui/previews/notification_preview.dart', 'library/widgets/canvas_title.dart'): 'It shows a card below the title.',
};

/// The only outside libraries these may import.
const Map<String, Set<String>> _onlyOutside = {
  'canvas/document': {..._values, 'package:json_annotation/json_annotation.dart'},
  'canvas/geometry': {..._values, 'package:perfect_freehand/perfect_freehand.dart'},
  'canvas/attachment_references.dart': {'package:flutter_markdown_plus/latex.dart', 'package:markdown/markdown.dart'},
  'canvas/editor/editor_session.dart': _notifier,
  'canvas/editor/editor_history.dart': _notifier,
};
const _values = {'dart:ui', 'dart:math', 'dart:typed_data'};
const _notifier = {'dart:ui', 'dart:math', 'package:flutter/foundation.dart'};

/// These react to input without drawing, so they use no Material, rendering or grid, and no `part` files.
const Set<String> _noPresentation = {..._input, 'canvas/editor/element_cloning.dart', _mediaSource, _clipboard};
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
