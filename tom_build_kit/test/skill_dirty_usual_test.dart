/// The usual rules of the dirty work (the root's `repo_skills.md` § 2.5,
/// al_the_bear dirtyusual1): rule 1 (never-tracked folders: left out of the
/// scan, repaired in the repository's `.gitignore`), rule 3 (stamp-only
/// changes), rule 4 (the owner of a group: an in-progress todo or a lease),
/// and the table-first decision document with DW-0 - the Dart port compared
/// with `dirty_work.py` byte for byte.
///
/// Test IDs: BK-DWU-1..8.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart' show BuildArtefacts;
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_doc.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_usual.dart';
import 'package:tom_build_kit/src/v2/ws/ws_common.dart';

import 'helpers/skill_dirty_work_fixture.dart';

const _t = '\t';
const _now = 2000000000;

/// One owned group, one group no rule covers, an ignored folder, a stamp.
final _usualScan = [
  'mac1${_t}DIRTY${_t}myroot${_t}tom_ai/d4rt${_t}modified$_t M${_t}900${_t}lib/src/x.dart',
  'mac1${_t}GROUP${_t}myroot${_t}tom_ai/d4rt${_t}modified${_t}1${_t}900${_t}fpmod',
  'mac1${_t}OWNER${_t}myroot${_t}tom_ai/d4rt${_t}modified${_t}q/t1_abcd-x (todo)',
  'mac1${_t}DIRTY${_t}myroot${_t}tom_ai/kit${_t}new$_t??${_t}900${_t}notes.txt',
  'mac1${_t}GROUP${_t}myroot${_t}tom_ai/kit${_t}new${_t}1${_t}900${_t}fpnew',
  'mac1${_t}IGNORED${_t}myroot${_t}tom_ai/kit${_t}testlog/${_t}4',
  'mac1${_t}STAMP${_t}myroot${_t}myroot$_t.tom/json-schema/ai/.generated-by',
  'mac1${_t}SCANNED${_t}3',
].join('\n');

late Directory tmp;

final _pySkip = dwSkip ?? (dwPython ? null : 'python3 is not available');

String _file(String name, String text) {
  final f = File(p.join(tmp.path, name))..writeAsStringSync(text);
  return f.path;
}

String _dartRender(String scanFile) => dwRender(
  dwReadScan(File(scanFile).readAsStringSync()),
  scanName: p.basename(scanFile),
  skill: 'test',
  tool: 'tom_dirty_work',
  notScanned: const [],
  now: DateTime.fromMillisecondsSinceEpoch(_now * 1000),
);

ProcessResult _py(List<String> args) => Process.runSync('python3', [
  p.join(dwSkills!, '_lib', 'dirty_work.py'),
  ...args,
]);

/// A git environment that reads no configuration of this machine.
Map<String, String> get _gitEnv => {
  'GIT_CONFIG_NOSYSTEM': '1',
  'GIT_CONFIG_GLOBAL': p.join(tmp.path, 'gitconfig'),
  'GIT_AUTHOR_NAME': 'test',
  'GIT_AUTHOR_EMAIL': 'test@example.invalid',
  'GIT_COMMITTER_NAME': 'test',
  'GIT_COMMITTER_EMAIL': 'test@example.invalid',
};

String _git(String dir, List<String> args) {
  final r = Process.runSync('git', ['-C', dir, ...args], environment: _gitEnv);
  expect(r.exitCode, 0, reason: 'git ${args.join(' ')}: ${r.stderr}');
  return '${r.stdout}'.trimRight();
}

/// A repository with one commit holding [files].
String _repo(String name, Map<String, String> files) {
  final dir = Directory(p.join(tmp.path, name))..createSync(recursive: true);
  _git(dir.path, ['init', '-q', '-b', 'main']);
  files.forEach((path, text) {
    File(p.join(dir.path, path))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
  });
  _git(dir.path, ['add', '-A']);
  _git(dir.path, ['commit', '-qm', 'start']);
  return dir.path;
}

