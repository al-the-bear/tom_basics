/// The decision document of `:skill-dirty-work` (build_tom 04_wst2, area
/// `dirty`): the port of `dirty_work.py` (render / plan / record) compared
/// with the Python script byte for byte where the behaviour is unchanged,
/// the case `doc` of `fleet_fx_dirty_work_test.dart`, the classification of generated
/// files and the "commit as generated" offer (DP-part-hygiene-2).
///
/// Test IDs: BK-DWK-1..12.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_doc.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_kinds.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_scan.dart';

import 'helpers/skill_dirty_work_fixture.dart';

const _t = '\t';

/// The scan of the fixture test's case `doc` (old rows, no kind columns).
final _docScan = [
  'mac1${_t}DIRTY${_t}myroot${_t}tom_ai/d4rt${_t}generated$_t M${_t}3600${_t}lib/a.b.dart',
  'mac1${_t}DIRTY${_t}myroot${_t}tom_ai/d4rt${_t}modified$_t M${_t}900000${_t}lib/src/x.dart',
  'mac1${_t}GROUP${_t}myroot${_t}tom_ai/d4rt${_t}generated${_t}1${_t}3600${_t}fpgen',
  'mac1${_t}GROUP${_t}myroot${_t}tom_ai/d4rt${_t}modified${_t}1${_t}900000${_t}fpmod',
  'mac1${_t}UNKNOWN${_t}myroot${_t}scratch/clone',
  'mac1${_t}SCANNED${_t}12',
  'linux1${_t}DIRTY${_t}myroot${_t}myroot${_t}secret$_t??${_t}200000$_t.env',
  'linux1${_t}GROUP${_t}myroot${_t}myroot${_t}secret${_t}1${_t}200000${_t}fpsec',
  'linux1${_t}SCANNED${_t}12',
].join('\n');

/// A larger scan: every age band, a group of more than 40 files, a pipe in
/// a path, a deletion, a host that scanned clean.
String _bigScan() {
  final rows = <String>[];
  for (var i = 0; i < 45; i++) {
    rows.add(
      'h1${_t}DIRTY${_t}r${_t}libs/x${_t}new$_t??$_t${i * 997 + 30}${_t}f$i.txt',
    );
  }
  rows.addAll([
    'h1${_t}GROUP${_t}r${_t}libs/x${_t}new${_t}45${_t}30${_t}fpnew',
    'h1${_t}DIRTY${_t}r${_t}libs/x${_t}modified$_t D$_t-1${_t}gone.txt',
    'h1${_t}DIRTY${_t}r${_t}libs/x${_t}modified$_t M${_t}150${_t}a|b.txt',
    'h1${_t}GROUP${_t}r${_t}libs/x${_t}modified${_t}2${_t}150${_t}fpm',
    'h1${_t}DIRTY${_t}r${_t}up/y${_t}modified$_t M${_t}700000${_t}README.md',
    'h1${_t}GROUP${_t}r${_t}up/y${_t}modified${_t}1${_t}700000${_t}fpy',
    'h1${_t}DIRTY${_t}r${_t}r${_t}generated$_t M${_t}200000${_t}pubspec.lock',
    'h1${_t}GROUP${_t}r${_t}r${_t}generated${_t}1${_t}200000${_t}fpg',
    'h1${_t}DIRTY${_t}r${_t}r${_t}modified$_t M${_t}5400${_t}b.dart',
    'h1${_t}GROUP${_t}r${_t}r${_t}modified${_t}1${_t}5400${_t}fpb',
    'h1${_t}SCANNED${_t}4',
    'h2${_t}SCANNED${_t}3',
  ]);
  return rows.join('\n');
}

late Directory tmp;

String _file(String name, String text) {
  final f = File(p.join(tmp.path, name))..writeAsStringSync(text);
  return f.path;
}

ProcessResult _py(List<String> args) => Process.runSync('python3', [
  p.join(dwSkills!, '_lib', 'dirty_work.py'),
  ...args,
]);

const _now = 2000000000;

