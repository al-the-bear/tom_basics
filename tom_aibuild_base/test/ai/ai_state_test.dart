/// The AI state of the model on the fixture tree (../model/fixture.dart):
/// quests from their records and descriptors, the fleet setup, the todo
/// corpus and the documents' DocSpecs headers, all read on first use.
///
/// Test IDs: AIBBAS-AIS-1..6.
library;

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import '../model/fixture.dart';

void main() {
  late ModelFixture f;
  late WorkspaceModel model;

  setUp(() async {
    f = ModelFixture.create();
    model = await WorkspaceModel.discover(f.abs('tools'), host: 'h1');
  });
  tearDown(() => f.delete());

  test('AIBBAS-AIS-1: quests from their folders and records, and a repo '
      'quest known only from its descriptor', () {
    expect(model.ai.exists, isTrue);
    expect(model.ai.quests.map((q) => q.id), ['bad', 'q1', 'q2']);
    final q1 = model.ai.quest('q1')!;
    expect(q1.folder, '_ai/quests/q1');
    expect(q1.recordPath, '_ai/quests/q1/quest.yaml');
    expect(q1.type, QuestType.folder);
    expect(q1.key, 'QA');
    expect(q1.repositories, ['tools']);
    expect(q1.branch, isNull);
    final product = q1.products.single;
    expect(product.id, 'prod');
    expect(product.projects, ['ONE']);
    final q2 = model.ai.quest('q2')!;
    expect(q2.folder, isNull);
    expect(q2.descriptorPath, '_ai/quest_repos/q2.quest.yaml');
    expect(q2.type, QuestType.repo);
    expect(q2.branch, 'main');
    expect(q2.url, 'git@example.org:o/q2.git');
    expect(q2.key, 'QB');
  });

  test('AIBBAS-AIS-2: a record that does not read is a problem of the AI '
      'state; the quest is still listed', () {
    expect(model.ai.quest('bad'), isNotNull);
    expect(model.ai.problems.single.code, DiscoveryProblemCode.recordInvalid);
    expect(model.ai.problems.single.path, '_ai/quests/bad/quest.yaml');
  });

  test('AIBBAS-AIS-3: the todo corpus through tom_todo_model; a file that is '
      'no todo file says why', () {
    final files = {for (final t in model.ai.todoFiles) t.path: t};
    final todos = files['_ai/quests/q1/todos.q1.todo.yaml']!;
    expect(todos.items.single.id, 't1_aaaa-first');
    final broken = files['_ai/quests/q1/broken.todo.yaml']!;
    expect(broken.file, isNull);
    expect(broken.error, isNotNull);
    expect(broken.items, isEmpty);
  });

  test('AIBBAS-AIS-4: documents with their DocSpecs header, read on first '
      'use', () {
    final docs = {for (final d in model.ai.quest('q1')!.documents) d.path: d};
    expect(docs.keys, [
      '_ai/quests/q1/plain.md',
      '_ai/quests/q1/spec.docspecs.md',
    ]);
    expect(
      docs['_ai/quests/q1/spec.docspecs.md']!.docspec.toString(),
      'idea-blueprint/1.0',
    );
    expect(docs['_ai/quests/q1/plain.md']!.docspec, isNull);
    expect(docSpecHeaderOf('<!-- docspec: a/2 -->')!.id, 'a');
    expect(docSpecHeaderOf('# no header'), isNull);
  });

  test('AIBBAS-AIS-5: the fleet setup', () {
    final fleet = model.ai.fleet!;
    expect(fleet.driver, 'h1');
    expect(fleet.privateNames, ['secret-host']);
    expect(fleet.hosts.map((h) => h.id), ['h1', 'h2']);
    final h1 = fleet.host('h1')!;
    expect(h1.build, isTrue);
    expect(h1.ai, isTrue);
    expect(h1.platform, 'darwin-arm64');
    expect(h1.hostnames, ['h1*']);
    expect(fleet.host('h2')!.build, isFalse);
    expect(fleet.host('none'), isNull);
  });

  test('AIBBAS-AIS-6: a fleet setup that does not read is a problem, and '
      'none at all is null', () async {
    f.write('.tom/fleet.yaml', 'version: 1\n');
    final m = await WorkspaceModel.discover(f.abs('tools'), host: 'h1');
    expect(m.ai.fleet, isNull);
    expect(m.ai.problems.single.path, '.tom/fleet.yaml');
  });
}
