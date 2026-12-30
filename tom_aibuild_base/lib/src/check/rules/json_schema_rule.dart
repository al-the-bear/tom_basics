/// `files.json-schema` (repository): every tracked JSON or YAML file that
/// names a JSON Schema validates against it, by the package's validator
/// ([JsonSchemaValidator]: Draft 7 and 2020-12 with python-jsonschema's
/// semantics, every reference resolved offline).
///
/// **How a file names its schema.** A YAML file by a
/// `# yaml-language-server: $schema=<ref>` line among its leading comments
/// (the line editors validate with); a JSON or YAML file by a top-level
/// `$schema` key. A schema document names its dialect that way, so every
/// JSON Schema is held to its meta-schema.
///
/// **How the schema is found.** `<ref>` names a schema the registry holds —
/// the bundled Draft 7 and 2020-12 meta-schemas, and every `*.json` with an
/// `$id` under a `schemaFolders` entry — or is a path relative to the file
/// (a `file:` URI too). A schema read from disk resolves its own relative
/// references against its folder. Anything else is `.unresolved`: the rule
/// never fetches a schema from the network.
///
/// **What another rule validates** is left to it (`exclude`): the build
/// files (`buildfile.schema`, `buildfile.master-schema`), the quest records
/// (`ai.quest-records`) and the todo files (`ai.shape`); test fixtures, which
/// hold invalid documents on purpose, too.
///
/// YAML is read as YAML 1.2, as the editors that validate with the
/// yaml-language-server line read it: `on` and `no` are strings, a date
/// stays the string it is written as, a key is its text.
///
/// Findings: `.invalid` (one per error, at its instance path; with the line
/// in a YAML file), `.unresolved` (the named schema is nowhere),
/// `.unresolved-reference` (a reference inside the schema does not resolve),
/// `.unsupported-dialect`, `.parse` (the file or its schema cannot be read).
library;

import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../json_schema/json_schema_validator.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;
import 'tracked_files.dart';

final _languageServer = RegExp(r'^#\s*yaml-language-server:\s*\$schema=(\S+)');
final _yamlKey = RegExp(r'^\$schema\s*:', multiLine: true);
final _jsonKey = RegExp(r'"\$schema"\s*:');

bool _isYaml(String path) => path.endsWith('.yaml') || path.endsWith('.yml');

/// The schema reference [text] (a file named [path]) names, or null.
String? namedSchema(String path, String text, Object? data) {
  if (_isYaml(path)) {
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty || line == '---') continue;
      if (!line.startsWith('#')) break;
      final m = _languageServer.firstMatch(line);
      if (m != null) return m.group(1);
    }
  }
  if (data is Map && data[r'$schema'] is String) {
    return data[r'$schema'] as String;
  }
  return null;
}

/// Reads a JSON or YAML document from [text] (a file named [path]).
Object? readDocument(String path, String text) {
  if (!_isYaml(path)) return jsonDecode(text);
  return _plain(loadYamlNode(text, sourceUrl: Uri.file(path)));
}

Object? _plain(YamlNode node) => switch (node) {
  YamlMap() => <String, Object?>{
    for (final e in node.nodes.entries)
      '${(e.key as YamlNode).value}': _plain(e.value),
  },
  YamlList() => [for (final n in node.nodes) _plain(n)],
  _ => node.value,
};

/// The line (1-based) of the value at [path] in the YAML [text], or null.
int? yamlLine(String text, List<Object> path) {
  YamlNode node;
  try {
    node = loadYamlNode(text);
  } on YamlException {
    return null;
  }
  for (final segment in path) {
    if (node is YamlMap) {
      final key = node.nodes.keys.cast<YamlNode?>().firstWhere(
        (k) => '${k?.value}' == '$segment',
        orElse: () => null,
      );
      if (key == null) break;
      node = node.nodes[key]!;
    } else if (node is YamlList && segment is int && segment < node.length) {
      node = node.nodes[segment];
    } else {
      break;
    }
  }
  return node.span.start.line + 1;
}

/// `files.json-schema`.
class JsonSchemaRule extends CheckRule {
  const JsonSchemaRule();

  static const _excludes = [
    // Validated by their own rules.
    '**/buildkit.yaml',
    'buildkit.yaml',
    '**/buildkit_master.yaml',
    'buildkit_master.yaml',
    '**/quest.yaml',
    'quest.yaml',
    '**/*.todo.yaml',
    '*.todo.yaml',
    // Invalid on purpose.
    '**/test/**',
    'test/**',
    '**/tests/**',
    'tests/**',
    '**/fixtures/**',
    'fixtures/**',
    '**/node_modules/**',
  ];

  @override
  String get id => 'files.json-schema';

  @override
  int get version => 1;

  @override
  String get title =>
      'A JSON or YAML file that names a JSON Schema validates against it';

