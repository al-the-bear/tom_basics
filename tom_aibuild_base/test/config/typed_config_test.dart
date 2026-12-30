/// The typed configuration on the fixture tree (../model/fixture.dart): the
/// root's and the workspace's `buildkit_master.yaml`, a project's
/// `buildkit.yaml`, settings with their origin, repository scopes, raw
/// sections, and the problems of the typed sections.
///
/// Test IDs: AIBBAS-CFG-1..7.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import '../model/fixture.dart';

void main() {
  late ModelFixture f;
  late WorkspaceModel model;

  setUp(() async {
    f = ModelFixture.create();
    f.write('buildkit_master.yaml', '''
checks:
  severity:
    todos.references: warning
scopes:
  - scope: _ai
    checks:
      off:
        docs.as-is: "the AI state is history"
''');
    f.write('wa/buildkit_master.yaml', '''
# The workspace's file.
navigation:
  exclude: [pkg/two]
  recursive: true
pipelines:
  build: {core: [{commands: [shell echo]}]}
checks:
  settings:
    links.dead: {reference: true, anchors: false}
  exceptions:
    - rule: links.dead
      path: docs/**
      reason: "old documents"
scopes:
  - scope: pkg/one
    checks:
      settings:
        links.dead: {anchors: true}
  - scope: nowhere
''');
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
natures: [tom-framework]
navigation:
  recursive: false
checks:
  settings:
    links.dead: {reference: false}
  off:
    format.dart: "generated code"
d4rtgen:
  name: kept_raw
''');
    model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
  });
  tearDown(() => f.delete());

  test('AIBBAS-CFG-1: the root\'s and the workspace folder\'s '
      'buildkit_master.yaml; the governing one is the deepest', () {
    expect(model.workspaceConfigs.map((c) => c.file.path), [
      'buildkit_master.yaml',
      'wa/buildkit_master.yaml',
    ]);
    expect(
      model.workspaceConfigOf('_ai/quests/q1')!.file.path,
      'buildkit_master.yaml',
    );
    expect(
      model.workspaceConfigOf('README.md')!.file.path,
      'buildkit_master.yaml',
    );
    expect(
      model.workspaceConfigOf('wa/pkg/one/lib')!.file.path,
      'wa/buildkit_master.yaml',
    );
  });

  test('AIBBAS-CFG-2: sections the model does not type stay raw', () {
    final ws = model.workspaceConfigOf('wa')!;
    expect(ws.rawSections.keys, ['pipelines']);
    final one = model.projectConfig(model.projectById('ONE')!)!;
    expect(one.rawSections, {
      'd4rtgen': {'name': 'kept_raw'},
    });
    expect(one.projectId, 'ONE');
    expect(one.natures, ['tom-framework']);
  });

  test('AIBBAS-CFG-3: navigation settings with their origin: project over '
      'workspace over the model\'s defaults', () {
    final one = model.navigationOf(model.projectById('ONE')!);
    expect(one.recursive.value, isFalse);
    expect(one.recursive.origin, ConfigOrigin.project);
    expect(one.recursive.file, 'wa/pkg/one/buildkit.yaml');
    expect(one.exclude.value, ['pkg/two']);
    expect(one.exclude.origin, ConfigOrigin.workspace);
    expect(one.scan.value, '.');
    expect(one.scan.origin, ConfigOrigin.modelDefault);
    final two = model.navigationOf(model.projectById('bad-id')!);
    expect(two.recursive.origin, ConfigOrigin.workspace);
    final project = model.projectConfig(model.projectById('bad-id')!)!;
    expect(project.recursive.value, isTrue);
    expect(project.recursive.origin, ConfigOrigin.modelDefault);
  });

  test('AIBBAS-CFG-4: a rule\'s settings layered: model default, workspace, '
      'repository scope, project, each with its origin', () {
    final s = model.ruleSettings(
      'links.dead',
      'wa/pkg/one/README.md',
      defaults: {'reference': false, 'anchors': false, 'depth': 3},
      defaultSeverity: CheckSeverity.error,
    );
    expect(s.parameters['depth']!.origin, ConfigOrigin.modelDefault);
    expect(s.parameters['anchors']!.value, isTrue);
    expect(s.parameters['anchors']!.origin, ConfigOrigin.repository);
    expect(s.parameters['reference']!.value, isFalse);
    expect(s.parameters['reference']!.origin, ConfigOrigin.project);
    expect(s.severity!.origin, ConfigOrigin.modelDefault);
    expect(s.exceptions.single.exception.path, 'docs/**');
    expect(s.exceptions.single.origin, ConfigOrigin.workspace);

    final off = model.ruleSettings('format.dart', 'wa/pkg/one/lib/one.dart');
    expect(off.off!.value, 'generated code');
    expect(off.off!.origin, ConfigOrigin.project);
    expect(model.ruleSettings('format.dart', 'wa/pkg/two').off, isNull);

    final ai = model.ruleSettings('docs.as-is', '_ai/quests/q1/plain.md');
    expect(ai.off!.origin, ConfigOrigin.repository);
    expect(ai.off!.file, 'buildkit_master.yaml');
    final todos = model.ruleSettings('todos.references', '_ai');
    expect(todos.severity!.value, CheckSeverity.warning);
    expect(todos.severity!.origin, ConfigOrigin.workspace);
  });

  test('AIBBAS-CFG-5: a scope naming no repository, and a scope without '
      '`scope:`, are problems', () {
    f.write('buildkit_master.yaml', 'scopes:\n  - checks: {}\n');
    final problems = model.configProblems;
    expect(
      problems.map((p) => '${p.file} ${p.key}'),
      contains('wa/buildkit_master.yaml scopes[1]'),
    );
    expect(problems.where((p) => p.message.contains('nowhere')), hasLength(1));
  });

  test('AIBBAS-CFG-6: every key the model types is declared in the schema '
      'the JSON file is written from', () {
    final master = buildkitSchemaDocuments.first.root.properties!.keys;
    final project = buildkitSchemaDocuments[1].root.properties!.keys;
    expect(master, containsAll(['navigation', checksKey, scopesKey]));
    expect(
      project,
      containsAll([
        'project_id',
        'name',
        'natures',
        'description',
        'license',
        'recursive',
        'navigation',
        checksKey,
      ]),
    );
    expect(project, isNot(contains(scopesKey)));
    expect(
      schemaDefault(buildkitSchemaDocuments[1].root, ['recursive']),
      isTrue,
    );
  });

  test('AIBBAS-CFG-7: the project scope\'s buildkit_master.yaml is read '
      'also when no repos.yaml lists its folder [2026-12-21]', () async {
    final lone = Directory.systemTemp.createTempSync('aibb_cfg7_');
    try {
      final rootDir = lone.resolveSymbolicLinksSync();
      File('$rootDir/.tom/tom_root.yaml')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('version: 1\n');
      File('$rootDir/ws/buildkit_master.yaml')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('checks:\n  off:\n    x.y: "not here"\n');
      final m = await WorkspaceModel.discover('$rootDir/ws');
      expect(m.projectScope, 'ws');
      expect(m.workspaceConfigOf('ws/a')!.file.path, 'ws/buildkit_master.yaml');
      expect(m.ruleSettings('x.y', 'ws').off!.value, 'not here');
    } finally {
      lone.deleteSync(recursive: true);
    }
  });
}
