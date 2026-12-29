/// `buildkit :skill-dirty-work` (build_tom 04_wst2, area `dirty`): the
/// cases of `.claude/skills/_lib/fixtures/test_dirty_work.sh` on the
/// fixture fleet of `make_fixture_repos.sh` (one host each, the REAL
/// command in-process), the scan's rows against `:skill-dirty-scan --rows`,
/// the public preflight API and the "commit as generated" offer end to end.
///
/// Test IDs: BK-DWK-20..33.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_commands.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_scan.dart';

import 'helpers/skill_dirty_work_fixture.dart';

/// No freshness check may run in these cases unless a case gives one.
final _noCheck = DwClassifier(
  freshness: (root, repo, files) async =>
      throw StateError('no freshness check expected: $files'),
);

void main() {
  late DwFixture f;
  setUp(() {
    if (dwSkip == null) f = DwFixture.build();
  });
  tearDown(() {
    if (dwSkip == null) f.dispose();
  });
  String h(String rel) => p.join(f.host, rel);

  Future<String> scan({DwClassifier? classifier}) async {
    final r = await f.bk(['--scan'], classifier: classifier ?? _noCheck);
    expect(r.exit, 0, reason: r.err);
    return r.out;
  }

  group('scan', skip: dwSkip, () {
    test('BK-DWK-20: scan — the entries and the root, grouped and '
        'fingerprinted; an upstream scanned, _ai and the binaries not; the '
        'clone inside another under its own path [2026-12-24]', () async {
      f.append('libs/lib/README.md', 'edit\n');
      f.write('libs/lib/wip.txt', 'new\n');
      f.append('code/app/lib/app.versioner.dart', '// regenerated\n');
      f.write('code/app/.env', 'KEY=1\n');
      f.append('code/app/inner/README.md', 'inner work\n');
      f.append('up/up/README.md', 'x\n');
      f.write('state/_ai/quests/q/todos.q.todo.yaml', 'y\n');
      f.write('bin/tom_binaries/tom/readme.txt', 'z\n');
      f.write('note.md', 'root note\n');
      var s = await scan();
      expect(dwRows(s, 'SCANNED').single[1], '6');
      expect(dwDirty(s, 'libs/lib'), ['modified README.md', 'new wip.txt']);
      expect(dwDirty(s, 'code/app'), [
        'generated lib/app.versioner.dart',
        'secret .env',
      ]);
      expect(dwDirty(s, 'code/app/inner'), ['modified README.md']);
      expect(dwDirty(s, 'up/up'), ['modified README.md']);
      expect(dwDirty(s, 'host1'), ['new note.md']);
      expect(dwDirty(s, 'state/_ai'), isEmpty);
      expect(dwDirty(s, 'bin/tom_binaries'), isEmpty);
      expect(dwGroupField(s, 'libs/lib', 'new', 5), '1');
      final gen = dwRows(s, 'DIRTY').firstWhere((r) => r[3] == 'generated');
      expect(gen.sublist(7), ['versioner', 'buildkit :versioner', 'unchecked']);
      expect(dwGroupField(s, 'code/app', 'generated', 8), 'no');
      final fp1 = dwGroupField(s, 'libs/lib', 'modified', 7);
      final fpn1 = dwGroupField(s, 'libs/lib', 'new', 7);
      f.write('libs/lib/wip2.txt', 'second\n');
      s = await scan();
      expect(dwGroupField(s, 'libs/lib', 'modified', 7), fp1);
      expect(dwGroupField(s, 'libs/lib', 'new', 7), isNot(fpn1));
    });

    test('BK-DWK-21: the rows are :skill-dirty-scan --rows with the kind '
        'columns added at the end [2026-12-24]', () async {
      f.append('libs/lib/README.md', 'edit\n');
      f.append('code/app/lib/app.versioner.dart', '// regenerated\n');
      f.write('code/app/.env', 'KEY=1\n');
      final mine = (await scan()).trim().split('\n');
      String old(String row) {
        final c = row.split('\t');
        return switch (c.first) {
          'DIRTY' || 'GROUP' => [...c.take(5), 'A', c[6]].join('\t'),
          _ => row,
        };
      }

      final theirs = [
        for (final r in (await f.dirtyScanRows()).trim().split('\n')) old(r),
      ];
      expect(mine.map(old).toList(), theirs);
    });

    test(
      'BK-DWK-22: worktrees — work in a run worktree is scanned as its '
      'own repository; the root does not list .worktrees/ [2026-12-24]',
      () async {
        f.git(h('libs/lib'), [
          'worktree',
          'add',
          '-q',
          h('.worktrees/run1/libs/lib'),
          '-b',
          'run1',
        ]);
        f.append('.worktrees/run1/libs/lib/README.md', 'run edit\n');
        f.write('.worktrees/run1/libs/lib/run.txt', 'run file\n');
        final s = await scan();
        expect(dwDirty(s, '.worktrees/run1/libs/lib'), [
          'modified README.md',
          'new run.txt',
        ]);
        expect(dwDirty(s, 'libs/lib'), isEmpty);
        expect(dwDirty(s, 'host1'), isEmpty);
        expect(dwRows(s, 'UNKNOWN'), isEmpty);
        expect(dwRows(s, 'SCANNED').single[1], '7');
      },
    );

    test(
      'BK-DWK-23: unknown — a repository that is no entry is reported, '
      'never scanned; one under unmanaged: is not reported [2026-12-24]',
      () async {
        Directory(h('stray/repo')).createSync(recursive: true);
        f.git(h('stray/repo'), ['init', '-q']);
        f.write('stray/repo/f.txt', 'x\n');
        Directory(h('tools/scratch')).createSync(recursive: true);
        f.git(h('tools/scratch'), ['init', '-q']);
        f.write('tools/scratch/f.txt', 'x\n');
        final s = await scan();
        expect(dwRows(s, 'UNKNOWN').map((r) => r.join('\t')), [
          'UNKNOWN\thost1\tstray/repo',
        ]);
        expect(
          dwRows(s, 'DIRTY').where((r) => r[6].endsWith('f.txt')),
          isEmpty,
        );
        expect(dwDirty(s, 'host1'), isEmpty);
      },
    );
  });

  group('apply-group and baseline', skip: dwSkip, () {
    test('BK-DWK-24: apply_group — one group committed (a staged deletion '
        'included) with the message given; a stale fingerprint refused (4); '
        'a secret never committed (4); a stash under a findable name; a run '
        "worktree's group on the run's branch; a repository not here (1) "
        '[2026-12-24]', () async {
      final lib = h('libs/lib');
      final app = h('code/app');
      f.git(lib, ['rm', '-q', 'README.md']);
      f.write('libs/lib/wip.txt', 'new work\n');
      f.write('code/app/.env', 'KEY=1\n');
      var s = await scan();
      expect(dwGroupField(s, 'libs/lib', 'modified', 5), '1');
      final fpMod = dwGroupField(s, 'libs/lib', 'modified', 7)!;
      final fpAdded = dwGroupField(s, 'libs/lib', 'new', 7)!;
      final fpSec = dwGroupField(s, 'code/app', 'secret', 7)!;
      final msg = base64.encode(utf8.encode('refactor: drop the readme'));
      var r = await f.bk([
        '--apply-group',
        'host1',
        'libs/lib',
        'modified',
        fpMod,
        'commit',
        msg,
      ], classifier: _noCheck);
      expect(r.exit, 0, reason: '${r.out}${r.err}');
      expect(
        r.out,
        startsWith('APPLIED\tok\tlibs/lib modified: committed 1 path(s) as '),
      );
      expect(
        f.out(lib, ['log', '-1', '--pretty=%s']),
        'refactor: drop the readme',
      );
      expect(
        f.out(lib, ['show', '--name-only', '--pretty=format:', 'HEAD']),
        'README.md',
      );
      expect(File(h('libs/lib/wip.txt')).existsSync(), isTrue);

      r = await f.bk([
        '--apply-group',
        'host1',
        'libs/lib',
        'new',
        'deadbeef',
        'stash',
      ], classifier: _noCheck);
      expect(r.exit, 4);
      expect(
        r.out,
        contains('changed since the scan (fingerprint deadbeef, now $fpAdded)'),
      );
      expect(File(h('libs/lib/wip.txt')).existsSync(), isTrue);

      r = await f.bk([
        '--apply-group',
        'host1',
        'code/app',
        'secret',
        fpSec,
        'commit',
      ], classifier: _noCheck);
      expect(r.exit, 4);
      expect(
        r.out.trim(),
        'APPLIED\trefused\tcode/app secret: secret-like paths are never committed',
      );
      expect(f.out(app, ['log', '--oneline', '--', '.env']), isEmpty);

      r = await f.bk([
        '--apply-group',
        'host1',
        'libs/lib',
        'new',
        fpAdded,
        'stash',
      ], classifier: _noCheck);
      expect(r.exit, 0, reason: '${r.out}${r.err}');
      expect(File(h('libs/lib/wip.txt')).existsSync(), isFalse);
      expect(f.out(lib, ['stash', 'list']), contains('tom_dirty_work'));

      f.git(app, [
        'worktree',
        'add',
        '-q',
        h('.worktrees/run1/code/app'),
        '-b',
        'run1',
      ]);
      f.write('.worktrees/run1/code/app/run.txt', 'run\n');
      s = await scan();
      final fpRun = dwGroupField(s, '.worktrees/run1/code/app', 'new', 7)!;
      r = await f.bk([
        '--apply-group',
        'host1',
        '.worktrees/run1/code/app',
        'new',
        fpRun,
        'commit',
      ], classifier: _noCheck);
      expect(r.exit, 0, reason: '${r.out}${r.err}');
      f.git(app, ['cat-file', '-e', 'run1:run.txt']);
      expect(
        Process.runSync(
          'git',
          ['cat-file', '-e', 'main:run.txt'],
          workingDirectory: app,
          environment: f.env,
        ).exitCode,
        isNot(0),
      );
      r = await f.bk([
        '--apply-group',
        'host1',
        'no/such/repo',
        'new',
        'x',
        'commit',
      ], classifier: _noCheck);
      expect(r.exit, 1);
      expect(
        r.out.trim(),
        'APPLIED\tfailed\thost1/no/such/repo new: repo not on this host',
      );
      r = await f.bk([
        '--apply-group',
        'host1',
        'libs/lib',
      ], classifier: _noCheck);
      expect(r.exit, 2, reason: 'too few arguments');
    });

    test('BK-DWK-25: baseline — what was dirty before a run is recorded, '
        'what becomes dirty later is not [2026-12-24]', () async {
      f.write('libs/lib/before.txt', 'before\n');
      final r = await f.bk([
        '--baseline',
        'ztmp/base.tsv',
      ], classifier: _noCheck);
      expect(r.exit, 0, reason: r.err);
      expect(
        r.out,
        contains(
          'tom_dirty_work: baseline of 1 uncommitted path(s) → ${h('ztmp/base.tsv')}',
        ),
      );
      final text = File(h('ztmp/base.tsv')).readAsStringSync();
      expect(text, contains('before.txt'));
      f.write('libs/lib/after.txt', 'after\n');
      expect(
        File(h('ztmp/base.tsv')).readAsStringSync(),
        isNot(contains('after.txt')),
      );
      final none = await f.bk(['--baseline'], classifier: _noCheck);
      expect(none.exit, 2);
      expect(none.err, contains('tom_dirty_work: --baseline needs a file'));
    });
  });

  group('the preflight API', skip: dwSkip, () {
    test('BK-DWK-26: local_ask — a lone run stops with 3 and a document, '
        'changing nothing; hold, a fleet run and --dry-run go on; a clean '
        'tree with only an unknown repository goes on [2026-12-24]', () async {
      f.append('libs/lib/README.md', 'edit\n');
      Directory(h('stray')).createSync();
      f.git(h('stray'), ['init', '-q']);
      final before = f.out(h('libs/lib'), ['status', '--porcelain']);
      Future<(int, String, String)> pre(
        String mode, {
        bool dry = false,
        bool fleet = false,
      }) async {
        final o = StringBuffer(), e = StringBuffer();
        final rc = await skillDirtyLocalPreflight(
          skill: 'tom_x_stub',
          mode: mode,
          root: f.host,
          host: 'host1',
          dryRun: dry,
          fleetRun: fleet,
          out: o,
          err: e,
          classifier: _noCheck,
          gitEnvironment: f.env,
        );
        return (rc, '$o', '$e');
      }

      final (rc, out, err) = await pre('ask');
      expect(rc, 3, reason: err);
      final doc = dwDocOf(out)!;
      expect(File(doc).existsSync(), isTrue);
      expect(p.dirname(doc), h('ztmp'));
      expect(
        File(doc.replaceFirst(RegExp(r'\.md$'), '.tsv')).existsSync(),
        isTrue,
      );
      expect(f.out(h('libs/lib'), ['status', '--porcelain']), before);
      final text = File(doc).readAsStringSync();
      expect(text, contains('tom_dirty_work --apply'));
      expect(text, contains('Unknown nested repositories'));
      expect(text, contains('host1: `stray`'));
      expect(
        err,
        contains(
          '[warn] tom_x_stub: DECISION NEEDED — 1 uncommitted file(s) in 1 group(s) on: host1',
        ),
      );
      expect(
        err,
        contains(
          "then: tom_dirty_work --apply '$doc'   and re-run tom_x_stub with --dirty=hold",
        ),
      );
      expect(
        err,
        contains(
          '[warn] tom_x_stub: unknown nested repositories (no entry of repos.yaml; not touched): stray ',
        ),
      );
      expect((await pre('hold')).$1, 0);
      expect((await pre('ask', fleet: true)).$1, 0);
      final dry = await pre('ask', dry: true);
      expect(dry.$1, 0);
      expect(
        dry.$3,
        contains(
          'DRY-RUN — would stop for a decision on 1 uncommitted file(s) in 1 group(s)',
        ),
      );
      f.git(h('libs/lib'), ['checkout', '-q', '--', 'README.md']);
      expect((await pre('ask')).$1, 0);
    });

    test('BK-DWK-27: a scan that cannot be taken stops the preflight with '
        '1 [2026-12-24]', () async {
      File(h('repos.yaml')).writeAsStringSync('repos: [not: valid\n');
      final e = StringBuffer();
      final rc = await skillDirtyLocalPreflight(
        skill: 'tom_x_stub',
        mode: 'ask',
        root: f.host,
        host: 'host1',
        out: StringBuffer(),
        err: e,
        classifier: _noCheck,
        gitEnvironment: f.env,
      );
      expect(rc, 1);
      expect(
        '$e',
        contains(
          'tom_x_stub: the scan for uncommitted work could not be taken - nothing done',
        ),
      );
      final r = await f.bk(['--scan'], classifier: _noCheck);
      expect(r.exit, 1);
      expect(r.out, isNot(contains('SCANNED')));
    });

    test('BK-DWK-28: the decision document from a multi-host scan '
        '(skillDirtyRenderDecisionDoc) [2026-12-24]', () async {
      f.append('libs/lib/README.md', 'edit\n');
      final rows = (await scan()).trim().split('\n');
      final tsv = h('ztmp/tom_dirty_work_20261224_100000.tsv');
      File(tsv)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          '${dwScanTsv('host1', rows)}${dwScanTsv('host2', ['SCANNED\t3'])}',
        );
      final doc = skillDirtyRenderDecisionDoc(
        tsv: tsv,
        skill: 'tom_reconcile_code',
        notScanned: ['host3=offline'],
        now: DateTime(2026, 12, 24, 10),
      );
      expect(doc, h('ztmp/tom_dirty_work_20261224_100000.md'));
      final text = File(doc).readAsStringSync();
      expect(
        text,
        startsWith('# Uncommitted work on the fleet - 2026-12-24 10:00'),
      );
      expect(text, contains('host1 (6 repos), host2 (3 repos)'));
      expect(text, contains('host3 (offline)'));
      expect(text, contains('re-run `tom_reconcile_code` with `--dirty=hold`'));
    });
  });

  group('fleet and apply', skip: dwSkip, () {
    test(
      'BK-DWK-29: fleet_apply — --fleet writes one document (3); --apply '
      'commits with the message, stashes, leaves the unanswered, records '
      'the results, pushes nothing; a clean fleet exits 0 [2026-12-24]',
      () async {
        f.append('libs/lib/README.md', 'edit\n');
        f.write('code/app/park.txt', 'park me\n');
        f.write('forks/fork/leave.txt', 'leave me\n');
        var r = await f.bk(['--fleet', '--no-vpn-check'], classifier: _noCheck);
        expect(r.exit, 3, reason: '${r.out}${r.err}');
        final doc = dwDocOf(r.out)!;
        final text = File(doc).readAsStringSync();
        expect(RegExp('❓ DW-').allMatches(text).length, 3);
        expect(
          dwAnswer(doc, 'libs/lib', 'modified', '(a) docs: readme note'),
          isTrue,
        );
        expect(dwAnswer(doc, 'code/app', 'new', '(b)'), isTrue);
        r = await f.bk(['--apply', doc], classifier: _noCheck);
        expect(r.exit, 0, reason: '${r.out}${r.err}');
        expect(
          f.out(h('libs/lib'), ['log', '-1', '--pretty=%s']),
          'docs: readme note',
        );
        expect(File(h('code/app/park.txt')).existsSync(), isFalse);
        expect(
          f.out(h('code/app'), ['stash', 'list']),
          contains('tom_dirty_work'),
        );
        expect(File(h('forks/fork/leave.txt')).existsSync(), isTrue);
        expect(File(doc).readAsStringSync(), contains('committed 1 path'));
        expect(
          r.out,
          contains(
            '[step] tom_dirty_work: ok — 2 group(s) committed/stashed; results appended to $doc',
          ),
        );
        expect(
          File(doc.replaceFirst(RegExp(r'\.md$'), '.results.tsv')).existsSync(),
          isTrue,
        );
        expect(
          f.out(h('libs/lib'), ['rev-list', '--count', 'origin/main..HEAD']),
          '1',
        );
        File(h('forks/fork/leave.txt')).deleteSync();
        f.git(h('code/app'), ['stash', 'drop', '-q']);
        Directory(h('ztmp')).deleteSync(recursive: true);
        r = await f.bk(['--fleet', '--no-vpn-check'], classifier: _noCheck);
        expect(r.exit, 0, reason: '${r.out}${r.err}');
        expect(
          r.out,
          contains(
            'dirty-work preflight: nothing uncommitted on the scanned hosts',
          ),
        );
        r = await f.bk(['--nonsense'], classifier: _noCheck);
        expect(r.exit, 2, reason: 'an unknown option is refused before work');
        r = await f.bk([], classifier: _noCheck);
        expect(r.exit, 2);
        expect(
          r.err,
          contains(
            'tom_dirty_work: expected --fleet, --apply <doc>, --scan, --baseline <file> or --apply-group …',
          ),
        );
      },
    );

    test('BK-DWK-30: a host that returns no scan is NOT scanned: named, and '
        'the fleet run exits 1, not 0; the remote host gets --scan '
        '[2026-12-24]', () async {
      f.fleet([
        ('host1', 'nobody@192.0.2.1', f.host),
        ('host2', 'nobody@192.0.2.2', '/far/root'),
      ]);
      final asked = <String>[];
      final r = await f.bk(
        ['--fleet', '--no-vpn-check'],
        classifier: _noCheck,
        remote: (host, args) async {
          asked.add('${host.id} ${host.root} ${args.join(' ')}');
          return (exit: 1, out: 'bash: no such file\n');
        },
      );
      expect(r.exit, 1, reason: '${r.out}${r.err}');
      expect(asked, ['host2 /far/root --scan']);
      expect(r.err, contains('NOT scanned on host2'));
      final off = await f.bk(
        ['--fleet', '--no-vpn-check', '--strict'],
        classifier: _noCheck,
        reachable: (_) async => false,
      );
      expect(off.exit, 1);
      expect(
        off.err,
        contains('strict mode — 1 host(s) unreachable (host2); aborting'),
      );
    });

    test('BK-DWK-31: apply_bare — an (a) answer without a message commits '
        'with the default message [2026-12-24]', () async {
      f.append('libs/lib/README.md', 'edit\n');
      var r = await f.bk(['--fleet', '--no-vpn-check'], classifier: _noCheck);
      expect(r.exit, 3);
      final doc = dwDocOf(r.out)!;
      expect(dwAnswer(doc, 'libs/lib', 'modified', '(a)'), isTrue);
      r = await f.bk(['--apply', doc], classifier: _noCheck);
      expect(r.exit, 0, reason: '${r.out}${r.err}');
      expect(
        f.out(h('libs/lib'), ['log', '-1', '--pretty=%s']),
        startsWith(
          'chore: commit uncommitted modified files in libs/lib on host1 (decided via tom_dirty_work, ',
        ),
      );
    });

    test('BK-DWK-32: --apply refuses an unreadable answer and applies '
        'nothing; a missing document fails (1) [2026-12-24]', () async {
      f.append('libs/lib/README.md', 'edit\n');
      final doc = dwDocOf((await f.bk(['--fleet'], classifier: _noCheck)).out)!;
      dwAnswer(doc, 'libs/lib', 'modified', 'whenever');
      var r = await f.bk(['--apply', doc], classifier: _noCheck);
      expect(r.exit, 1);
      expect(r.err, contains("dirty_work: DW-1: cannot read 'whenever'"));
      expect(r.err, contains('nothing applied'));
      expect(f.out(h('libs/lib'), ['status', '--porcelain']), 'M README.md');
      r = await f.bk(['--apply', 'ztmp/none.md'], classifier: _noCheck);
      expect(r.exit, 1);
      expect(
        r.err,
        contains(
          'tom_dirty_work: no decision document at ${h('ztmp/none.md')}',
        ),
      );
    });
  });

  group('commit as generated', skip: dwSkip, () {
    test('BK-DWK-33: a bridge the check confirms is offered "commit as '
        'generated" and committed with the step in the message; one it does '
        'not confirm is asked about as modified [2026-12-24]', () async {
      f.write('libs/lib/lib/a.b.dart', '// bridge 1\n');
      f.write('libs/lib/lib/b.b.dart', '// bridge 2\n');
      f.git(h('libs/lib'), ['add', '-A']);
      f.git(h('libs/lib'), ['commit', '-q', '-m', 'bridges']);
      f.append('libs/lib/lib/a.b.dart', '// regenerated\n');
      f.append('libs/lib/lib/b.b.dart', '// hand edit\n');
      final ok = DwClassifier(
        freshness: (root, repo, files) async => {'lib/a.b.dart'},
      );
      var r = await f.bk(['--fleet'], classifier: ok);
      expect(r.exit, 3, reason: r.err);
      final doc = dwDocOf(r.out)!;
      final text = File(doc).readAsStringSync();
      expect(text, contains('commit them as generated'));
      expect(
        text,
        contains('`d4rt-bridge` | `buildkit :d4rtgen` | fails the check |'),
      );
      dwAnswer(doc, 'libs/lib', 'generated', '(a)');
      r = await f.bk(['--apply', doc], classifier: ok);
      expect(r.exit, 0, reason: '${r.out}${r.err}');
      expect(
        f.out(h('libs/lib'), ['log', '-1', '--pretty=%s']),
        'chore(lib): commit generated files on host1 (written by buildkit :d4rtgen)',
      );
      expect(
        f.out(h('libs/lib'), [
          'show',
          '--name-only',
          '--pretty=format:',
          'HEAD',
        ]),
        'lib/a.b.dart',
      );
      expect(f.out(h('libs/lib'), ['status', '--porcelain']), 'M lib/b.b.dart');
    });
  });

  // test_lock_safety_net.sh `scan` (al_the_bear 05a_wst1): the scan commits
  // the resolving application lock itself; only what is left is a row.
  group('the lock safety net in the scan', skip: dwSkip, () {
    test('BK-DWK-36: --scan commits a resolving application lock as Locks: '
        'refresh (host1) and lists only the failing lock and the source '
        'file; stdout holds only rows [2026-12-29]', () async {
      final l = h('libs/lib');
      for (final a in ['appok', 'appbad']) {
        f.write('libs/lib/$a/pubspec.yaml', 'name: $a\n');
        f.write('libs/lib/$a/bin/main.dart', 'void main() {}\n');
        f.write('libs/lib/$a/lib/x.dart', '// x\n');
        f.write('libs/lib/$a/pubspec.lock', 'packages: {}\n');
        f.write('libs/lib/$a/.gitignore', '!/pubspec.lock\n');
      }
      f.git(l, ['add', '-A']);
      f.git(l, ['add', '-f', 'appok/pubspec.lock', 'appbad/pubspec.lock']);
      f.git(l, ['commit', '-qm', 'two applications']);
      f.git(l, ['push', '-q', 'origin', 'HEAD']);
      f.write('libs/lib/appok/pubspec.lock', 'packages: {} # refreshed\n');
      f.write('libs/lib/appbad/pubspec.lock', 'packages: {} # stale\n');
      f.append('libs/lib/appok/lib/x.dart', '// edited\n');

      final r = await f.bk(
        ['--scan'],
        classifier: _noCheck,
        locksRunner: (cmd, cwd) async {
          if (cmd.skip(1).join(' ') != 'pub get --enforce-lockfile') {
            return (9, '');
          }
          return cwd.endsWith('appbad')
              ? (1, 'lock does not match pubspec.yaml')
              : (0, '');
        },
      );
      expect(r.exit, 0, reason: r.err);
      expect(f.out(l, ['log', '-1', '--format=%s']), 'Locks: refresh (host1)');
      expect(
        f.out(l, ['show', '--name-only', '--format=', 'HEAD']),
        'appok/pubspec.lock',
      );
      final lines = r.out.trim().split('\n');
      expect(lines.where((x) => x.contains('appok/pubspec.lock')), isEmpty);
      expect(lines.where((x) => x.contains('appbad/pubspec.lock')), isNotEmpty);
      expect(lines.where((x) => x.contains('appok/lib/x.dart')), isNotEmpty);
      expect(
        lines.where(
          (x) => !RegExp(r'^(DIRTY|GROUP|UNKNOWN|SCANNED)\t').hasMatch(x),
        ),
        isEmpty,
        reason: 'the log goes to stderr',
      );
      expect(r.err, contains('Locks: refresh (host1) committed'));
    });
  });
}
