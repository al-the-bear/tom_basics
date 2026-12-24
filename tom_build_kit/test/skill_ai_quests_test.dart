/// `buildkit :skill-ai-quests` and the shared registry [aiQuestRegistry]
/// (build_tom 04_wst2), the port of `ai_quests.py`: the reader cases of
/// `test_ai_quest_repos.sh` (case 12) and the workspace picks (case 2),
/// each compared with `ai_quests.py` on the same `_ai` where it runs.
///
/// Test IDs: BK-AIS-1..12.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/ai/ai_commands.dart';

import 'helpers/skill_ai_fixture.dart';

late AiFixture fx;

/// ai_quests.py on [argv]: its exit code and streams.
AiRun py(List<String> argv) {
  final r = Process.runSync('python3', [
    p.join(aiSkills!, '_lib', 'ai_quests.py'),
    ...argv,
  ], environment: fx.env);
  return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
}

/// The command on [argv] (positionals and options as the skills pass them).
Future<AiRun> cmd(List<String> argv) =>
    runAi(fx, fx.base, [':skill-ai-quests', ...argv]);

/// Both, compared: exit code and both streams; with [yamlError] only up
/// to the parser's message, which differs between the two readers.
Future<AiRun> parity(List<String> argv, {bool yamlError = false}) async {
  final dart = await cmd(argv);
  if (aiScriptsRun) {
    final script = py(argv);
    String cut(String s) => yamlError ? s.split(' (').first : s;
    expect(dart.exit, script.exit, reason: 'exit: ${dart.err} / ${script.err}');
    expect(cut(dart.out), cut(script.out));
    expect(cut(dart.err), cut(script.err));
  }
  return dart;
}