/// The Dart render of [scanFile] as `render --now <_now>` writes it.
String _dartRender(
  String scanFile, {
  String skill = 'test',
  String tool = 'tom_dirty_work',
  List<String> notScanned = const [],
}) => dwRender(
  dwReadScan(File(scanFile).readAsStringSync()),
  scanName: scanFile.split('/').last,
  skill: skill,
  tool: tool,
  notScanned: [for (final n in notScanned) dwNotScanned(n)],
  now: DateTime.fromMillisecondsSinceEpoch(_now * 1000),
);

String _pyRender(
  String scanFile, {
  String skill = 'test',
  List<String> extra = const [],
}) {
  final out = p.join(tmp.path, 'py.md');
  final r = _py([
    'render',
    '--scan',
    scanFile,
    '--out',
    out,
    '--skill',
    skill,
    '--now',
    '$_now',
    ...extra,
  ]);
  expect(r.exitCode, 0, reason: '${r.stderr}');
  return File(out).readAsStringSync();
}

final _pySkip = dwSkip ?? (dwPython ? null : 'python3 is not available');

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_dwk_doc_');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('render', () {
    test('BK-DWK-1: the case doc: a question per group and per repository '
        'with several groups, no commit for a secret-like path, the host '
        'not scanned and the unknown repository named [2026-12-24]', () {
      final scan = _file('scan.tsv', _docScan);
      final doc = _dartRender(scan, notScanned: ['linux2=offline']);
      expect(doc, contains('❓ DW-'));
      expect(doc, contains('❓ DWR-'));
      expect(doc, contains('linux2 (offline)'));
      expect(doc, contains('mac1: `scratch/clone`'));
      expect(doc, contains('`tom_dirty_work --apply`'));
      final secret = RegExp(r'dw: id=(DW-\d+) [^\n]*group=secret')
          .firstMatch(doc)![1]!;
      final block = doc.substring(doc.indexOf('❓ $secret '));
      final options = block.substring(0, block.indexOf('> **Answer'));
      expect(options, isNot(contains('> - (a)')));
    });

    test(
      'BK-DWK-2: byte for byte as dirty_work.py render (old rows, every '
      'age band, more than 40 rows, deletions, not-scanned hosts) '
      '[2026-12-24]',
      skip: _pySkip,
      () {
        final scan = _file('scan.tsv', _docScan);
        expect(
          _dartRender(scan, notScanned: ['linux2=offline', 'win1']),
          _pyRender(
            scan,
            extra: [
              '--tool',
              'tom_dirty_work',
              '--not-scanned',
              'linux2=offline',
              '--not-scanned',
              'win1',
            ],
          ),
        );
        final big = _file('big.tsv', _bigScan());
        expect(
          _dartRender(big, skill: 'tom_x'),
          _pyRender(big, skill: 'tom_x'),
        );
        final empty = _file('empty.tsv', 'h1${_t}SCANNED${_t}3\n');
        expect(_dartRender(empty), _pyRender(empty));
      },
    );

    test('BK-DWK-3: human ages round as Python does (halves to even) '
        '[2026-12-24]', () {
      expect(dwHumanAge(-1), 'no date (deleted)');
      expect(dwHumanAge(89), 'just now');
      expect(dwHumanAge(150), '2 min'); // 2.5 → 2
      expect(dwHumanAge(210), '4 min'); // 3.5 → 4
      expect(dwHumanAge(5400), '2 h'); // 1.5 → 2
      expect(dwHumanAge(9000), '2 h'); // 2.5 → 2
      expect(dwHumanAge(2 * 86400), '2 days');
      expect(dwHumanAge(216000), '2 days'); // 2.5 → 2
    });

    test('BK-DWK-4: recommendations by age and kind [2026-12-24]', () {
      expect(dwRecommend('secret', 9e6.toInt(), 'h', 'r').letter, 'c');
      expect(dwRecommend('modified', -1, 'h', 'r').letter, 'c');
      expect(dwRecommend('modified', 3600, 'h', 'r').letter, 'c');
      expect(dwRecommend('generated', 200000, 'h', 'r').letter, 'b');
      final stale = dwRecommend('new', dwStale, 'mac1', 'tom_ai/d4rt');
      expect(stale.letter, 'a');
      expect(
        stale.message,
        'chore(d4rt): commit new work left uncommitted on mac1',
      );
      expect(dwRecommend('new', dwStale - 1, 'h', 'r').letter, 'c');
      final gen = dwRecommend(
        'generated',
        200000,
        'h',
        'r',
        asGeneratedMessage: 'm',
      );
      expect((gen.letter, gen.message), ('a', 'm'));
      expect(
        dwRecommend('generated', 60, 'h', 'r', asGeneratedMessage: 'm').letter,
        'c',
        reason: 'a session is probably still at it',
      );
    });
  });

  group('the rules for pull and reconcile (repo_skills.md § 2.4)', () {
    final rulesScan =
        'peer1\tCONFLICT\tlibs/lib\tg.txt\t${'a' * 40}\t${'b' * 40}\t${'c' * 40}\n'
        'peer1\tCONFLICT\tlibs/lib\th|x.txt\t${'a' * 40}\t${'b' * 40}\t${'c' * 40}\n'
        'peer1\tUNPUSHED\troot\tcode/app\t${'d' * 40}\tlocal g | a pipe\n'
        'peer1\tUNPUSHED\troot\tcode/app\t${'e' * 40}\tolder\n'
        'peer1\tARTEFACT\troot\tcode/app\t M\tlib/app.versioner.dart\n'
        'peer1\tDIRTY\troot\tcode/app\tmodified\t M\t100\tREADME.md\n'
        'peer1\tGROUP\troot\tcode/app\tmodified\t1\t100\tfeedbeef\n'
        'peer1\tSCANNED\t4\n'
        'peer2\tUNPUSHED\troot\troot\t${'f' * 40}\troot work\n'
        'peer2\tSCANNED\t4\n';

    test(
      'BK-DWK-34: conflicts (DWC), unpushed commits (DWU) and peer '
      'artefacts are rendered byte for byte as dirty_work.py [2026-12-27]',
      skip: _pySkip,
      () {
        final scan = _file('rules.tsv', rulesScan);
        final doc = _dartRender(scan, skill: 'tom_pull_code');
        expect(doc, _pyRender(scan, skill: 'tom_pull_code'));
        expect(doc, contains('❓ DWC-1 — peer1 · libs/lib · conflict:'));
        expect(doc, contains('❓ DWU-2 — peer2 · root · unpushed commits:'));
        expect(doc, contains('peer1 (1)'));
        final conflictOnly = _file(
          'conflict.tsv',
          'h1\tCONFLICT\tlibs/lib\tg.txt\t${'a' * 40}\t${'b' * 40}\t\n',
        );
        expect(_dartRender(conflictOnly), _pyRender(conflictOnly));
      },
    );

    test(
      'BK-DWK-35: the answers to DWC / DWU become the actions dirty_work.py '
      'plan gives them [2026-12-27]',
      skip: _pySkip,
      () {
        final scan = _file('rules.tsv', rulesScan);
        var text = _dartRender(scan, skill: 'tom_pull_code');
        String answer(String t, String qid, String a) {
          final i = t.indexOf('❓ $qid ');
          final j = t.indexOf('> **Answer:**', i);
          return '${t.substring(0, j)}> **Answer:** $a${t.substring(j + 13)}';
        }

        text = answer(text, 'DWC-1', '(a)');
        text = answer(text, 'DWU-1', '(a)');
        final doc = _file('doc.md', text);
        for (final mode in ['leave', 'recommended']) {
          final dart = dwPlan(text, unanswered: mode);
          expect(dart.errors, isEmpty);
          final py = _py(['plan', '--doc', doc, '--unanswered', mode]);
          expect(py.exitCode, 0, reason: '${py.stderr}');
          expect(
            [for (final r in dart.rows) r.toTsv()].join('\n'),
            '${py.stdout}'.trimRight(),
          );
        }
        final plan = dwPlan(text);
        String actionOf(String qid) =>
            plan.rows.firstWhere((r) => r.qid == qid).action;
        expect(actionOf('DWC-1'), 'conflict-theirs');
        expect(actionOf('DWU-1'), 'push');
        expect(actionOf('DWU-2'), 'leave');
        final bad = answer(text, 'DWU-2', '(c)');
        expect(
          dwPlan(bad).errors,
          contains(contains('DWU-2: (c) is not an option')),
        );
      },
    );
  });

  group('plan and record', () {
    test('BK-DWK-5: the answers become the right actions, as dirty_work.py '
        'plan answers them [2026-12-24]', () {
      final scan = _file('scan.tsv', _docScan);
      final doc = _file('doc.md', _dartRender(scan));
      expect(
        dwAnswer(doc, 'tom_ai/d4rt', 'modified', '(a) fix: x.dart edge case'),
        isTrue,
      );
      final plan = dwPlan(File(doc).readAsStringSync());
      expect(plan.errors, isEmpty);
      final byGroup = {for (final r in plan.rows) r.group: r};
      expect(byGroup['modified']!.action, 'commit');
      expect(byGroup['modified']!.message, 'fix: x.dart edge case');
      expect(byGroup['generated']!.action, 'leave');
      expect(byGroup['secret']!.action, 'leave');
      final rec = dwPlan(
        File(doc).readAsStringSync(),
        unanswered: 'recommended',
      );
      expect(
        {for (final r in rec.rows) r.group: r.action}['generated'],
        'leave',
        reason: 'changed an hour ago: its recommendation is (c)',
      );
      if (_pySkip == null) {
        for (final mode in ['leave', 'recommended']) {
          final r = _py(['plan', '--doc', doc, '--unanswered', mode]);
          expect(r.exitCode, 0);
          final dart = dwPlan(File(doc).readAsStringSync(), unanswered: mode);
          expect(
            dart.rows.map((x) => '${x.toTsv()}\n').join(),
            '${r.stdout}',
            reason: 'plan --unanswered $mode',
          );
        }
      }
    });

    test('BK-DWK-6: answers by word, by repo, malformed ones and a commit '
        'of a secret group refused [2026-12-24]', () {
      expect(dwParseAnswer(''), (null, ''));
      expect(dwParseAnswer('commit: feat: x'), ('a', 'feat: x'));
      expect(dwParseAnswer('stash'), ('b', ''));
      expect(dwParseAnswer('**(b)**'), ('b', ''));
      expect(dwParseAnswer('(a) `fix: y`'), ('a', 'fix: y'));
      expect(dwParseAnswer('decide per group'), ('d', ''));
      expect(() => dwParseAnswer('maybe later'), throwsA(isA<DwAnswerError>()));

      final scan = _file('scan.tsv', _docScan);
      final doc = _file('doc.md', _dartRender(scan));
      // The repo question of tom_ai/d4rt covers its unanswered groups.
      final fixed = File(doc).readAsStringSync().replaceFirstMapped(
        RegExp(r'(❓ DWR-1 [^\n]*\n(?:>[^\n]*\n)*?)> \*\*Answer:\*\*'),
        (m) => '${m[1]}> **Answer:** (a) chore: both',
      );
      final plan = dwPlan(fixed);
      expect(plan.errors, isEmpty);
      expect(
        {for (final r in plan.rows) r.group: '${r.action} ${r.message}'},
        {
          'generated': 'commit chore: both',
          'modified': 'commit chore: both',
          'secret': 'leave ',
        },
      );
      dwAnswer(doc, 'myroot', 'secret', '(a)');
      final bad = dwPlan(File(doc).readAsStringSync());
      expect(bad.rows, isEmpty);
      expect(
        bad.errors.single,
        contains('secret-like paths are never committed'),
      );
      dwAnswer(doc, 'myroot', 'secret', 'whenever');
      final unreadable = dwPlan(File(doc).readAsStringSync());
      expect(unreadable.errors.single, contains("cannot read 'whenever'"));
    });

    test('BK-DWK-7: record appends the results table as dirty_work.py '
        'record does (the date line aside) [2026-12-24]', () {
      final results = [
        [
          'DW-1',
          'h',
          'libs/lib',
          'modified',
          'commit',
          'ok',
          'committed 1 path(s) as abc',
        ],
        ['DW-2', 'h', 'a|b', 'new', 'leave', 'ok'],
      ];
      final dart = _file('dart.md', 'x\n');
      dwRecord(dart, results, now: DateTime(2026, 12, 24, 10, 5));
      final text = File(dart).readAsStringSync();
      expect(text, contains('## Applied - 2026-12-24 10:05'));
      expect(text, contains(r'| DW-2 | h | a\|b | new | leave | ok |  |'));
      if (_pySkip == null) {
        final py = _file('py.md', 'x\n');
        final tsv = _file(
          'r.tsv',
          results.map((r) => '${r.join('\t')}\n').join(),
        );
        expect(_py(['record', '--doc', py, '--results', tsv]).exitCode, 0);
        String mask(String s) =>
            s.replaceAll(RegExp(r'Applied - [0-9: -]+'), 'Applied - X');
        expect(mask(text), mask(File(py).readAsStringSync()));
      }
    });
  });

  group('generated files', () {
    test('BK-DWK-8: the kinds follow the model table: kind and writing '
        'step, a check where the rule has one [2026-12-24]', () {
      expect(dwDefaultKindOf('lib/a.b.dart')!.id, 'd4rt-bridge');
      expect(dwDefaultKindOf('lib/a.b.dart')!.hasFreshnessCheck, isTrue);
      expect(
        dwDefaultKindOf('lib/x.reflection_segment.dart')!.step,
        'buildkit :reflectiongenerator',
      );
      expect(
        dwDefaultKindOf('lib/version.versioner.dart')!.hasFreshnessCheck,
        isFalse,
      );
      expect(dwDefaultKindOf('app/pubspec.lock')!.id, 'pub-lock');
      expect(
        dwDefaultKindOf('macos/Flutter/GeneratedPluginRegistrant.swift')!.id,
        'plugin-registrant',
      );
      expect(dwDefaultKindOf(r'ios\Podfile.lock')!.id, 'podfile-lock');
      expect(dwDefaultKindOf('lib/src/x.dart'), isNull);
      expect(dwKindById('npm-lock')!.step, 'npm install');
    });

    test(
      'BK-DWK-9: classification — a confirmed file stays generated, a '
      'file the check does not confirm is modified, a kind without a '
      'check is generated unchecked, a secret stays secret [2026-12-24]',
      () async {
        final asked = <List<String>>[];
        final c = DwClassifier(
          freshness: (root, repo, files) async {
            asked.add([for (final f in files) f.path]);
            return {'lib/ok.b.dart'};
          },
        );
        final groups = await dwClassify(tmp.path, tmp.path, [
          ' M lib/ok.b.dart',
          ' M lib/edited.b.dart',
          ' M lib/version.versioner.dart',
          '?? .env',
          '?? notes.txt',
          ' M lib/src/x.dart',
        ], c);
        expect(asked, [
          ['lib/ok.b.dart', 'lib/edited.b.dart'],
        ], reason: 'one check per repository, only checked kinds');
        String desc(DwFile f) => '${f.path}:${f.kind?.id ?? '-'}:${f.fresh}';
        expect(groups['generated']!.map(desc), [
          'lib/version.versioner.dart:versioner:unchecked',
          'lib/ok.b.dart:d4rt-bridge:confirmed',
        ]);
        expect(groups['modified']!.map(desc), [
          'lib/src/x.dart:-:-',
          'lib/edited.b.dart:d4rt-bridge:stale',
        ]);
        expect(groups['secret']!.map(desc), ['.env:-:-']);
        expect(groups['new']!.map(desc), ['notes.txt:-:-']);
      },
    );

    String kindedScan({required bool allConfirmed}) => [
      'h1${_t}DIRTY${_t}r${_t}tom_ai/d4rt${_t}generated$_t M${_t}200000${_t}lib/a.b.dart${_t}d4rt-bridge${_t}buildkit :d4rtgen${_t}confirmed',
      if (allConfirmed)
        'h1${_t}DIRTY${_t}r${_t}tom_ai/d4rt${_t}generated$_t M${_t}300000${_t}lib/a.reflection.dart${_t}reflection${_t}buildkit :reflectiongenerator${_t}confirmed'
      else
        'h1${_t}DIRTY${_t}r${_t}tom_ai/d4rt${_t}generated$_t M${_t}300000${_t}lib/version.versioner.dart${_t}versioner${_t}buildkit :versioner${_t}unchecked',
      'h1${_t}GROUP${_t}r${_t}tom_ai/d4rt${_t}generated${_t}2${_t}200000${_t}fpg$_t${allConfirmed ? 'yes' : 'no'}',
      'h1${_t}DIRTY${_t}r${_t}tom_ai/d4rt${_t}modified$_t M${_t}200000${_t}lib/hand.b.dart${_t}d4rt-bridge${_t}buildkit :d4rtgen${_t}stale',
      'h1${_t}GROUP${_t}r${_t}tom_ai/d4rt${_t}modified${_t}1${_t}200000${_t}fpm$_t-',
      'h1${_t}SCANNED${_t}2',
    ].join('\n');

    test('BK-DWK-10: "commit as generated" is offered when the check '
        'confirms every file; the message names the writing steps; (a) '
        'alone commits with it [2026-12-24]', () {
      final doc = _file(
        'doc.md',
        _dartRender(_file('k.tsv', kindedScan(allConfirmed: true))),
      );
      final text = File(doc).readAsStringSync();
      const msg =
          'chore(d4rt): commit generated files on h1 (written by buildkit '
          ':d4rtgen, buildkit :reflectiongenerator)';
      expect(
        text,
        contains(
          '**(a)** commit them as generated - one commit by '
          'path with the message `$msg`',
        ),
      );
      expect(
        text,
        contains('| Status | Changed | Path | Kind | Written by | Freshness |'),
      );
      expect(
        text,
        contains('`d4rt-bridge` | `buildkit :d4rtgen` | confirmed |'),
      );
      expect(text, contains('a hand edit is never committed as generated'));
      expect(
        text,
        contains('`d4rt-bridge` | `buildkit :d4rtgen` | fails the check |'),
      );
      dwAnswer(doc, 'tom_ai/d4rt', 'generated', '(a)');
      final plan = dwPlan(File(doc).readAsStringSync());
      final gen = plan.rows.firstWhere((r) => r.group == 'generated');
      expect((gen.action, gen.message), ('commit', msg));
      expect(
        dwGeneratedMessage('a/b', 'h', ['s1', 's2', 's1']),
        'chore(b): commit generated files on h (written by s1, s2)',
      );
    });

    test('BK-DWK-11: a group with a file without a check is NOT offered '
        '"commit as generated" [2026-12-24]', () {
      final text = _dartRender(_file('k.tsv', kindedScan(allConfirmed: false)));
      expect(text, isNot(contains('commit them as generated')));
      expect(
        text,
        contains(
          '*Commit as generated* is not offered: no '
          'freshness check confirms `versioner`',
        ),
      );
      expect(
        text,
        contains('**(b)** stash them'),
        reason:
            'the old '
            'recommendation for generated output',
      );
    });

    test('BK-DWK-12: the package of a file is the nearest pubspec.yaml '
        'inside the repository [2026-12-24]', () {
      final repo = Directory(p.join(tmp.path, 'repo'))..createSync();
      File(p.join(repo.path, 'pkg', 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: pkg\n');
      final file = p.join(repo.path, 'pkg', 'lib', 'a.b.dart');
      expect(dwPackageOf(repo.path, file), p.join(repo.path, 'pkg'));
      expect(
        dwPackageOf(repo.path, p.join(repo.path, 'x', 'y.b.dart')),
        isNull,
      );
    });
  });
}
