/// `config.schemas-fresh`: the committed JSON schemas of the build files are
/// what their Dart declarations render (DP-part-model-4).
library;

import 'package:crypto/crypto.dart';
import 'dart:convert';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';

/// The schema files below the Tom root the rule compares.
List<String> schemaFilePaths() => [
  for (final d in buildkitSchemaDocuments)
    '.tom/$buildkitSchemaFolder/${d.fileName}',
];

/// The JSON schemas of the build files and of the model's JSON under the
/// Tom root's
/// `.tom/json-schema/buildkit/` hold exactly what `buildkit :config-schemas`
/// writes from the declarations of tom_aibuild_base.
class SchemasFreshRule extends CheckRule {
  const SchemasFreshRule();

  @override
  String get id => 'config.schemas-fresh';

  @override
  int get version => 2;

  @override
  String get title =>
      'The build files\' and the model\'s JSON schemas are current';

  @override
  String get rationale =>
      'build_file_schemas.md (tom_build_base): the schemas are written from '
      'the Dart declarations; never edited by hand';

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  @override
  RuleInputs get inputs => RuleInputs(rootFiles: schemaFilePaths());

  @override
  String get fingerprint => sha256
      .convert(utf8.encode(buildkitSchemaDocuments.map(renderSchema).join()))
      .toString();

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final findings = <RuleFinding>[];
    for (final d in buildkitSchemaDocuments) {
      final rel = '.tom/$buildkitSchemaFolder/${d.fileName}';
      final text = context.snapshot.text(rel);
      if (text == null) {
        findings.add(
          RuleFinding(
            'config.schemas-fresh.missing',
            'the schema file is missing',
            file: rel,
            evidence: d.fileName,
            repeat: 'buildkit :config-schemas',
          ),
        );
      } else if (text != renderSchema(d)) {
        findings.add(
          RuleFinding(
            'config.schemas-fresh.stale',
            'the schema file is not what its Dart declaration renders',
            file: rel,
            evidence: d.fileName,
            repeat: 'buildkit :config-schemas',
          ),
        );
      }
    }
    return findings;
  }
}