void main() {
  setUp(() => fx = AiFixture.create());
  tearDown(() => fx.dispose());

  String ai() => fx.at('ai');

  test('BK-AIS-1: no descriptor and no checkout is no quest: no rows, exit 0 '
      '[2026-12-24]', () async {
    Directory(p.join(ai(), 'quests', 'f9')).createSync(recursive: true);
    final r = await parity(['rows', ai()]);
    expect(r.exit, 0);
    expect(r.out, isEmpty);
    expect(r.err, isEmpty);
  }, skip: aiSkillsSkip);

  test('BK-AIS-2: a checkout without a descriptor is read from its own '
      'quest.yaml [2026-12-24]', () async {
    Directory(p.join(ai(), 'quests', 'qx', '.git')).createSync(recursive: true);
    write(
      p.join(ai(), 'quests', 'qx', 'quest.yaml'),
      'type: repo\nurl: /o/qx.git\nbranch: dev\n',
    );
    final r = await parity(['rows', ai()]);
    expect(r.out, 'qx\trepo\tdev\t/o/qx.git\t-\tquests/qx\n');
  }, skip: aiSkillsSkip);

  test('BK-AIS-3: check names a multi descriptor without repo.url, exit 1 '
      '[2026-12-24]', () async {
    write(
      p.join(ai(), 'quest_repos', 'qy.quest.yaml'),
      'type: multi\nrepo:\n  name: quests\n',
    );
    final r = await parity(['check', ai()]);
    expect(r.exit, 1);
    expect(
      r.out,
      'quest_repos/qy.quest.yaml: type multi without repo: {name, url}\n',
    );
  }, skip: aiSkillsSkip);

  test('BK-AIS-4: descriptors: repo (default branch main), multi (the bare '
      'clone, quest/<id>), sorted by id [2026-12-24]', () async {
    write(
      p.join(ai(), 'quest_repos', 'qs.quest.yaml'),
      'type: repo\nurl: /o/qs.git\n',
    );
    for (final q in ['qm2', 'qm1']) {
      write(
        p.join(ai(), 'quest_repos', '$q.quest.yaml'),
        'type: multi\nrepo:\n  name: quests\n  url: /o/quests.git\n',
      );
    }
    final r = await parity(['rows', ai()]);
    expect(r.out.split('\n'), [
      'qm1\tmulti\tquest/qm1\t/o/quests.git\t.quest-repos/quests.git\tquests/qm1',
      'qm2\tmulti\tquest/qm2\t/o/quests.git\t.quest-repos/quests.git\tquests/qm2',
      'qs\trepo\tmain\t/o/qs.git\t-\tquests/qs',
      '',
    ]);
    expect((await parity(['check', ai()])).exit, 0);
  }, skip: aiSkillsSkip);

  test('BK-AIS-5: every problem in ai_quests.py\'s words: an invalid id, no '
      'mapping, a folder type, a repo without url; rows names them on stderr '
      '[2026-12-24]', () async {
    final d = p.join(ai(), 'quest_repos');
    write(p.join(d, 'bad-id.quest.yaml'), 'type: repo\nurl: /x\n');
    write(p.join(d, 'empty.quest.yaml'), '');
    write(p.join(d, 'flat.quest.yaml'), 'type: folder\n');
    write(p.join(d, 'untyped.quest.yaml'), 'url: /x\n');
    write(p.join(d, 'nourl.quest.yaml'), 'type: repo\n');
    write(p.join(d, 'listy.quest.yaml'), '- a\n- b\n');
    write(p.join(d, 'README.md'), '# not a descriptor\n');
    final check = await parity(['check', ai()]);
    expect(check.exit, 1);
    expect(check.out.split('\n'), [
      'quest_repos/bad-id.quest.yaml: `bad-id` is no valid quest id',
      'quest_repos/empty.quest.yaml: is no mapping (type, url, ...)',
      "quest_repos/flat.quest.yaml: type 'folder' - a descriptor is only for a repo or multi quest",
      'quest_repos/listy.quest.yaml: is no mapping (type, url, ...)',
      'quest_repos/nourl.quest.yaml: type repo without url',
      'quest_repos/untyped.quest.yaml: type None - a descriptor is only for a repo or multi quest',
      '',
    ]);
    final rows = await parity(['rows', ai()]);
    expect(rows.exit, 0);
    expect(rows.out, isEmpty);
    expect(rows.err, contains('ai_quests: quest_repos/nourl.quest.yaml'));
  }, skip: aiSkillsSkip);

  test('BK-AIS-6: a descriptor that does not read as YAML is a problem (the '
      'parser\'s message differs) [2026-12-24]', () async {
    write(p.join(ai(), 'quest_repos', 'qb.quest.yaml'), 'type: [repo\n');
    final r = await parity(['check', ai()], yamlError: true);
    expect(r.exit, 1);
    expect(
      r.out,
      startsWith('quest_repos/qb.quest.yaml: does not read as YAML ('),
    );
  }, skip: aiSkillsSkip);

  test(
    'BK-AIS-7: a descriptor wins over a checkout\'s record; a checkout of a '
    'folder type, or without .git, is no repo-based quest [2026-12-24]',
    () async {
      write(
        p.join(ai(), 'quest_repos', 'qa.quest.yaml'),
        'type: repo\nurl: /d\n',
      );
      Directory(
        p.join(ai(), 'quests', 'qa', '.git'),
      ).createSync(recursive: true);
      write(
        p.join(ai(), 'quests', 'qa', 'quest.yaml'),
        'type: repo\nurl: /r\n',
      );
      Directory(
        p.join(ai(), 'quests', 'qf', '.git'),
      ).createSync(recursive: true);
      write(p.join(ai(), 'quests', 'qf', 'quest.yaml'), 'type: folder\n');
      write(
        p.join(ai(), 'quests', 'qn', 'quest.yaml'),
        'type: repo\nurl: /n\n',
      );
      final r = await parity(['rows', ai()]);
      expect(r.out, 'qa\trepo\tmain\t/d\t-\tquests/qa\n');
    },
    skip: aiSkillsSkip,
  );

  group('picks (test_ai_quest_repos.sh case 2)', () {
    setUp(() {
      for (final q in ['qm1', 'qm2']) {
        write(
          p.join(ai(), 'quest_repos', '$q.quest.yaml'),
          'type: multi\nrepo:\n  name: quests\n  url: /o/quests.git\n',
        );
      }
      write(
        p.join(ai(), 'quest_repos', 'qs.quest.yaml'),
        'type: repo\nurl: /o/qs.git\n',
      );
      write(
        p.join(ai(), 'workspaces', 'wsx.yaml'),
        'quests:\n  - f1\n  - qm2\n',
      );
      write(p.join(ai(), 'workspaces', 'nolist.yaml'), 'name: nolist\n');
    });

    test(
      'BK-AIS-8: --workspace W keeps the quests W lists [2026-12-24]',
      () async {
        final r = await parity(['rows', ai(), '--workspace', 'wsx']);
        expect(r.out.split('\t').first, 'qm2');
        expect(r.out.trim().split('\n'), hasLength(1));
      },
      skip: aiSkillsSkip,
    );

    test('BK-AIS-9: a workspace without a list, or without a file, picks every '
        'quest [2026-12-24]', () async {
      for (final ws in ['nolist', 'absent']) {
        final r = await parity(['rows', ai(), '--workspace', ws]);
        expect(r.out.trim().split('\n').map((l) => l.split('\t').first), [
          'qm1',
          'qm2',
          'qs',
        ]);
      }
    }, skip: aiSkillsSkip);
  });

  test('BK-AIS-10: a usage error prints the usage (ai_quests.py\'s docstring) '
      'and exits 1 [2026-12-24]', () async {
    final r = await parity(['list', ai()]);
    expect(r.exit, 1);
    expect(r.err, startsWith('The repo-based quests of an `_ai`'));
    expect((await parity([])).exit, 1);
  }, skip: aiSkillsSkip);

  test('BK-AIS-11: the registry is the shared one: the rows fleet_status\'s '
      'private copy reads, as records of the same shape [2026-12-24]', () {
    write(
      p.join(ai(), 'quest_repos', 'qs.quest.yaml'),
      'type: repo\nurl: /o/qs.git\n',
    );
    final ({List<AiQuest> quests, List<String> problems}) reg = aiQuestRegistry(
      ai(),
    );
    final ({
      String id,
      String type,
      String branch,
      String url,
      String bare,
      String path,
    })
    first = reg.quests.single;
    expect(first.id, 'qs');
    expect(aiQuestRow(first), 'qs\trepo\tmain\t/o/qs.git\t-\tquests/qs');
    expect(reg.problems, isEmpty);
  });

  test('BK-AIS-12: the id rule is Python\'s: letters, digits and _ only '
      '[2026-12-24]', () {
    expect(aiQuestIdValid('tom_ai2'), isTrue);
    expect(aiQuestIdValid('bad-id'), isFalse);
    expect(aiQuestIdValid(''), isFalse);
    expect(aiQuestIdValid('.hidden'), isFalse);
  });
}
