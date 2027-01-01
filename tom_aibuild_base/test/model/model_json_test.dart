/// The model as JSON (`buildkit :model --json`) on the fixture tree, held
/// to its own schema.
///
/// Test IDs: AIBBAS-MJS-1..4.
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import 'fixture.dart';

void main() {
  late ModelFixture f;
  late Map<String, Object?> json;

  setUp(() async {
    f = ModelFixture.create();
    f.write('wa/buildkit_master.yaml', '''
checks:
  severity:
    config.schemas-fresh: warning
  exceptions:
    - rule: config.schemas-fresh
      path: docs/**
      reason: "old documents"
      until: 2030-01-01
''');
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    // Through JSON text, as the editor reads it.
    json =
        jsonDecode(
              jsonEncode(
                modelToJson(model, rules: builtinRules, toolVersion: '9.9.9'),
              ),
            )
            as Map<String, Object?>;
  });
  tearDown(() => f.delete());

  test('AIBBAS-MJS-1: the JSON fits buildkit_model.schema.json', () {
    expect(validateSchema(buildkitModelSchema, json), isEmpty);
    expect(json['formatVersion'], modelJsonFormatVersion);
    expect(json['host'], 'h1');
    expect(json['toolVersion'], '9.9.9');
  });

  test('AIBBAS-MJS-2: projects with their build file, the governing '
      'workspace file and effective settings with their origin', () {
    final one = (json['projects']! as List)
        .cast<Map<String, Object?>>()
        .firstWhere((p) => p['id'] == 'ONE');
    expect(one['config'], 'wa/pkg/one/buildkit.yaml');
    expect(one['governedBy'], 'wa/buildkit_master.yaml');
    final checks = (one['checks']! as List)
        .cast<Map<String, Object?>>()
        .firstWhere((c) => c['rule'] == 'config.schemas-fresh');
    expect(checks['severity'], {
      'value': 'warning',
      'origin': 'workspace',
      'file': 'wa/buildkit_master.yaml',
    });
    final x = (checks['exceptions']! as List).single as Map;
    expect(x['until'], '2030-01-01');
    expect(x['origin'], 'workspace');
    expect((one['navigation']! as Map)['scan'], {
      'value': '.',
      'origin': 'modelDefault',
      'file': null,
    });
  });

  test('AIBBAS-MJS-3: every build file with its content; the rules as '
      'declared; repositories and quests', () {
    final files = (json['configFiles']! as List).cast<Map<String, Object?>>();
    final master = files.firstWhere(
      (c) => c['path'] == 'wa/buildkit_master.yaml',
    );
    expect(master['kind'], 'master');
    expect(((master['content']! as Map)['checks']! as Map)['severity'], {
      'config.schemas-fresh': 'warning',
    });
    expect(
      files.where((c) => c['kind'] == 'project').map((c) => c['path']),
      contains('wa/pkg/one/buildkit.yaml'),
    );
    final rules = {
      for (final r in (json['rules']! as List).cast<Map<String, Object?>>())
        r['id']: r['runClass'],
    };
    expect(rules, {
      'config.schemas-fresh': 'workspace',
      'dart.analyze': 'project',
      'dart.format': 'project',
      'dart.format-package': 'project',
      'dartdoc.references': 'project',
      'dartdoc.vanished-names': 'repository',
      'generated.fresh': 'project',
      'links.dead': 'repository',
      'links.absolute': 'repository',
      'links.guideline': 'repository',
      'links.reference': 'repository',
      'links.anchor': 'repository',
      'markdown.lint': 'workspace',
      'locks.tracked': 'project',
      'locks.current': 'project',
      'locks.sdk': 'project',
      'locks.path': 'project',
      'docs.config-reference': 'project',
      'docs.api-names': 'project',
      'docs.api-summary': 'project',
      'docs.api-signatures': 'project',
      'docs.overview-types': 'project',
      'docs.class-inventory': 'project',
      'docs.test-inventory': 'project',
      'docs.kinds': 'project',
      'docs.module-dependencies': 'project',
      'docs.dependencies': 'project',
      'docs.dart-blocks': 'project',
      'docs.dart-samples': 'project',
      'docs.error-keys': 'project',
      'docs.attributions': 'project',
      'docs.section-refs': 'repository',
      'docs.source-paths': 'repository',
      'docs.line-citations': 'project',
      'docs.toc': 'repository',
      'files.svg-wellformed': 'repository',
      'docs.readme-status': 'project',
      'pubspec.boilerplate': 'project',
      'dartdoc.build': 'project',
      'generated.analyze': 'project',
      'dart.compiles': 'project',
      'dart.shipped-imports': 'project',
      'dart.shipped-paths': 'project',
      'dartdoc.coverage': 'project',
      'release.closure': 'repository',
      'release.drift': 'repository',
      'release.archive-ignores': 'repository',
      'release.bundled-copies': 'project',
      'code.duplicated-doc-lines': 'project',
      'docs.cli-options': 'project',
      'docs.todo-citations': 'repository',
      'docs.register-ids': 'repository',
      'dart.downstream': 'workspace',
      'docs.figures': 'repository',
      'docs.index': 'repository',
      'docs.prerequisites': 'repository',
      'docs.as-is': 'project',
      'docs.no-ai-citations': 'project',
      'project.id': 'project',
      'project.id-unique': 'workspace',
      'forks.pins': 'workspace',
      'forks.names': 'workspace',
      'buildfile.schema': 'project',
      'buildfile.master-schema': 'workspace',
      'tests.clone-root': 'project',
      'retired.build-references': 'repository',
      'versions.stamp': 'project',
      'quests.records': 'repository',
      'quests.short-descriptions': 'repository',
      'todos.model-schema': 'project',
      'todos.blocks': 'repository',
      'docs.runner-output': 'project',
      'docs.docspecs': 'repository',
      'files.json-schema': 'repository',
      'docs.table-paths': 'workspace',
      'files.machine-paths': 'repository',
      'files.tracked-generated': 'repository',
      'code.forbidden-patterns': 'project',
      'code.analyzer-excludes': 'project',
      'code.generator-skew': 'workspace',
      'ai.shape': 'repository',
      'ai.references': 'repository',
      'ai.claims': 'repository',
      'ai.quotations': 'repository',
      'ai.scope': 'repository',
      'ai.artefacts': 'repository',
      'ai.dispatch': 'repository',
      'ai.ownership': 'repository',
      'ai.blocking': 'repository',
      'ai.layout': 'repository',
      'ai.quest-records': 'repository',
      'ai.releases': 'repository',
      'ai.releases-advisory': 'repository',
      'ai.commit-scope': 'repository',
      'ai.commit-guard': 'repository',
      'ai.commit-guard-advisory': 'repository',
    });
    expect(
      (json['repositories']! as List).map((r) => (r as Map)['path']),
      contains('wa/pkg/one'),
    );
    expect(
      (json['quests']! as List).map((q) => (q as Map)['id']),
      contains('q1'),
    );
  });

  test('AIBBAS-MJS-4: the model carries the fork registry: model.forks, and a '
      'fork repository\'s record in the JSON [2026-12-24]', () async {
    final g = ModelFixture.create(
      rootRepos: rootReposFile.replaceFirst(
        '  - {path: gone,',
        '  - {path: fk, url: "git@example.org:o/tom_fk.git", kind: fork, '
            'branch: tom/1.0, upstream: https://github.com/u/fk, '
            'license: MIT, package: fk, '
            'consumers: ["tools/pubspec.yaml@tom/1.0"]}\n'
            '  - {path: gone,',
      ),
    );
    addTearDown(g.delete);
    g.gitInit('fk');
    final model = await WorkspaceModel.discover(g.root, host: 'h1');
    expect(model.notes, isEmpty, reason: 'the fork keys are no unknown keys');
    final fork = model.forks.single;
    expect(fork.path, 'fk');
    expect(fork.consumers, ['tools/pubspec.yaml@tom/1.0']);
    final out =
        jsonDecode(
              jsonEncode(
                modelToJson(model, rules: builtinRules, toolVersion: '9.9.9'),
              ),
            )
            as Map<String, Object?>;
    expect(validateSchema(buildkitModelSchema, out), isEmpty);
    final repos = {
      for (final r in out['repositories']! as List)
        (r as Map)['path']: r['fork'],
    };
    expect(repos['fk'], {
      'upstream': 'https://github.com/u/fk',
      'license': 'MIT',
      'package': 'fk',
      'consumers': ['tools/pubspec.yaml@tom/1.0'],
    });
    expect(repos['tools'], isNull);
  });
}