  @override
  String get rationale =>
      'document_schemas.md: a `\$schema` (or the yaml-language-server line) '
      'is a promise the file keeps; offline, with python-jsonschema\'s '
      'verdicts (workspace_rule_catalogue.md OV-SCHEMA-VALIDATE)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target =>
      const RuleTarget(repositoryKinds: {'code', 'workspace', 'ai', 'root'});

  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  static const _levels = {ConfigOrigin.workspace, ConfigOrigin.repository};

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'schemaFolders',
      defaultValue: <String>[],
      description:
          'Folders (relative to the Tom root) whose `*.json` schemas with an '
          '`\$id` join the registry, beside the bundled meta-schemas: what a '
          'file may name by URI.',
      levels: _levels,
    ),
    RuleParameter(
      'exclude',
      defaultValue: _excludes,
      description:
          'Globs (relative to the repository) of files not judged: those '
          'another rule validates (build files, quest records, todo files) '
          'and test fixtures.',
      levels: _levels,
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final dir = s.absolute(context.scope.path);
    final exclude = [
      for (final g in stringList(context.parameters['exclude'], _excludes))
        Glob(g, context: p.posix),
    ];
    final registry = JsonSchemaRegistry.withMetaSchemas(retrieve: _fromDisk);
    for (final f in stringList(context.parameters['schemaFolders'], const [])) {
      registry.addDirectory(p.normalize(p.join(s.tomRoot, f)));
    }
    final judge = _Judge(registry);
    final out = <RuleFinding>[];
    for (final rel in gitTrackedFiles(
      dir,
      pathspecs: const ['*.json', '*.yaml', '*.yml'],
    )) {
      if (exclude.any((g) => g.matches(rel))) continue;
      final abs = p.join(dir, rel);
      final text = readTrackedText(File(abs));
      if (text == null) continue;
      final yaml = _isYaml(rel);
      if (yaml
          ? !text.contains('yaml-language-server') && !_yamlKey.hasMatch(text)
          : !_jsonKey.hasMatch(text)) {
        continue;
      }
      out.addAll(judge.file(abs, scopeRelative(context, rel), text));
    }
    return out;
  }
}

/// Reads a `file:` URI's schema (JSON, or YAML by its extension).
Object? _fromDisk(String uri) {
  final u = Uri.tryParse(uri);
  if (u == null || u.scheme != 'file') return null;
  final path = u.toFilePath();
  final f = File(path);
  if (!f.existsSync()) return null;
  try {
    return readDocument(path, f.readAsStringSync());
  } on FormatException {
    // YamlException is a FormatException too.
    return null;
  }
}

/// The verdicts of one run, with each schema's validator built once.
class _Judge {
  _Judge(this.registry);

  final JsonSchemaRegistry registry;
  final _validators = <String, Object>{};

  List<RuleFinding> file(String abs, String file, String text) {
    final Object? data;
    try {
      data = readDocument(abs, text);
    } on YamlException catch (e) {
      return [_parse(file, 'the file is no YAML: ${e.message}')];
    } on FormatException catch (e) {
      return [_parse(file, 'the file is no JSON: ${e.message}')];
    }
    final ref = namedSchema(abs, text, data);
    if (ref == null) return const [];
    final validator = _validator(abs, ref);
    if (validator is RuleFinding) {
      return [
        RuleFinding(
          validator.code,
          validator.message,
          file: file,
          evidence: ref,
        ),
      ];
    }
    final List<JsonSchemaError> errors;
    try {
      errors = sortedByPath((validator as JsonSchemaValidator).errors(data));
    } on JsonSchemaReferenceError catch (e) {
      return [
        RuleFinding(
          'files.json-schema.unresolved-reference',
          'the schema `$ref` cannot be evaluated: $e',
          file: file,
          evidence: e.ref,
        ),
      ];
    }
    return [
      for (final e in errors)
        RuleFinding(
          'files.json-schema.invalid',
          '${e.path.isEmpty ? '(top level)' : e.location}: ${e.message}',
          file: file,
          line: _isYaml(abs) ? yamlLine(text, e.path) : null,
          evidence: e.location,
        ),
    ];
  }

  RuleFinding _parse(String file, String message) =>
      RuleFinding('files.json-schema.parse', message, file: file);

  /// The validator of [ref] as named in the file [abs], or the finding
  /// that says why there is none (without its file).
  Object _validator(String abs, String ref) {
    final uri = _schemaUri(abs, ref);
    return _validators.putIfAbsent(uri, () {
      try {
        JsonSchemaDialect.named(uri);
      } on UnsupportedError catch (e) {
        return RuleFinding(
          'files.json-schema.unsupported-dialect',
          'names the schema `$ref`: ${e.message}',
        );
      }
      Object? schema;
      if (registry.contains(uri)) {
        schema = registry.lookup(uri, const JsonSchemaScope('')).$1;
      } else {
        schema = _fromDisk(uri);
      }
      if (schema == null) {
        return RuleFinding(
          'files.json-schema.unresolved',
          'names the schema `$ref`, which is neither a file nor a schema of '
              'the registry (bundled meta-schemas, `schemaFolders`)',
        );
      }
      try {
        final local = registry.copy();
        if (!registry.contains(uri)) local.add(schema, uri: uri);
        return JsonSchemaValidator(schema, registry: local, baseUri: uri);
      } on UnsupportedError catch (e) {
        return RuleFinding(
          'files.json-schema.unsupported-dialect',
          'names the schema `$ref`: ${e.message}',
        );
      }
    });
  }

  /// [ref] as a URI: a registry URI as it is, a path against [abs]'s folder.
  String _schemaUri(String abs, String ref) {
    final parsed = Uri.tryParse(ref);
    if (parsed != null && parsed.hasScheme && parsed.scheme.length > 1) {
      return resolveUri('', ref);
    }
    final path = p.normalize(p.join(p.dirname(abs), ref.split('#').first));
    return Uri.file(path).toString();
  }
}
