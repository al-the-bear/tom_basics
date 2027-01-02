/// Where `_ai` and tom_binaries are, healing them, and the accepted
/// live-driver drift (build_tom 04_wst2): the port of `ai_lib.sh`'s
/// location part ([AiPaths]) and `_fr_ai_drift_ffable`
/// ([aiDriftFastForwardable]). The cases of `fleet_fx_ai_paths_repos_yaml_test.dart`
/// (A, B, C, D, E) — compared with the library's functions on the same
/// root where bash runs — and of `test_ai_live_drift.sh`, plus the healing
/// of a missing clone, link and plain clone.
///
/// Test IDs: BK-AIS-20..36.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/ai/ai_commands.dart';
import 'package:tom_build_kit/src/v2/skill/skill_repos.dart';

import 'helpers/skill_ai_fixture.dart';

late AiFixture fx;
late String ws;
late StringBuffer out;
late StringBuffer err;

AiPaths paths({bool dryRun = false}) =>
    aiPaths(fx, ws, out, err, dryRun: dryRun);

/// The library function [fn] of the skills, run on [ws]: its stdout
/// lines (the exit code and stderr in [last]).
late AiRun last;
List<String> bash(String fn) {
  last = fx.lib(ws, fn);
  return [
    for (final l in last.out.split('\n'))
      if (l.isNotEmpty) l,
  ];
}

const _reposB = '''
# fixture: other places than repo_structure.md names
version: 1
root: {url: git@example.invalid:fixture/root.git, branch: main}
repos:
  - {path: code/a, url: git@example.invalid:fixture/a.git, kind: code, branch: main}
  - {path: elsewhere/tom_binaries, url: git@example.invalid:fixture/bin.git, kind: binaries, branch: main, hosts: [otherhost]}
  - {path: bin/tom_binaries, url: git@example.invalid:fixture/bin.git, kind: binaries, branch: main, notes: "a note, with a comma"}
  - {path: state/_ai, url: git@example.invalid:fixture/state.git, kind: ai, branch: main}
links:
  - {path: wsA/_ai, target: ../state/_ai}
unmanaged:
''';

