/// The build-file rules: every `buildkit.yaml` (`buildfile.schema`, project)
/// and every `buildkit_master.yaml` (`buildfile.master-schema`, workspace)
/// validates against its schema — the Dart declarations the JSON schemas
/// under the root's `.tom/json-schema/buildkit/` are written from — and names
/// that schema on its first line, `# yaml-language-server: $schema=<relative
/// path>` (editors validate with it). Ported from the agent container's
/// `_bin/check_buildkit_schemas.py`; a file that tests invalid input on
/// purpose is a `checks:` exception with its reason.
library;

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../config/schema_files.dart' show buildkitSchemaFolder;
import '../../config/schema_node.dart';
import '../../config/schema_validator.dart';
import '../../config/schemas/buildkit_master_schema.dart';
import '../../config/schemas/buildkit_schema.dart';
import '../../config/typed_config.dart' show ConfigOrigin;
import '../rule.dart';
import '../snapshot.dart';

/// The first line [file] (relative to the Tom root) carries for [schema].
String schemaLine(String file, SchemaDocument schema) {
  final target = '.tom/$buildkitSchemaFolder/${schema.fileName}';
  return '# yaml-language-server: \$schema='
      '${p.posix.relative(target, from: p.posix.dirname(file))}';
}

/// The findings of one build [file] (relative to the Tom root) against
/// [schema], under rule [ruleId].
List<RuleFinding> buildFileFindings(
  ScopeSnapshot s,
  String file,
  SchemaDocument schema,
  String ruleId,
) {
  final text = s.text(file);
  if (text == null) return const [];
  final out = <RuleFinding>[];
  final expected = schemaLine(file, schema);
  final first = text.split('\n').first.trimRight();
  if (first != expected) {
    out.add(
      RuleFinding(
        '$ruleId.schema-line',
        'the first line is not `$expected`',
        file: file,
        line: 1,
        evidence: first,
      ),
    );
  }
  final Object? doc;
  try {
    doc = loadYaml(text);
  } on YamlException catch (e) {
    return [
      ...out,
      RuleFinding(
        '$ruleId.parse',
        'the file is no YAML: ${e.message}',
        file: file,
        line: e.span?.start.line == null ? null : e.span!.start.line + 1,
      ),
    ];
  }
  for (final v in validateSchema(schema, doc ?? const <String, Object?>{})) {
    out.add(
      RuleFinding(
        '$ruleId.invalid',
        '${v.pointer.isEmpty ? '(top level)' : v.pointer}: ${v.message}',
        file: file,
        evidence: v.pointer,
      ),
    );
  }
  return out;
}

/// `buildfile.schema`.
class BuildFileSchemaRule extends CheckRule {
  const BuildFileSchemaRule();

  @override
  String get id => 'buildfile.schema';

  @override
  int get version => 2;

  @override
  String get title =>
      'The project\'s buildkit.yaml validates against its schema and names it';

  @override
  String get rationale =>
      'build_file_schemas.md (tom_build_base): the build files and the '
      'schemas written from the Dart declarations do not drift apart; '
      '_bin/check_buildkit_schemas.py';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['buildkit.yaml', '**/buildkit.yaml']);

  /// The schema is part of the rule.
  @override
  String get fingerprint => '${buildkitSchema.toJson()}'.hashCode.toString();

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'exclude',
      defaultValue: defaultNestedBuildFileExcludes,
      description:
          'Globs (relative to the project) of nested build files not judged '
          '(a fixture that is wrong on purpose); by default none.',
    ),
  ];

  /// The project's own `buildkit.yaml`, and those of the projects nested in
  /// its folder (an `example/`, a sub-package): the project traversal never
  /// visits a project inside another, so this item is the only one that
  /// sees them (build_tom projectids).
  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final excludes = [
      for (final g
          in (context.parameters['exclude'] as List?) ??
              defaultNestedBuildFileExcludes)
        Glob('$g', context: p.posix),
    ];
    return [
      ...buildFileFindings(s, '${prefix}buildkit.yaml', buildkitSchema, id),
      for (final file in s.glob('**/buildkit.yaml'))
        if (file != '${prefix}buildkit.yaml' &&
            !excludes.any((g) => g.matches(file.substring(prefix.length))))
          ...buildFileFindings(s, file, buildkitSchema, id),
    ];
  }
}

/// The nested build files `buildfile.schema` leaves out by default: none.
/// Every tracked `buildkit.yaml` is judged, those of examples and test
/// fixtures too (the user's decision, build_tom binparity1: the files must
/// still be correct); a fixture that is wrong on purpose is named in the
/// rule's `exclude` parameter, or excepted with its reason.
const defaultNestedBuildFileExcludes = <String>[];

/// `buildfile.master-schema`.
class BuildMasterSchemaRule extends CheckRule {
  const BuildMasterSchemaRule();

  @override
  String get id => 'buildfile.master-schema';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every buildkit_master.yaml validates against its schema and names it';

  @override
  String get rationale =>
      'build_file_schemas.md (tom_build_base); _bin/check_buildkit_schemas.py';

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['buildkit_master.yaml', '**/buildkit_master.yaml'],
  );

  @override
  String get fingerprint =>
      '${buildkitMasterSchema.toJson()}'.hashCode.toString();

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'exclude',
      defaultValue: <String>[],
      description:
          'Globs (relative to the workspace folder) of master files not '
          'judged.',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final excludes = [
      for (final g in (context.parameters['exclude'] as List?) ?? const [])
        Glob('$g', context: p.posix),
    ];
    return [
      for (final file in {
        ...s.glob('buildkit_master.yaml'),
        ...s.glob('**/buildkit_master.yaml'),
      })
        if (!excludes.any((g) => g.matches(file.substring(prefix.length))))
          ...buildFileFindings(s, file, buildkitMasterSchema, id),
    ];
  }
}
