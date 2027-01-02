/// The agreement check of `_lib/skill_json.py` (`fleet_fx_skill_json_test.dart`) and
/// the parts of `tom_reconcile_code.sh` around `:skill-reconcile-code`,
/// ported as `skill_code_reconcile.dart` (build_tom 04_wst2):
///
/// A. the reports `skill_json.py` must accept and refuse, as Dart, and the
///    same rows as the script where python3 runs;
/// B. the JSON report of real `:skill-reconcile-code` runs on the fixture
///    fleet agrees with their exit code (0, held, a failed fork, a decision,
///    an unknown repository), and does not with another exit code;
/// C. the script's prelude (merge drivers, lock net) and its reading of the
///    report (agree, disagree, garbage, a decision).
///
/// Test IDs: BK-CSK-60..66.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/merge_drivers/merge_driver_probe.dart';
import 'package:tom_build_kit/src/v2/merge_drivers/merge_l1.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_code_reconcile.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_git.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_log.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_repo_steps.dart';
import 'package:tom_build_kit/src/v2/skill/skill_common.dart';
import 'package:tom_build_kit/src/v2/skill/skill_reconcile_code.dart';

import 'helpers/skill_code_fixture.dart';

/// `report` of fleet_fx_skill_json_test.dart.
String report(
  int code,
  List<Map<String, Object?>> changed,
  List<Map<String, Object?>> held,
  List<Map<String, Object?>> failed,
  List<Map<String, Object?>> messages, {
  List<Map<String, Object?>>? done,
}) => jsonEncode({
  'command': 'buildkit :skill-reconcile-code',
  'root': '/x',
  'host': 'host1',
  'started': '2026-11-25T00:00:00',
  'options': [],
  'exitCode': code,
  'summary': {'repositories': 6, 'changed': changed.length},
  'messages': messages,
  'done':
      done ??
      [
        for (final c in changed)
          {
            'repository': c['repository'],
            'actions': [c['what']],
            'files': [],
          },
      ],
  'unchanged': [],
  'reconcile': {
    'repositories': 6,
    'changed': changed,
    'held': held,
    'failed': failed,
  },
});

const ch = [
  {'repository': 'libs/lib', 'what': 'took in 1 commit(s) from origin/main'},
];
const he = [
  {'repository': 'code/app', 'why': '1 uncommitted path(s), left in place'},
];
const hm = [
  {
    'code': 'skill-held',
    'level': 'warning',
    'repository': {'name': 'app', 'path': 'code/app'},
    'branch': null,
    'finding': '1 uncommitted path(s), left in place',
    'evidence': {
      'files': ['wip.txt'],
    },
    'state': 'Left in place, never committed.',
    'options': [],
  },
];
const fa = [
  {
    'repository': 'forks/fork',
    'why': 'fork has diverged from origin/tom/1.0-patches - not merged',
  },
];
const em = [
  {
    'code': 'skill-unknown',
    'level': 'error',
    'repository': null,
    'branch': null,
    'finding': '1 repository under the root that repos.yaml does not list',
    'evidence': {
      'paths': ['stray'],
    },
    'state': 'Nothing was changed.',
    'options': [],
  },
];

/// Whether the buildkit the steps resolve registers the L1 drivers itself.
bool _buildkitHasL1(Map<String, String> env) {
  final bk = resolveBuildkit(environment: env);
  return bk != null &&
      buildkitKnowsMergeDrivers(bk, const [
        generatedNewerWins,
        pubspecLockLastChanged,
      ], environment: env);
}

