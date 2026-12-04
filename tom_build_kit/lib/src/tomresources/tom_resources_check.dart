/// The resource check of `buildkit :tom-resources`: the assembled files
/// held to Tom Core's text language and to the code that reads them.
///
/// - **The text language:** every text parses; every function it calls is
///   in Tom Core's registry (`TomTextFunctions`) or one the application
///   declares (`functions:`); a `!{ … }` script needs the application to
///   declare an evaluator (`script-evaluator: true`).
/// - **Parameters:** the code that renders a package's text passes the
///   parameters of the package's reference text (the package's own
///   coverage test holds the two together). A translation or an override
///   that uses a `${name}` the reference text does not use reads a value the
///   code never passes; one that leaves out a parameter shows less than the
///   code passes.
/// - **The text-key catalogues** of `tom_flutter_ui` (`tomWrapperTextKeys`,
///   `tomFormFieldTextKeys`, shipped as data in
///   `lib/resources/tom_flutter_ui_text_keys.json`): where a mounted
///   package's code builds a Tom widget with a literal `tomId`, the element
///   holds every key the widget requires, and no text the widget does not
///   read.
///
/// Missing `@ref:` targets and cycles are found by the structural resolver
/// while the files are assembled.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_core_kernel/tom_core_kernel.dart'
    show TomTextFunctions, TomTextTemplate, TomTextTemplateException;

import 'tom_resources.dart';

/// How bad a finding is: an error stops the assembly, a warning is shown.
enum ResourceFindingLevel { error, warning }

/// One thing the check found.
class ResourceFinding {
  const ResourceFinding(this.level, this.kind, this.message);

  /// Whether it stops the assembly.
  final ResourceFindingLevel level;

  /// What kind of finding: `malformed_text`, `unknown_function`,
  /// `script_without_evaluator`, `named_hierarchy`, `parameter_not_passed`,
  /// `parameter_unused`, `raw_mismatch`, `deferred_without_fallback`,
  /// `required_key_missing`, `key_not_read`.
  final String kind;

  /// The finding in words, naming the language, the path and the package.
  final String message;

  /// Whether it is an error.
  bool get isError => level == ResourceFindingLevel.error;

  @override
  String toString() => '${level.name}: $kind: $message';
}

/// The path of the text-key catalogues inside `tom_flutter_ui`.
const String textKeysFile = 'lib/resources/tom_flutter_ui_text_keys.json';

/// Checks the assembled texts.
///
/// [byLanguage] are the files as shipped (overrides included); [contract]
/// is the reference language assembled from the packages alone, whose
/// texts the code passes its parameters to. [packageRoots] finds the
/// mounted packages' code and `tom_flutter_ui`'s catalogues.
List<ResourceFinding> checkTomResources(
  TomResourcesConfig config, {
  required Map<String, Map<String, Object?>> byLanguage,
  required Map<String, Object?> contract,
  required Map<String, String> packageRoots,
}) {
  final findings = <ResourceFinding>[];
  final known = {...TomTextFunctions.names, ...config.functions};
  final contractTexts = _texts(contract);
  for (final entry in byLanguage.entries) {
    final language = entry.key;
    for (final text in _texts(entry.value).entries) {
      final path = text.key;
      final TomTextTemplate template;
      try {
        template = TomTextTemplate.parse(text.value);
      } on TomTextTemplateException catch (e) {
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.error,
            'malformed_text',
            '$language "$path": ${e.detail}',
          ),
        );
        continue;
      }
      for (final name in template.functionNames.difference(known)) {
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.error,
            'unknown_function',
            '$language "$path" calls "$name", which neither Tom Core nor the '
                'application (functions:) registers',
          ),
        );
      }
      if (template.usesScripts && !config.scriptEvaluator) {
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.error,
            'script_without_evaluator',
            '$language "$path" holds a !{ } script, and the application '
                'declares no evaluator (script-evaluator: true)',
          ),
        );
      }
      final deferred = TomTextTemplate.isReference(text.value);
      if (deferred &&
          TomTextTemplate.hasMarkers(
            _lastAlternative(
              text.value.substring(TomTextTemplate.referencePrefix.length),
            ),
          )) {
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.warning,
            'deferred_without_fallback',
            '$language "$path" is a deferred reference whose last '
                'alternative is built from markers: a read whose values name '
                'no text answers nothing (add a literal last alternative)',
          ),
        );
      }
      for (final stem in template.hierarchyNames) {
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.warning,
            'named_hierarchy',
            '$language "$path" imports from the named hierarchy "$stem", '
                'which an assembled file does not hold: the application must '
                'read it from a source at run time',
          ),
        );
      }
      final reference = contractTexts[path];
      if (reference == null) continue;
      final raw = TomTextTemplate.isRawText(text.value);
      if (raw != TomTextTemplate.isRawText(reference)) {
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.warning,
            'raw_mismatch',
            raw
                ? '$language "$path" is a raw text (@raw:), and the '
                      '${config.referenceLanguage} text of '
                      '${_ownerOf(config, path)} is not: one of them is '
                      'rendered and the other shown as written'
                : '$language "$path" is not a raw text, and the '
                      '${config.referenceLanguage} text of '
                      '${_ownerOf(config, path)} is (@raw:): one of them is '
                      'rendered and the other shown as written',
          ),
        );
        continue;
      }
      // Why: a raw text is never rendered, so it passes no parameter.
      if (raw) continue;
      final Set<String> expected;
      try {
        expected = TomTextTemplate.parse(reference).parameterNames;
      } on TomTextTemplateException {
        // Why: the reference text's own fault is reported with the
        // reference language above.
        continue;
      }
      final owner = _ownerOf(config, path);
      for (final name in template.parameterNames.difference(expected)) {
        // Why: a deferred reference's marker only chooses a text; one the
        // code never passes leaves that alternative out, which is a warning
        // rather than a text showing a marker.
        findings.add(
          ResourceFinding(
            deferred
                ? ResourceFindingLevel.warning
                : ResourceFindingLevel.error,
            'parameter_not_passed',
            '$language "$path" uses \${$name}, which the code never passes: '
                'the ${config.referenceLanguage} text of $owner does not use it',
          ),
        );
      }
      // Why: the texts a deferred reference reads carry the parameters.
      if (deferred) continue;
      for (final name in expected.difference(template.parameterNames)) {
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.warning,
            'parameter_unused',
            '$language "$path" leaves out \${$name}, which the code passes '
                '(the ${config.referenceLanguage} text of $owner uses it)',
          ),
        );
      }
    }
  }
  findings.addAll(
    _checkCatalogues(
      config,
      byLanguage: byLanguage,
      packageRoots: packageRoots,
    ),
  );
  return findings;
}