void main() {
  setUp(() {
    fx = AiFixture.create();
    ws = fx.root('ws');
    out = StringBuffer();
    err = StringBuffer();
    // This fleet's old places: nothing falls back onto them.
    final container = p.join(
      ws,
      'inhouse/second_wind/enterprise_flutter/tom_agent_container',
    );
    Directory(p.join(container, 'tom_binaries')).createSync(recursive: true);
    Directory(p.join(container, '_ai')).createSync(recursive: true);
    Directory(p.join(ws, 'bin')).createSync(recursive: true);
    fx.git(ws, ['init', '-q', p.join(ws, 'state', '_ai')]);
    Directory(p.join(ws, 'wsA')).createSync();
    Link(p.join(ws, 'wsA', '_ai')).createSync('../state/_ai');
  });
  tearDown(() => fx.dispose());

  group('A. no repos.yaml: an error naming it, no fallback', () {
    test('BK-AIS-20: every enumerator and tom_binaries_path answer nothing '
        'and fail [2026-12-24]', () {
      final a = paths();
      expect(a.eachAiClone(), isNull);
      expect(a.eachAiLink(), isNull);
      expect(a.eachAiPath(), isNull);
      expect(a.binariesPath(), isNull);
      expect(a.aiPath(), isNull);
      expect('$err', contains('no repos.yaml at the root'));
      expect('$err', contains('is its `kind: binaries` entry'));
      expect('$err', contains('the _ai clone is its `kind: ai` entry'));
      expect('$out', isEmpty);
    });

    test('BK-AIS-21: the same as the library functions: nothing printed, '
        'exit 1, the same error line [2026-12-24]', () {
      for (final fn in [
        'each_ai_clone',
        'each_ai_link',
        'each_ai_path',
        'tom_binaries_path',
      ]) {
        expect(bash(fn), isEmpty, reason: fn);
        expect(last.exit, isNot(0), reason: fn);
      }
      bash('each_ai_path');
      final a = paths();
      a.eachAiPath();
      expect('$err', last.err);
    }, skip: aiScriptSkip);
  });

  group('B. repos.yaml present: it is read, for this machine', () {
    setUp(() => write(p.join(ws, 'repos.yaml'), _reposB));

    test('BK-AIS-22: the clone, the link, the paths, one physical repo, the '
        'binaries entry of this machine [2026-12-24]', () async {
      final a = paths();
      expect(a.eachAiClone(), ['$ws/state/_ai']);
      expect(a.eachAiLink(), [(path: '$ws/wsA/_ai', target: '../state/_ai')]);
      expect(a.eachAiPath(), ['$ws/state/_ai', '$ws/wsA/_ai']);
      expect(await a.eachAiRepo(), ['$ws/state/_ai']);
      expect(a.aiPath(), '$ws/state/_ai');
      expect(a.binariesPath(), '$ws/bin/tom_binaries');
      expect(a.aiRemote(), 'git@example.invalid:fixture/state.git');
      expect(a.eachAiPlain(), isEmpty);
      expect('$err', isEmpty);
    });

    test('BK-AIS-23: parity with each_ai_clone, each_ai_link, each_ai_path, '
        'each_ai_repo, tom_ai_path, tom_binaries_path [2026-12-24]', () async {
      final a = paths();
      expect(a.eachAiClone(), bash('each_ai_clone'));
      expect(
        a.eachAiLink()!.map((r) => '${r.path}\t${r.target}'),
        bash('each_ai_link'),
      );
      expect(a.eachAiPath(), bash('each_ai_path'));
      expect(await a.eachAiRepo(), bash('each_ai_repo'));
      expect([a.aiPath()], bash('tom_ai_path'));
      expect([a.binariesPath()], bash('tom_binaries_path'));
    }, skip: aiScriptSkip);

    test('BK-AIS-24: D. the rows are repos.py\'s (ai-rows, binaries) '
        '[2026-12-24]', () {
      List<String> q(String query) => SkillReposQuery(
        manifestFile: p.join(ws, 'repos.yaml'),
        host: 'testhost',
      ).run(query);
      expect(q('ai-rows'), ['state/_ai\t', 'wsA/_ai\t../state/_ai']);
      expect(q('binaries'), ['bin/tom_binaries']);
      if (aiScriptsRun) {
        for (final query in ['ai-rows', 'binaries']) {
          final r = Process.runSync('python3', [
            p.join(aiSkills!, '_lib', 'repos.py'),
            p.join(ws, 'repos.yaml'),
            '--host',
            'testhost',
            query,
          ]);
          expect(q(query), '${r.stdout}'.trimRight().split('\n'));
        }
      }
    }, skip: aiSkillsSkip);
  });

  test('BK-AIS-25: E. a repos.yaml without the entries: an error naming each '
      '[2026-12-24]', () {
    write(p.join(ws, 'repos.yaml'), '''
version: 1
root: {url: git@example.invalid:fixture/root.git, branch: main}
repos:
  - {path: code/a, url: git@example.invalid:fixture/a.git, kind: code, branch: main}
''');
    final a = paths();
    expect(a.eachAiPath(), isNull);
    expect('$err', contains('has no `kind: ai` entry for this machine'));
    expect(a.binariesPath(), isNull);
    expect('$err', contains('has no `kind: binaries` entry for this machine'));
  });

  test('BK-AIS-26: C. a repos.yaml that cannot be read: an error, no '
      'fallback [2026-12-24]', () {
    write(p.join(ws, 'repos.yaml'), 'repos: [this is: not, {valid\n');
    final a = paths();
    expect(a.eachAiPath(), isNull);
    expect(a.binariesPath(), isNull);
    expect('$err', contains('could not be read'));
    expect('$out', isEmpty);
  });

  group('healing (tom_heal_ai_mounts)', () {
    setUp(() {
      Directory(p.join(ws, 'state')).deleteSync(recursive: true);
      Link(p.join(ws, 'wsA', '_ai')).deleteSync();
      fx.origin('ai', (w) => write(p.join(w, 'README.md'), 'ai\n'));
      fx.origin('brain', (w) {
        fx.git(w, ['checkout', '-q', '-b', 'dev']);
        write(p.join(w, 'b.md'), 'brain\n');
      });
      write(p.join(ws, 'repos.yaml'), '''
version: 1
root: {url: ${fx.url('root')}, branch: main}
repos:
  - {path: state/_ai, url: ${fx.url('ai')}, kind: ai, branch: main}
  - {path: state/brain, url: ${fx.url('brain')}, kind: ai, branch: dev}
links:
  - {path: wsA/_ai, target: ../state/_ai}
''');
    });

    test('BK-AIS-27: a missing clone cloned, a missing link made, a plain '
        'clone cloned on its branch; again a no-op [2026-12-24]', () async {
      final a = paths();
      final healed = await a.healAiMounts();
      expect(healed, isTrue, reason: '$err $out');
      expect(
        Directory(p.join(ws, 'state', '_ai', '.git')).existsSync(),
        isTrue,
      );
      expect(Link(p.join(ws, 'wsA', '_ai')).targetSync(), '../state/_ai');
      expect(
        fx.out(p.join(ws, 'state', 'brain'), [
          'symbolic-ref',
          '--short',
          'HEAD',
        ]),
        'dev',
      );
      expect(
        '$out',
        contains('AI mount missing — cloning tom_agent_state → $ws/state/_ai'),
      );
      expect(await a.eachAiRepo(), ['$ws/state/_ai', '$ws/state/brain']);
      out.clear();
      expect(await a.healAiMounts(), isTrue);
      expect('$out', isEmpty);
    });

    test('BK-AIS-28: a folder with content and no .git is refused, a real '
        'folder at a link warned and left [2026-12-24]', () async {
      write(p.join(ws, 'state', '_ai', 'stray.txt'), 'x\n');
      write(p.join(ws, 'wsA', '_ai', 'real.txt'), 'x\n');
      final a = paths();
      expect(await a.healAiMounts(), isFalse);
      expect(
        '$err',
        contains('exists with content but no .git — refusing to clone over it'),
      );
      expect(
        '$err',
        contains('exists as a real path (not a symlink) — leaving as-is'),
      );
    });

    test('BK-AIS-29: under the dry run only the commands are named '
        '[2026-12-24]', () async {
      final a = paths(dryRun: true);
      expect(await a.healAiMounts(), isTrue);
      expect(Directory(p.join(ws, 'state', '_ai')).existsSync(), isFalse);
      expect(
        '$out',
        contains('DRY-RUN: git clone ${fx.url('ai')} $ws/state/_ai'),
      );
      expect('$out', contains('DRY-RUN: ln -s ../state/_ai $ws/wsA/_ai'));
    });

    test('BK-AIS-30: tom_ai_is_agent_state: a folder named _ai only '
        '[2026-12-24]', () {
      expect(AiPaths.isAgentState('$ws/state/_ai'), isTrue);
      expect(AiPaths.isAgentState('$ws/state/_ai/'), isTrue);
      expect(AiPaths.isAgentState('$ws/state/brain'), isFalse);
    });
  });

  test('BK-AIS-31: tom_binaries_refuse_unrelated: unrelated histories '
      'refused and named, related ones not [2026-12-24]', () async {
    final o = fx.origin('bin', (w) => write(p.join(w, 'a'), 'a\n'));
    final clone = fx.at('clone');
    fx.git(fx.base, ['clone', '-q', o, clone]);
    final a = paths();
    expect(
      await a.binariesRefuseUnrelated(
        'tom_pull_binaries',
        clone,
        'origin/main',
      ),
      isFalse,
    );
    final other = fx.at('other');
    fx.git(fx.base, ['init', '-q', '-b', 'main', other]);
    write(p.join(other, 'b'), 'b\n');
    fx.git(other, ['add', '-A']);
    fx.git(other, ['commit', '-q', '-m', 'fresh']);
    fx.git(clone, ['fetch', '-q', other, 'main:refs/remotes/fresh/main']);
    expect(
      await a.binariesRefuseUnrelated('tom_pull_binaries', clone, 'fresh/main'),
      isTrue,
    );
    expect('$err', contains("this clone's history is unrelated to origin's"));
    expect('$err', contains("rm -rf '$clone'"));
  });

  group('live drift (test_ai_live_drift.sh)', () {
    late String ai;
    late String a, b, c, d;
    setUp(() {
      final origin = fx.at('origin.git');
      fx.git(fx.base, ['init', '-q', '--bare', origin]);
      ai = fx.at('driver_ai');
      fx.git(fx.base, ['clone', '-q', origin, ai]);
      String commit(String m) {
        fx.git(ai, ['commit', '-q', '--allow-empty', '-m', m]);
        return fx.out(ai, ['rev-parse', '--short', 'HEAD']);
      }

      a = commit('A');
      b = commit('B');
      c = commit('C');
      fx.git(ai, ['branch', '-M', 'main']);
      fx.git(ai, ['push', '-q', 'origin', 'HEAD:main']);
      fx.git(ai, ['checkout', '-q', '-b', 'side', a]);
      d = commit('D');
      fx.git(ai, ['checkout', '-q', 'main']);
    });

    Future<bool> ff(List<String> heads) =>
        aiDriftFastForwardable(ai, heads, environment: fx.env);

    test(
      'BK-AIS-32: ffable: {A, B, C}, union C → accepted lag [2026-12-24]',
      () async {
        expect(await ff([a, b, c]), isTrue);
      },
    );
    test('BK-AIS-33: diverged: a side commit off origin/main → real drift '
        '[2026-12-24]', () async {
      expect(await ff([a, c, d]), isFalse);
    });
    test(
      'BK-AIS-34: unknown: a "?" probe cannot be vouched for [2026-12-24]',
      () async {
        expect(await ff([a, '?', c]), isFalse);
      },
    );
    test(
      'BK-AIS-35: missing: a sha absent from the repository [2026-12-24]',
      () async {
        expect(await ff([a, 'deadbeef', c]), isFalse);
      },
    );
    test('BK-AIS-36: no clone: no verdict [2026-12-24]', () async {
      expect(await aiDriftFastForwardable(fx.at('none'), [a]), isFalse);
    });
  });
}