void main() {
  group('A. skill_json.py', () {
    final cases = <String, (String, int)>{
      'ok': (report(0, ch, he, [], hm), 0),
      'other_rc': (report(0, ch, he, [], hm), 1),
      'failed_exit0': (report(0, [], [], fa, []), 0),
      'error_exit0': (report(0, [], [], [], em), 0),
      'error_exit1': (report(1, [], [], [], em), 1),
      'nothing_exit1': (report(1, [], [], [], []), 1),
      'decision_missing': (report(3, [], [], [], []), 3),
      'done_only': (
        report(
          0,
          [],
          [],
          [],
          [],
          done: [
            {
              'repository': 'code/app',
              'actions': ['pushed 1 commit(s)'],
              'files': [],
            },
          ],
        ),
        0,
      ),
      'no_section': (
        jsonEncode(
          (jsonDecode(report(0, ch, he, [], hm)) as Map)..remove('reconcile'),
        ),
        0,
      ),
      'garbage': ('buildkit crashed\n', 0),
    };

    test('BK-CSK-60: what agrees and what is refused, with the reasons '
        '[2026-12-24]', () {
      final ok = skillJsonReconcile(cases['ok']!.$1, 0);
      expect(ok.exitCode, 0);
      expect(
        ok.rows,
        containsAll([
          'REPOS\t6',
          'CHANGED\tlibs/lib\ttook in 1 commit(s) from origin/main',
          'HELD\tcode/app\t1 uncommitted path(s), left in place',
          'MSG\twarning\tskill-held\tcode/app\t1 uncommitted path(s), left in place\tLeft in place, never committed.',
          'EVID\tskill-held\tfiles\twip.txt',
        ]),
      );
      SkillJsonCheck c(String k) =>
          skillJsonReconcile(cases[k]!.$1, cases[k]!.$2);
      expect(
        c('other_rc').bad,
        contains('the report says exit 0, the command ended with 1'),
      );
      expect(
        c('failed_exit0').bad.single,
        startsWith('exit 0, but 1 repository'),
      );
      expect(
        c('error_exit0').bad.single,
        'exit 0, but the report carries the error skill-unknown',
      );
      final e1 = c('error_exit1');
      expect(e1.exitCode, 0);
      expect(e1.rows, contains('EVID\tskill-unknown\tpaths\tstray'));
      expect(
        c('nothing_exit1').bad.single,
        startsWith('exit 1, but the report names no failed repository'),
      );
      expect(
        c('decision_missing').bad.single,
        contains('no `skill-decision` message'),
      );
      expect(c('done_only').bad.single, startsWith('`done` names code/app'));
      expect(
        c('no_section').bad,
        contains('the report has no `reconcile` section'),
      );
      expect(
        c('garbage').bad.single,
        startsWith('the report is not one JSON document'),
      );
    });

    test(
      'BK-CSK-61: the same rows and exit code as skill_json.py [2026-12-24]',
      () {
        final dir = Directory.systemTemp.createTempSync('bk_csk_json_');
        addTearDown(() => dir.deleteSync(recursive: true));
        for (final e in cases.entries) {
          if (e.key == 'garbage') continue; // the parser's message differs
          final file = File(p.join(dir.path, '${e.key}.json'))
            ..writeAsStringSync(e.value.$1);
          final py = Process.runSync('python3', [
            p.join(codeSkills!, '_lib', 'skill_json.py'),
            'reconcile',
            file.path,
            '${e.value.$2}',
          ]);
          final dart = skillJsonReconcile(e.value.$1, e.value.$2);
          expect(dart.exitCode, py.exitCode, reason: e.key);
          expect(
            dart.rows,
            const LineSplitter().convert('${py.stdout}'),
            reason: e.key,
          );
        }
      },
      skip: codeSkip ?? (codeScriptsRun ? null : 'python3'),
    );
  });

  group('B. real reports agree with their exit code', () {
    late CodeFleet f;
    late String h;
    setUp(() {
      if (codeSkip != null) return;
      f = CodeFleet.build(hosts: 2, prefix: 'bk_csk_rec_');
      h = f.h(1);
      f.standInDrivers();
    });
    tearDown(() {
      if (codeSkip == null) f.dispose();
    });

    Future<(String, int)> reconcile({bool hold = true}) async {
      final set = RepoSet.load(
        root: h,
        manifestPath: p.join(h, 'repos.yaml'),
        host: 'host1',
      );
      final run = SkillReconcileRun(
        set: set,
        hold: hold,
        gitEnvironment: f.env,
      );
      await run.run();
      return (skillJson(run.report, 'reconcile', run.toJson()), run.exitCode);
    }

    test('BK-CSK-62: changed, held, a failed fork, a decision, an unknown '
        'repository: each report agrees; with another exit code it does not '
        '[2026-12-24]', () async {
      f.commitFile('${f.h(2)}/libs/lib', 'r.txt', 'remote', 'remote r');
      f.git('${f.h(2)}/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      write('$h/code/app/wip.txt', 'wip\n');
      final (j1, c1) = await reconcile();
      expect(c1, 0, reason: j1);
      expect(skillJsonReconcile(j1, c1).bad, isEmpty);
      expect(
        skillJsonReconcile(j1, c1).rows.where((r) => r.startsWith('HELD')),
        isNotEmpty,
      );
      expect(skillJsonReconcile(j1, 1).exitCode, 1);

      final fork1 = '$h/forks/fork', fork2 = '${f.h(2)}/forks/fork';
      f.commitFile(fork2, 'p.txt', 'remote', 'remote patch');
      f.git(fork2, ['push', '-q', 'origin', 'HEAD:$codeForkBranch']);
      f.commitFile(fork1, 'q.txt', 'local', 'local patch');
      final (j2, c2) = await reconcile();
      expect(c2, 1);
      expect(skillJsonReconcile(j2, c2).bad, isEmpty);
      expect(
        skillJsonReconcile(
          j2,
          c2,
        ).rows.where((r) => r.startsWith('FAILED\tforks/fork')),
        isNotEmpty,
      );

      final (j3, c3) = await reconcile(hold: false);
      expect(c3, 3);
      expect(skillJsonReconcile(j3, c3).bad, isEmpty, reason: j3);
      expect(skillJsonReconcile(j3, 0).exitCode, 1);

      f.git(f.base, ['init', '-q', '$h/stray']);
      final (j4, c4) = await reconcile();
      expect(c4, 1);
      expect(skillJsonReconcile(j4, c4).bad, isEmpty);
    }, skip: codeSkip);
  });

  group('C. the script around the command', () {
    late CodeFleet f;
    late String h;
    late StringBuffer o, e;
    late SkillRepoSteps steps;
    setUp(() {
      if (codeSkip != null) return;
      f = CodeFleet.build(hosts: 1, prefix: 'bk_csk_epi_');
      h = f.h(1);
      o = StringBuffer();
      e = StringBuffer();
      final log = SkillLog(out: o, err: e);
      steps = SkillRepoSteps(
        root: h,
        host: 'host1',
        git: SkillGit(log, environment: f.env, root: h),
        environment: f.env,
        skillsLib: p.join(codeSkills!, '_lib'),
        locksRunner: (cmd, cwd) async => (0, ''),
      );
    });
    tearDown(() {
      if (codeSkip == null) f.dispose();
    });

    test('BK-CSK-63: the prelude registers missing merge drivers (the '
        'command only refuses); without their sources it ends with 1 '
        '[2026-12-24]', () async {
      expect(await steps.mergeDriversRegistered(), isFalse);
      expect(await skillReconcileCodePrelude(steps, dirty: 'hold'), isNull);
      expect(
        e.toString(),
        contains(
          "merge drivers 'generated-newer-wins' / 'pubspec-lock-last-changed' not registered - registering.",
        ),
      );
      expect(await steps.mergeDriversRegistered(), isTrue);
      expect(
        f.out(f.base, [
          'config',
          '--global',
          'merge.generated-newer-wins.driver',
        ]),
        // buildkit's driver when the buildkit found knows it (1.103.0 on),
        // else the skills' Python driver.
        _buildkitHasL1(f.env)
            ? contains(':merge-driver generated-newer-wins %O %A %B %L %P')
            : contains('tom_generated_newer_wins.py'),
      );
      expect(
        f.out(f.base, ['config', '--global', 'core.attributesFile']),
        endsWith('tom_generated.gitattributes'),
      );
      f.git(f.base, [
        'config',
        '--global',
        '--unset',
        'merge.pubspec-lock-last-changed.driver',
      ]);
      final none = SkillRepoSteps(
        root: h,
        host: 'host1',
        git: steps.git,
        environment: f.env,
        skillsLib: p.join(f.base, 'no_lib'),
      );
      expect(await skillReconcileCodePrelude(none), 1);
      expect(e.toString(), contains('merge driver source missing'));
      expect(e.toString(), contains('could not register the merge drivers'));
    }, skip: codeSkip);

    test('BK-CSK-64: agree: the changes and the held repository listed, the '
        'summary, TOM_SKILL_JSON; exit 0 [2026-12-24]', () async {
      final code = await skillReconcileCodeEpilogue(
        steps,
        report(0, ch, he, [], hm),
        0,
        jsonFile: '/x/r.json',
      );
      expect(code, 0);
      expect('$o', contains('libs/lib: took in 1 commit'));
      expect('$e', contains('code/app: held'));
      expect('$o', contains('6 repositories; 1 change(s), 1 held, 0 failed'));
      expect('$o', contains('TOM_SKILL_JSON=/x/r.json'));
      expect('$o', contains('[step] tom_reconcile_code: ok — 1 change(s)'));
    }, skip: codeSkip);

    test('BK-CSK-67: on a peer the prelude runs no lock safety net: a '
        'modified application lock stays uncommitted; on the driver it is '
        'committed [2026-12-26]', () async {
      final app = p.join(h, 'code/app');
      f.git(f.base, [
        'config',
        '--global',
        'merge.generated-newer-wins.driver',
        'true',
      ]);
      f.git(f.base, [
        'config',
        '--global',
        'merge.pubspec-lock-last-changed.driver',
        'true',
      ]);
      File(p.join(app, 'tool/pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: tool\n');
      File(p.join(app, 'tool/bin/tool.dart'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('void main() {}\n');
      File(
        p.join(app, 'tool/.gitignore'),
      ).writeAsStringSync('!/pubspec.lock\n');
      File(
        p.join(app, 'tool/pubspec.lock'),
      ).writeAsStringSync('packages: {}\n');
      f.git(app, ['add', 'tool']);
      f.git(app, ['add', '-f', 'tool/pubspec.lock']);
      f.git(app, ['commit', '-q', '-m', 'an application']);
      File(
        p.join(app, 'tool/pubspec.lock'),
      ).writeAsStringSync('packages: {} # moved\n');
      final before = f.out(app, ['rev-parse', 'HEAD']);
      expect(
        await skillReconcileCodePrelude(
          steps,
          dirty: 'hold',
          lockSafetyNet: false,
        ),
        isNull,
      );
      expect(steps.lockCommits, isEmpty);
      expect(f.out(app, ['rev-parse', 'HEAD']), before);
      expect(
        f.out(app, ['status', '--porcelain']),
        contains('tool/pubspec.lock'),
      );
      expect(await skillReconcileCodePrelude(steps, dirty: 'hold'), isNull);
      expect(steps.lockCommits.map((c) => c.packages), ['tool']);
      expect(
        f.out(app, ['log', '-1', '--format=%s']),
        startsWith('Locks: refresh'),
      );
    }, skip: codeSkip);

    test('BK-CSK-65: disagree and garbage end with 1, not confirmed '
        '[2026-12-24]', () async {
      expect(
        await skillReconcileCodeEpilogue(steps, report(0, ch, he, [], hm), 1),
        1,
      );
      expect('$e', contains('does not agree'));
      expect(
        '$e',
        contains('the report says exit 0, the command ended with 1'),
      );
      expect(await skillReconcileCodeEpilogue(steps, 'buildkit crashed', 0), 1);
      expect('$e', contains('not one JSON document'));
    }, skip: codeSkip);

    test('BK-CSK-66: a decision (exit 3) hands over to the preflight; a '
        'failed repository ends with 1, named [2026-12-24]', () async {
      final decision = jsonEncode(
        (jsonDecode(report(3, [], [], [], [])) as Map<String, Object?>)
          ..['messages'] = [
            {
              'code': 'skill-decision',
              'level': 'needsYou',
              'repository': null,
              'finding': 'x',
              'state': 'Nothing was changed.',
            },
          ],
      );
      var asked = '';
      final code = await skillReconcileCodeEpilogue(
        steps,
        decision,
        3,
        preflight: (skill, mode) async {
          asked = '$skill $mode';
          return 3;
        },
      );
      expect(code, 3);
      expect(asked, 'tom_reconcile_code ask');
      expect('$o', contains('DECISION NEEDED (exit=3)'));
      expect(
        await skillReconcileCodeEpilogue(steps, report(1, [], [], fa, []), 1),
        1,
      );
      expect('$e', contains('FAILED forks/fork'));
      expect('$o', contains('1 repository(ies) failed'));
    }, skip: codeSkip);
  });
}