/// The last of a reference body's alternatives (split at the commas
/// outside markers).
String _lastAlternative(String body) {
  var depth = 0;
  var from = 0;
  for (var i = 0; i < body.length; i++) {
    final c = body[i];
    if (c == '{') depth++;
    if (c == '}') depth--;
    if (c == ',' && depth == 0) from = i + 1;
  }
  return body.substring(from).trim();
}

/// Every text of [tree] by its dotted path.
Map<String, String> _texts(Map<String, Object?> tree, [String path = '']) {
  final out = <String, String>{};
  for (final entry in tree.entries) {
    final at = path.isEmpty ? entry.key : '$path.${entry.key}';
    final value = entry.value;
    if (value is String) {
      out[at] = value;
    } else if (value is Map<String, Object?>) {
      out.addAll(_texts(value, at));
    }
  }
  return out;
}

/// The mount whose scope holds [path] (the longest), as words.
String _ownerOf(TomResourcesConfig config, String path) {
  ResourceMount? best;
  for (final mount in config.mounts) {
    if (path == mount.scope || path.startsWith('${mount.scope}.')) {
      if (best == null || mount.scope.length > best.scope.length) best = mount;
    }
  }
  return best == null ? 'no mounted package' : best.package;
}

// --- the text-key catalogues ---------------------------------------------

/// One key a Tom widget reads: its suffix and whether it is required.
class _Key {
  const _Key(this.suffix, this.kind, this.required);
  final String suffix;
  final String kind;
  final bool required;
}

/// A Tom widget built in a package's code with a literal `tomId`.
class WidgetUse {
  const WidgetUse(this.widget, this.tomId, this.file, this.line);

  /// The widget class (`TomTextField`).
  final String widget;

  /// The literal `tomId` (`nameField`, `rename.nameField`).
  final String tomId;

  /// Where: the file and the line.
  final String file;
  final int line;

  @override
  String toString() => '$widget(tomId: $tomId) at $file:$line';
}

/// The text keys of `tom_flutter_ui`'s widgets, read from its data file.
class _Catalogues {
  _Catalogues(this.byWidget, this.bySuffix);

  /// The keys each widget class reads, by class.
  final Map<String, List<_Key>> byWidget;

  /// Per widget class, the keys it reads instead when its element is of a
  /// kind named by a suffix (`SearchField`): `wrappersBySuffix`.
  final Map<String, Map<String, List<_Key>>> bySuffix;

  /// The keys a [widget] built with [tomId] reads: the variant whose suffix
  /// ends the last segment of [tomId], else the widget's own list.
  List<_Key> keysFor(String widget, String tomId) {
    final element = tomId.split('.').last;
    for (final MapEntry(key: suffix, value: keys)
        in (bySuffix[widget] ?? const <String, List<_Key>>{}).entries) {
      if (element.endsWith(suffix)) return keys;
    }
    return byWidget[widget]!;
  }
}