List<String> _porcelain(String dir) => [
  for (final l in _git(dir, [
    'status',
    '--porcelain',
    '--untracked-files=all',
  ]).split('\n'))
    if (l.isNotEmpty) l,
];

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_dwu_');
    File(p.join(tmp.path, 'gitconfig')).writeAsStringSync('');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('the document', () {
    test('BK-DWU-1: the proposal table first, the owned group left for its '
        'todo, the ownerless row NOT COVERED, DW-0, the ignored and stamp '
        'bullets [2027-01-01]', () {
      final doc = _dartRender(_file('scan.tsv', _usualScan));
      final table = doc.indexOf('| Rule | Host |');
      expect(table, greaterThan(0));
      expect(doc.indexOf('❓ DW-0 '), greaterThan(table));
      expect(
        doc.indexOf('❓ DW-0 '),
        lessThan(doc.indexOf('❓ DW-1 ')),
        reason: 'DW-0 stands above the per-group questions',
      );
      expect(
        doc,
        contains(
          "| 4 - a running todo's work | mac1 | `myroot › tom_ai/d4rt` |",
        ),
      );
      expect(doc, contains('(c) leave for q/t1_abcd-x (todo) |'));
      expect(
        doc,
        contains(
          '| **⚠️ NOT COVERED - decide** | mac1 | `myroot › tom_ai/kit` |',
        ),
      );
      expect(doc, contains('**1 row(s) NOT COVERED by the rules**'));
      expect(doc, contains('`tom_ai/kit` testlog/ (4 file(s))'));
      expect(doc, contains('`myroot` .tom/json-schema/ai/.generated-by'));
    });

    test(
      'BK-DWU-2: byte for byte as dirty_work.py render with OWNER, IGNORED '
      'and STAMP rows [2027-01-01]',
      skip: _pySkip,
      () {
        final scan = _file('scan.tsv', _usualScan);
        final out = p.join(tmp.path, 'py.md');
        final r = _py([
          'render',
          '--scan',
          scan,
          '--out',
          out,
          '--skill',
          'test',
          '--tool',
          'tom_dirty_work',
          '--now',
          '$_now',
        ]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        expect(_dartRender(scan), File(out).readAsStringSync());
      },
    );

    test('BK-DWU-3: dwCovered is false with a row no rule covers and true '
        'when every group is owned; its lines as `dirty_work.py covered` '
        'prints them [2027-01-01]', () {
      final mixed = _file('mixed.tsv', _usualScan);
      final owned = _file(
        'owned.tsv',
        _usualScan
            .split('\n')
            .where((l) => !l.contains('tom_ai/kit'))
            .join('\n'),
      );
      final a = dwCovered(dwReadScan(File(mixed).readAsStringSync()));
      expect(a.covered, isFalse);
      expect(
        a.lines.where((l) => l.startsWith('NOT COVERED')).single,
        contains('myroot › tom_ai/kit'),
      );
      final b = dwCovered(dwReadScan(File(owned).readAsStringSync()));
      expect(b.covered, isTrue);
      if (_pySkip == null) {
        for (final (file, code, lines) in [
          (mixed, 1, a.lines),
          (owned, 0, b.lines),
        ]) {
          final r = _py(['covered', '--scan', file]);
          expect(r.exitCode, code);
          expect('${r.stdout}', lines.map((l) => '$l\n').join());
        }
      }
    });

    test('BK-DWU-4: DW-0 (a) gives every group its proposal - the owned one '
        'left -, as dirty_work.py plans it; an unreadable DW-0 is an error '
        '[2027-01-01]', () {
      final scan = _file('scan.tsv', _usualScan);
      final text = _dartRender(scan).replaceFirstMapped(
        RegExp(r'(❓ DW-0 [\s\S]*?> \*\*Answer:\*\*)'),
        (m) => '${m[1]} (a)',
      );
      final doc = _file('doc.md', text);
      final plan = dwPlan(text);
      expect(plan.errors, isEmpty);
      final byRepo = {for (final r in plan.rows) r.repo: r.action};
      expect(byRepo['tom_ai/d4rt'], 'leave');
      if (_pySkip == null) {
        final r = _py(['plan', '--doc', doc, '--unanswered', 'leave']);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        expect(plan.rows.map((x) => '${x.toTsv()}\n').join(), '${r.stdout}');
      }
      final bad = text.replaceFirst('> **Answer:** (a)', '> **Answer:** (q)');
      expect(dwPlan(bad).errors, isNotEmpty);
    });
  });

  group('the scan', () {
    test('BK-DWU-5: rule 1 leaves untracked files of a never-tracked folder '
        'out, rule 3 a stamp-only .generated-by; a real change stays '
        '[2027-01-01]', () async {
      final repo = _repo('r', {
        'README.md': 'a\n',
        'pkg/.tom/.generated-by': '{"build": "1", "schemas": 2}\n',
        'pkg/.tom2/.generated-by': '{"build": "1", "schemas": 2}\n',
      });
      File(p.join(repo, 'pkg/testlog/run.csv'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('x\n');
      File(p.join(repo, 'pkg/.tom/.generated-by'))
          .writeAsStringSync('{"build": "2", "schemas": 2}\n');
      File(p.join(repo, 'pkg/.tom2/.generated-by'))
          .writeAsStringSync('{"build": "2", "schemas": 3}\n');
      File(p.join(repo, 'README.md')).writeAsStringSync('b\n');
      final f = await skillUsualFilter(
        WsGit(repo, _gitEnv),
        _porcelain(repo),
        BuildArtefacts.builtIn,
      );
      expect(f.ignored.keys, ['pkg/testlog/']);
      expect(f.ignoredNames, {'testlog'});
      expect(f.stamps, ['pkg/.tom/.generated-by']);
      expect(f.kept.map(skillPorcelainPathOf).toSet(), {
        'README.md',
        'pkg/.tom2/.generated-by',
      });
    });

    test('BK-DWU-6: the repair adds the folder to the .gitignore in a commit '
        'of its own (a new one too); a dry run says it would; a modified '
        '.gitignore holds it '
        '[2027-01-01]', () async {
      final repo = _repo('r', {'.gitignore': '/x\n', 'a.txt': 'a\n'});
      File(p.join(repo, 'a.txt')).writeAsStringSync('b\n');
      final dry = await skillRepairNeverTracked(
        repo,
        'r',
        {'testlog'},
        dryRun: true,
        env: _gitEnv,
      );
      expect(dry, 'WOULDREPAIR r\t-\ttestlog/');
      final line = await skillRepairNeverTracked(repo, 'r', {
        'testlog',
      }, env: _gitEnv);
      expect(line, startsWith('REPAIRED r\t'));
      expect(
        File(p.join(repo, '.gitignore')).readAsLinesSync(),
        contains('testlog/'),
      );
      expect(
        _git(repo, ['log', '-1', '--format=%s']),
        'gitignore testlog/ (the usual rules)',
      );
      expect(
        _git(repo, ['show', '--name-only', '--format=', 'HEAD']),
        '.gitignore',
      );
      expect(_porcelain(repo), [' M a.txt'], reason: 'nothing else committed');
      expect(
        await skillRepairNeverTracked(repo, 'r', {'testlog'}, env: _gitEnv),
        isNull,
        reason: 'nothing missing any more',
      );
      File(p.join(repo, '.gitignore'))
          .writeAsStringSync('/x\ntestlog/\n# mine\n');
      final held = await skillRepairNeverTracked(repo, 'r', {
        'build',
      }, env: _gitEnv);
      expect(held, startsWith('REPAIRHELD r\tbuild/\t'));
      // A repository without a .gitignore gets one, committed alone.
      final bare = _repo('bare', {'a.txt': 'a\n'});
      final made = await skillRepairNeverTracked(bare, 'bare', {
        'testlog',
      }, env: _gitEnv);
      expect(made, startsWith('REPAIRED bare\t'));
      expect(
        _git(bare, ['show', '--name-only', '--format=', 'HEAD']),
        '.gitignore',
      );
      expect(_porcelain(bare), isEmpty);
    });

    test('BK-DWU-7: an in-progress todo owns the groups of the package it '
        'names; a group with one unowned file has no owner; other statuses '
        'and the archived files claim nothing [2027-01-01]', () {
      final ai = Directory(p.join(tmp.path, 'ai', 'quests', 'q'))
        ..createSync(recursive: true);
      File(p.join(ai.path, 'todos.q.todo.yaml')).writeAsStringSync('''
todos:
  - id: t1_abcd-x
    status: in-progress
    scope:
      projects: [lib_one]
  - id: t2_abcd-y
    status: not-started
    scope:
      project: other
''');
      File(p.join(ai.path, 'todos-archived.q.todo.yaml')).writeAsStringSync('''
todos:
  - id: t3_abcd-z
    status: in-progress
    scope:
      project: other
''');
      final repo = _repo('r', {
        'packages/one/pubspec.yaml': 'name: lib_one\n',
        'packages/two/pubspec.yaml': 'name: other\n',
      });
      final claims = SkillClaims(
        SkillClaims.todoClaims(p.join(tmp.path, 'ai')),
      );
      expect(
        claims.groupOwner(repo, null, ['packages/one/lib/a.dart']),
        'q/t1_abcd-x (todo)',
      );
      expect(
        claims.groupOwner(repo, null, [
          'packages/one/lib/a.dart',
          'packages/two/lib/b.dart',
        ]),
        isNull,
      );
      expect(
        claims.groupOwner(repo, null, ['packages/two/lib/b.dart']),
        isNull,
      );
    });

    test('BK-DWU-8: a lease of this host renewed within 30 minutes owns its '
        'resources; another host\'s or a stale one does not [2027-01-01]', () {
      final now = DateTime.utc(2027, 1, 1, 12);
      final claims = SkillClaims(
        SkillClaims.leaseClaims(
          [
            {
              'resources': ['git://github.com/o/r#pkg/'],
              'holder': {'machine': 'mbp.local', 'quest': 'q', 'todo': 't1'},
              'renewedAt': now
                  .subtract(const Duration(minutes: 5))
                  .toIso8601String(),
            },
            {
              'resources': ['git://github.com/o/r#other/'],
              'holder': {'machine': 'bigbeast', 'quest': 'q', 'todo': 't2'},
              'renewedAt': now.toIso8601String(),
            },
            {
              'resources': ['git://github.com/o/r#old/'],
              'holder': {'machine': 'mbp', 'quest': 'q', 'todo': 't3'},
              'renewedAt': now
                  .subtract(const Duration(minutes: 45))
                  .toIso8601String(),
            },
          ],
          machine: 'mbp',
          now: now,
        ),
      );
      final key = skillRepoKey('git@github.com:o/r.git');
      expect(key, 'github.com/o/r');
      expect(claims.groupOwner('/x', key, ['pkg/a.dart']), 'q/t1 (lease)');
      expect(claims.groupOwner('/x', key, ['other/a.dart']), isNull);
      expect(claims.groupOwner('/x', key, ['old/a.dart']), isNull);
      expect(
        claims.groupOwner('/x', 'github.com/o/elsewhere', ['pkg/a.dart']),
        isNull,
      );
    });
  });
}

/// The path of a porcelain line (`XY path`).
String skillPorcelainPathOf(String line) => line.substring(3);
