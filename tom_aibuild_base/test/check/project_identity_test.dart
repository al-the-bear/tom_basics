/// The project-id rules `project.id` (a project's own `project_id` and
/// custom natures) and `project.id-unique` (ids and names used twice, ids
/// that are quest keys), and the findings `buildkit :projects --check-ids`
/// lists from the same code.
///
/// Test IDs: AIBBAS-PID-1..6.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_pid_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<List<String>> runOwn(String project) async {
    final findings = await const ProjectIdRule().check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: const {},
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: project,
          files: listScopeFiles(root, p.join(root, project)),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.evidence}'];
  }

  ProjectIdEntry entry(String path, String? id, {String? name}) =>
      ProjectIdEntry(
        path: path,
        id: id ?? name ?? p.basename(path),
        idFromBuildkit: id != null,
        name: name ?? p.basename(path),
      );

  test('AIBBAS-PID-1: project.id passes 2 to 8 upper-case letters and '
      'digits starting with a letter [2026-12-23]', () async {
    for (final (i, id) in ['BB', 'D4G', 'TODOM', 'ABCDEFGH'].indexed) {
      write('p$i/buildkit.yaml', 'project_id: $id\n');
      expect(await runOwn('p$i'), isEmpty, reason: id);
    }
  });

  test('AIBBAS-PID-2: project.id reports a missing id, an id breaking the '
      'pattern and a custom nature breaking its own [2026-12-23]', () async {
    write('none/pubspec.yaml', 'name: none\n');
    write('long/buildkit.yaml', 'project_id: TOMSHEETUI\n');
    write('lower/buildkit.yaml', 'project_id: Bb\n');
    write('digit/buildkit.yaml', 'project_id: 4D\n');
    write(
      'nat/buildkit.yaml',
      'project_id: NAT\nnatures:\n  - tom-framework\n  - Flutter\n  - dart\n',
    );
    expect(await runOwn('none'), ['project.id.missing-id none']);
    expect(await runOwn('long'), ['project.id.invalid-id TOMSHEETUI']);
    expect(await runOwn('lower'), ['project.id.invalid-id Bb']);
    expect(await runOwn('digit'), ['project.id.invalid-id 4D']);
    expect(await runOwn('nat'), [
      'project.id.invalid-nature Flutter',
      'project.id.invalid-nature dart',
    ]);
  });

  test('AIBBAS-PID-3: the schema\'s pattern is tom_build_base\'s '
      '[2026-12-23]', () {
    final violations = validateSchema(buildkitSchema, {
      'project_id': 'TOOLONGID',
    });
    expect(violations, isNotEmpty);
    expect(validateSchema(buildkitSchema, {'project_id': 'OK1'}), isEmpty);
  });

  test('AIBBAS-PID-4: ids and names used twice, and ids that are quest '
      'keys, are found among the projects together [2026-12-23]', () {
    final findings = sharedIdentityFindings(
      [
        entry('b/one', 'ONE', name: 'tom_one'),
        entry('a/one', 'ONE', name: 'tom_uno'),
        entry('c/two', 'TC', name: 'tom_uno'),
        entry('d/three', null, name: 'tom_three'),
      ],
      questKeys: {
        'TC': ['tom_core'],
      },
    );
    expect(
      [for (final f in findings) '${f.kind} ${f.id ?? f.name} ${f.paths}'],
      [
        'duplicate-id ONE [a/one, b/one]',
        'duplicate-name tom_uno [a/one, c/two]',
        'quest-key TC [c/two]',
      ],
    );
    // The listing's findings: each project's own, then the shared ones.
    expect(
      [
        for (final f in identityFindings([
          entry('d/three', null),
          entry('x/bad', 'bad'),
        ]))
          f.kind,
      ],
      ['missing-id', 'invalid-id'],
    );
  });

  test('AIBBAS-PID-5: questKeys reads the quest records and the retired '
      'quests\' descriptors [2026-12-23]', () {
    write('_ai/quests/tom_core/quest.yaml', 'key: TC\n');
    write('_ai/quests/d4rt/quest.yaml', 'key: D4\n');
    write('_ai/quest_repos/old_quest.quest.yaml', 'key: OQ\n');
    write('ws/pkg/pubspec.yaml', 'name: pkg\n');
    expect(questKeys(p.join(root, 'ws', 'pkg')), {
      'TC': ['tom_core'],
      'D4': ['d4rt'],
      'OQ': ['old_quest'],
    });
  });

  test('AIBBAS-PID-6: project.id-unique runs once on the workspace scope '
      'with the model\'s projects [2026-12-23]', () async {
    write('_ai/quests/tom_core/quest.yaml', 'key: TC\n');
    expect(const ProjectIdUniqueRule().runClass, RuleRunClass.workspace);
    expect(const ProjectIdRule().runClass, RuleRunClass.project);
    final findings = await const ProjectIdUniqueRule().check(
      RuleContext(
        scope: RuleScope(
          RuleRunClass.workspace,
          '',
          projects: [entry('a', 'TC'), entry('b', 'BB'), entry('c', 'BB')],
        ),
        parameters: const {},
        snapshot: ScopeSnapshot(tomRoot: root, scopePath: '', files: const []),
      ),
    );
    expect(
      [for (final f in findings) '${f.code} ${f.evidence}'],
      ['project.id-unique.duplicate-id BB', 'project.id-unique.quest-key TC'],
    );
  });
}