List<_Key> _readKeys(Object? keys) => [
  for (final key in keys as List)
    _Key(
      '${(key as Map)['suffix']}',
      '${key['kind']}',
      key['presence'] == 'required',
    ),
];

/// The catalogues in `tom_flutter_ui`'s data file under [root], or null when
/// there is no such file.
_Catalogues? _readCatalogues(String root) {
  final file = File(p.join(root, textKeysFile));
  if (!file.existsSync()) return null;
  final Object? json;
  try {
    json = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    throw TomResourcesException('${file.path} is not JSON: ${e.message}');
  }
  final byWidget = <String, List<_Key>>{};
  for (final group in const ['wrappers', 'formFields']) {
    final classes = (json as Map)[group];
    if (classes is! Map) continue;
    for (final entry in classes.entries) {
      byWidget['${entry.key}'] = _readKeys(entry.value);
    }
  }
  final bySuffix = <String, Map<String, List<_Key>>>{};
  final variants = (json as Map)['wrappersBySuffix'];
  if (variants is Map) {
    for (final widget in variants.entries) {
      bySuffix['${widget.key}'] = {
        for (final variant in (widget.value as Map).entries)
          '${variant.key}': _readKeys(variant.value),
      };
    }
  }
  return _Catalogues(byWidget, bySuffix);
}

List<ResourceFinding> _checkCatalogues(
  TomResourcesConfig config, {
  required Map<String, Map<String, Object?>> byLanguage,
  required Map<String, String> packageRoots,
}) {
  final uiRoot = packageRoots['tom_flutter_ui'];
  if (uiRoot == null) return const [];
  final catalogues = _readCatalogues(uiRoot);
  if (catalogues == null) return const [];
  final findings = <ResourceFinding>[];
  final reference = byLanguage[config.referenceLanguage]!;
  final scanned = <String, List<WidgetUse>>{};
  for (final mount in config.mounts) {
    final root = packageRoots[mount.package];
    if (root == null) continue;
    final uses = scanned[mount.package] ??= findWidgetUses(
      p.join(root, 'lib'),
      catalogues.byWidget.keys.toSet(),
    );
    final scope = _at(reference, mount.scope);
    if (scope is! Map<String, Object?>) continue;
    // Every widget at an element path: the keys one of them reads are read,
    // so a key is unread only when no widget there reads it (a menu item and
    // the text inside it share an id, and only the text reads `label`).
    final usesAt = <String, List<WidgetUse>>{};
    for (final use in uses) {
      final keys = catalogues.keysFor(use.widget, use.tomId);
      for (final path in _elementPaths(scope, use.tomId, mount.scope)) {
        (usesAt[path] ??= []).add(use);
        for (final language in byLanguage.entries) {
          final element = _at(language.value, path);
          if (element is! Map<String, Object?>) continue;
          for (final key in keys.where((k) => k.required)) {
            if (_at(element, key.suffix) == null) {
              findings.add(
                ResourceFinding(
                  ResourceFindingLevel.error,
                  'required_key_missing',
                  '${language.key} "$path" lacks "${key.suffix}", which '
                      '${use.widget} requires ($use)',
                ),
              );
            }
          }
        }
      }
    }
    for (final MapEntry(key: path, value: pathUses) in usesAt.entries) {
      final read = {
        for (final use in pathUses)
          for (final key in catalogues.keysFor(use.widget, use.tomId))
            key.suffix,
      };
      final widgets = {for (final use in pathUses) use.widget}.join(', ');
      final element = _at(reference, path) as Map<String, Object?>;
      for (final entry in element.entries) {
        if (entry.value is! String || read.contains(entry.key)) continue;
        findings.add(
          ResourceFinding(
            ResourceFindingLevel.warning,
            'key_not_read',
            '"$path.${entry.key}": no widget there reads it '
                '($widgets; ${pathUses.first})',
          ),
        );
      }
    }
  }
  return findings;
}

/// The value at the dotted [path] of [tree], or null.
Object? _at(Map<String, Object?> tree, String path) {
  Object? node = tree;
  for (final segment in path.split('.')) {
    if (node is! Map<String, Object?>) return null;
    node = node[segment];
  }
  return node;
}

/// The paths below [scopePath] whose last segments are [tomId]'s and whose
/// value is a map: where the element of a widget built with that `tomId`
/// is, whatever scopes the code put around it.
List<String> _elementPaths(
  Map<String, Object?> scope,
  String tomId,
  String scopePath,
) {
  final out = <String>[];
  void walk(Map<String, Object?> node, String path) {
    for (final entry in node.entries) {
      final value = entry.value;
      if (value is! Map<String, Object?>) continue;
      final at = '$path.${entry.key}';
      if (at.endsWith('.$tomId')) out.add(at);
      walk(value, at);
    }
  }

  walk(scope, scopePath);
  return out;
}

// --- reading the code ------------------------------------------------------

/// The Tom widgets of [widgets] built with a literal `tomId` in the Dart
/// files under [libDir], read lexically: a `tomId:` argument counts only
/// at the call's own level, not inside a nested widget, and only as one
/// string literal without interpolation.
List<WidgetUse> findWidgetUses(String libDir, Set<String> widgets) {
  final dir = Directory(libDir);
  if (!dir.existsSync()) return const [];
  final uses = <WidgetUse>[];
  final files =
      dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    uses.addAll(
      widgetUsesIn(file.readAsStringSync(), widgets, file: file.path),
    );
  }
  return uses;
}

final RegExp _construction = RegExp(
  r'(?<![\w.$])(Tom[A-Z][A-Za-z0-9_]*)\s*'
  r'(?:<[^<>()]*(?:<[^<>()]*>[^<>()]*)*>)?\s*'
  r'(?:\.[a-z][A-Za-z0-9_]*)?\s*\(',
);
final RegExp _tomIdArgument = RegExp(r'\btomId\s*:\s*$');

/// The uses of [widgets] in one Dart [source] (see [findWidgetUses]).
List<WidgetUse> widgetUsesIn(
  String source,
  Set<String> widgets, {
  String file = '',
}) {
  final masked = _Masked(source);
  final uses = <WidgetUse>[];
  for (final match in _construction.allMatches(masked.text)) {
    final widget = match.group(1)!;
    if (!widgets.contains(widget)) continue;
    // The argument list: from the `(` to its closing one, counting every
    // bracket; a `tomId:` directly at depth 1 belongs to this call.
    var depth = 0;
    for (var i = match.end - 1; i < masked.text.length; i++) {
      final c = masked.text[i];
      if (c == '(' || c == '[' || c == '{') {
        depth++;
      } else if (c == ')' || c == ']' || c == '}') {
        depth--;
        if (depth == 0) break;
      } else if (depth == 1 && masked.literalAt.containsKey(i)) {
        final before = masked.text.substring((i - 40).clamp(0, i), i);
        if (_tomIdArgument.hasMatch(before)) {
          final literal = masked.literalAt[i];
          if (literal != null) {
            uses.add(
              WidgetUse(widget, literal, file, masked.lineOf(match.start)),
            );
          }
        }
      }
    }
  }
  return uses;
}

/// A Dart source with its comments and string contents blanked out, so
/// brackets and names can be read without being misled by them.
class _Masked {
  _Masked(String source) {
    final out = StringBuffer();
    var i = 0;
    while (i < source.length) {
      final c = source[i];
      if (source.startsWith('//', i)) {
        final end = source.indexOf('\n', i);
        final stop = end < 0 ? source.length : end;
        out.write(' ' * (stop - i));
        i = stop;
        continue;
      }
      if (source.startsWith('/*', i)) {
        final end = source.indexOf('*/', i + 2);
        final stop = end < 0 ? source.length : end + 2;
        out.write(source.substring(i, stop).replaceAll(RegExp(r'[^\n]'), ' '));
        i = stop;
        continue;
      }
      final raw =
          (c == 'r' || c == 'R') &&
          i + 1 < source.length &&
          (source[i + 1] == "'" || source[i + 1] == '"') &&
          (i == 0 || !RegExp(r'[\w$]').hasMatch(source[i - 1]));
      final start = raw ? i + 1 : i;
      if (start < source.length &&
          (source[start] == "'" || source[start] == '"')) {
        final quote = source[start];
        final triple = source.startsWith(quote * 3, start);
        final delimiter = triple ? quote * 3 : quote;
        var j = start + delimiter.length;
        final content = StringBuffer();
        var interpolated = false;
        while (j < source.length && !source.startsWith(delimiter, j)) {
          if (!raw && source[j] == r'\' && j + 1 < source.length) {
            content.write(source.substring(j, j + 2));
            j += 2;
            continue;
          }
          if (!raw && source[j] == r'$') interpolated = true;
          if (!triple && source[j] == '\n') break;
          content.write(source[j]);
          j++;
        }
        final stop = (j + delimiter.length).clamp(0, source.length);
        literalAt[out.length] = interpolated ? null : content.toString();
        // Same length, line breaks kept: a quote at each end, blanks between.
        final blank = source
            .substring(i + 1, stop - 1)
            .replaceAll(RegExp(r'[^\n]'), ' ');
        out.write('"$blank"');
        i = stop;
        continue;
      }
      out.write(c);
      i++;
    }
    text = out.toString();
  }

  /// The source with comments and string contents blanked out.
  late final String text;

  /// The string literals by their offset in [text]: the content, or null
  /// for one with interpolation.
  final Map<int, String?> literalAt = {};

  int lineOf(int offset) =>
      '\n'.allMatches(text.substring(0, offset)).length + 1;
}
