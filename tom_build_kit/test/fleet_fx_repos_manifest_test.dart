/// The fleet fixture `test_repos_manifest.sh`, ported (al_the_bear
/// 05a_wst1a2b): the walk of the skills over repos.yaml (repos.py,
/// repos_lib.sh; workspace layout part-fleet-skills), on a two-host
/// [FixtureFleet]:
///
/// - A. each_repo: the fields, the order (deepest first, then by path), the
///   kind filter, the `hosts:` filter per host, --all-hosts.
/// - B. each_link and tom_repo_branch.
/// - C. tom_unknown_nested_repos: a stray repository is named; one in
///   `ztmp*`, `node_modules`, `.dart_tool`, `build`, `.worktrees/` or an
///   `unmanaged:` path is not; a git worktree is never taken for a
///   repository; a clone of another host's entry is known.
/// - D. tom_root: `.tom/tom_root.yaml`, no workspace-file fallback,
///   `$TOM_WS_ROOT`.
/// - E. the test-tree guard: a root in a `…_wsnew` folder runs only with
///   GIT_CONFIG_GLOBAL naming a file inside that folder.
/// - F. tom_ensure_on_manifest_branch: a detached clone is re-attached; a
///   fork only by fast-forward; an upstream stays at its pin.
/// - G. tom_repo_present_or_clone: a missing entry is cloned (an upstream at
///   its pin), a moved clone is found by its url and moved, a folder that is
///   no clone is refused, the dry run changes nothing.
/// - H. repos.py: an invalid repos.yaml is refused (exit 3) with its
///   findings; without PyYAML the rows are the same.
///
/// The cases share the fleet in the shell file's order.
///
/// Test IDs: BK-FXR-60..95.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

void main() {
  final skip = pythonSkip;
  late Directory scratch;
  late HermeticGit git;
  late FixtureFleet fleet;
  late String h1;
  late String h2;
  late String outside;

  setUpAll(() async {
    if (skip != null) return;
    scratch = FleetScratch.create('repos_manifest');
    git = HermeticGit.create(scratch);
    fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
    );
    h1 = fleet.host(1);
    h2 = fleet.host(2);
    // Outside every Tom root (the scratch lies in the real tree's ztmp,
    // whose own marker would be found first).
    final out = Directory.systemTemp.createTempSync('tom_repos_manifest.');
    outside = out.resolveSymbolicLinksSync();
    addTearDown(() => out.deleteSync(recursive: true));
  });
  tearDownAll(FixtureShapes.dispose);

  /// A repos_lib.sh function [fn] run in [root]: its stdout and exit code.
  Future<(String, int)> lib(
    String root,
    String fn, [
    List<String> args = const [],
    String? cwd,
  ]) async {
    final r = await runSkillLib(
      '"\$@"',
      args: [fn, ...args],
      lib: 'repos_lib.sh',
      env: git.env({'TOM_WS_ROOT': root}),
      cwd: cwd,
    );
    return ('${r.stdout}'.trimRight(), r.exitCode);
  }

  List<String> rels(String rows) => [
    for (final l in rows.split('\n'))
      if (l.isNotEmpty) l.split('\t')[1],
  ];

  String head(String dir) =>
      '${git.git(dir, ['rev-parse', 'HEAD']).stdout}'.trim();
  String branch(String dir) {
    final r = git.git(dir, [
      'symbolic-ref',
      '-q',
      '--short',
      'HEAD',
    ], check: false);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : 'DETACHED';
  }

  void commitIn(String dir, String msg) {
    File(p.join(dir, 'README.md'))
        .writeAsStringSync('$msg\n', mode: FileMode.append);
    git.git(dir, ['commit', '-q', '-am', msg]);
  }

  // ---- A. each_repo
  test(
    'BK-FXR-60: each_repo on host1: deepest first, then by path '
    '[2027-01-02]',
    skip: skip,
    () async => expect(rels((await lib(h1, 'each_repo')).$1), [
      'code/app/inner',
      'bin/tom_binaries',
      'code/app',
      'forks/fork',
      'libs/lib',
      'state/_ai',
      'up/up',
    ]),
  );

  test(
    'BK-FXR-61: the six fields of a code entry [2027-01-02]',
    skip: skip,
    () async => expect(
      (await lib(
        h1,
        'each_repo',
      )).$1.split('\n').where((l) => l.split('\t')[1] == 'code/app'),
      [
        '${p.join(h1, 'code', 'app')}\tcode/app\tcode\tmain\t-\t'
            '${fleet.url('app')}',
      ],
    ),
  );

  test(
    'BK-FXR-62: an upstream has a pin and no branch [2027-01-02]',
    skip: skip,
    () async => expect(
      (await lib(h1, 'each_repo', [
        '--kind',
        'upstream',
      ])).$1.split('\t').sublist(2, 5).join('\t'),
      'upstream\t-\t${fleet.upPin}',
    ),
  );

  test(
    'BK-FXR-63: --kind code,fork [2027-01-02]',
    skip: skip,
    () async => expect(
      rels((await lib(h1, 'each_repo', ['--kind', 'code,fork'])).$1),
      ['code/app/inner', 'code/app', 'forks/fork', 'libs/lib'],
    ),
  );

  test(
    'BK-FXR-64: --kind=ai [2027-01-02]',
    skip: skip,
    () async => expect(rels((await lib(h1, 'each_repo', ['--kind=ai'])).$1), [
      'state/_ai',
    ]),
  );

  test(
    'BK-FXR-65: hosts: - host2 has its own entry only2, host1 has not '
    '[2027-01-02]',
    skip: skip,
    () async {
      expect(rels((await lib(h2, 'each_repo')).$1), contains('only2'));
      expect(rels((await lib(h1, 'each_repo')).$1), isNot(contains('only2')));
    },
  );

  test(
    'BK-FXR-66: an on-demand entry (hosts: []) is in no host\'s walk '
    '[2027-01-02]',
    skip: skip,
    () async {
      for (final h in [h1, h2]) {
        expect(
          rels((await lib(h, 'each_repo')).$1),
          isNot(contains('up/ondemand')),
        );
      }
    },
  );

  test(
    'BK-FXR-67: --all-hosts lists every entry (9) [2027-01-02]',
    skip: skip,
    () async => expect(
      rels((await lib(h1, 'each_repo', ['--all-hosts'])).$1),
      hasLength(9),
    ),
  );

  test(
    'BK-FXR-68: an unknown kind is a usage error (2) [2027-01-02]',
    skip: skip,
    () async =>
        expect((await lib(h1, 'each_repo', ['--kind', 'nonsense'])).$2, 2),
  );

  // ---- B. each_link, tom_repo_branch
  test(
    'BK-FXR-69: each_link [2027-01-02]',
    skip: skip,
    () async => expect(
      (await lib(h1, 'each_link')).$1,
      '${p.join(h1, 'wsA', '_ai')}\twsA/_ai\t../state/_ai',
    ),
  );

  test(
    'BK-FXR-70: tom_repo_branch by relative and by absolute path '
    '[2027-01-02]',
    skip: skip,
    () async {
      expect(
        (await lib(h1, 'tom_repo_branch', ['forks/fork'])).$1,
        FixtureFleet.forkBranch,
      );
      expect(
        (await lib(h1, 'tom_repo_branch', [
          p.join(h1, 'code', 'app', 'inner'),
        ])).$1,
        'main',
      );
    },
  );

  test(
    'BK-FXR-71: tom_repo_branch - an upstream has no branch (1), a path '
    'that is no entry (1) [2027-01-02]',
    skip: skip,
    () async {
      expect((await lib(h1, 'tom_repo_branch', ['up/up'])).$2, 1);
      expect((await lib(h1, 'tom_repo_branch', ['no/entry'])).$2, 1);
    },
  );

  // ---- C. tom_unknown_nested_repos
  test(
    'BK-FXR-72: tom_unknown_nested_repos - a clean tree has none '
    '[2027-01-02]',
    skip: skip,
    () async => expect((await lib(h1, 'tom_unknown_nested_repos')).$1, ''),
  );

  test(
    'BK-FXR-73: only the stray repository is named - not ztmp*, '
    'node_modules, .dart_tool, build, an unmanaged path, a worktree (in '
    '.worktrees/ or elsewhere) or another host\'s entry [2027-01-02]',
    skip: skip,
    () async {
      for (final d in [
        'stray/x',
        'ztmp_run/r',
        'libs/lib/node_modules/pkg',
        'libs/lib/.dart_tool/tool',
        'code/app/build/macos/checkout',
        'tools/scratch',
      ]) {
        git.git(scratch.path, ['init', '-q', p.join(h1, d)]);
      }
      final lib1 = p.join(h1, 'libs', 'lib');
      git.git(lib1, [
        'worktree',
        'add',
        '-q',
        p.join(h1, '.worktrees', 'run1'),
        '-b',
        'run1',
      ]);
      git.git(lib1, [
        'worktree',
        'add',
        '-q',
        p.join(h1, 'plain_worktree'),
        '-b',
        'run2',
      ]);
      git.git(scratch.path, [
        'clone',
        '-q',
        fleet.remote('only2'),
        p.join(h1, 'only2'),
      ]);
      expect(
        '${git.git(lib1, ['worktree', 'list']).stdout}'
            .split('\n')
            .where((l) => RegExp('run[12]').hasMatch(l))
            .length,
        2,
        reason: 'the worktrees were made',
      );
      expect((await lib(h1, 'tom_unknown_nested_repos')).$1, 'stray/x');
      Directory(p.join(h1, 'stray')).deleteSync(recursive: true);
      Directory(p.join(h1, 'only2')).deleteSync(recursive: true);
    },
  );

  // ---- D. tom_root
  Future<(String, int)> found(String dir) async {
    final r = await runSkillLib(
      'tom_root',
      lib: 'repos_lib.sh',
      env: git.env()..remove('TOM_WS_ROOT'),
      cwd: dir,
    );
    return ('${r.stdout}'.trimRight(), r.exitCode);
  }

  test(
    'BK-FXR-74: tom_root from a clone inside the root: .tom/tom_root.yaml '
    '[2027-01-02]',
    skip: skip,
    () async =>
        expect((await found(p.join(h1, 'code', 'app', 'inner'))).$1, h1),
  );

  test(
    'BK-FXR-75: a .code-workspace file is no root marker; the nearest '
    '.tom/tom_root.yaml above wins; outside every workspace: 1 '
    '[2027-01-02]',
    skip: skip,
    () async {
      final dir = Directory(p.join(outside, 'oldstyle', 'sub', 'dir'))
        ..createSync(recursive: true);
      File(p.join(outside, 'oldstyle', 'myroot.code-workspace'))
          .writeAsStringSync('');
      expect((await found(dir.path)).$1, '');
      File(p.join(outside, 'oldstyle', 'sub', '.tom', 'tom_root.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('');
      expect((await found(dir.path)).$1, p.join(outside, 'oldstyle', 'sub'));
      expect((await found(outside)).$2, 1);
    },
  );

  test(
    'BK-FXR-76: \$TOM_WS_ROOT wins [2027-01-02]',
    skip: skip,
    () async => expect((await lib(h2, 'tom_root', const [], h1)).$1, h2),
  );

  // ---- E. the test-tree guard
  group('E. the test-tree guard', () {
    late String wsnew;
    late String elsewhere;

    setUpAll(() {
      if (skip != null) return;
      wsnew = p.join(scratch.path, 'Code_wsnew');
      elsewhere = p.join(scratch.path, 'elsewhere');
      File(p.join(wsnew, 'myroot', '.tom', 'tom_root.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('');
      Directory(elsewhere).createSync();
      git.config.copySync(p.join(wsnew, 'gitconfig'));
      git.config.copySync(p.join(elsewhere, 'gitconfig'));
    });

    /// `<exit>:<stdout>` of a script that calls the guard, then prints.
    Future<String> guard(String root, String? config) async {
      final env = git.env({'TOM_WS_ROOT': root});
      if (config == null) {
        env.remove('GIT_CONFIG_GLOBAL');
      } else {
        env['GIT_CONFIG_GLOBAL'] = config;
      }
      final r = await runSkillLib(
        'tom_refuse_unguarded_test_tree a_skill; echo ran',
        lib: 'repos_lib.sh',
        env: env,
      );
      return '${r.exitCode}:${'${r.stdout}'.trimRight()}';
    }

    test(
      'BK-FXR-77: a test tree with the config of its _wsnew folder runs '
      '[2027-01-02]',
      skip: skip,
      () async => expect(
        await guard(p.join(wsnew, 'myroot'), p.join(wsnew, 'gitconfig')),
        '0:ran',
      ),
    );

    test(
      'BK-FXR-78: refused, exit 2, nothing after it runs - a config outside '
      'it, no GIT_CONFIG_GLOBAL, a config file that does not exist '
      '[2027-01-02]',
      skip: skip,
      () async {
        final root = p.join(wsnew, 'myroot');
        expect(await guard(root, p.join(elsewhere, 'gitconfig')), '2:');
        expect(await guard(root, null), '2:');
        expect(await guard(root, p.join(wsnew, 'missing')), '2:');
      },
    );

    test(
      'BK-FXR-79: any other root runs, whatever the config [2027-01-02]',
      skip: skip,
      () async =>
          expect(await guard(h1, p.join(elsewhere, 'gitconfig')), '0:ran'),
    );

    test(
      'BK-FXR-80: outside every workspace there is nothing to guard: the '
      'skill runs [2027-01-02]',
      skip: skip,
      () async {
        final r = await runSkillLib(
          'tom_refuse_unguarded_test_tree a_skill; echo ran',
          lib: 'repos_lib.sh',
          env: git.env()..remove('TOM_WS_ROOT'),
          cwd: outside,
        );
        expect('${r.stdout}'.split('\n'), contains('ran'));
      },
    );

    test(
      'BK-FXR-81: the refusal says what to do (the GIT_CONFIG_GLOBAL to '
      'set) [2027-01-02]',
      skip: skip,
      () async {
        final r = await runSkillLib(
          'tom_refuse_unguarded_test_tree a_skill',
          lib: 'repos_lib.sh',
          env: git.env({'TOM_WS_ROOT': p.join(wsnew, 'myroot')}),
        );
        final want = 'GIT_CONFIG_GLOBAL=${p.join(wsnew, 'gitconfig')}';
        expect(
          '${r.stdout}${r.stderr}'.split('\n').where((l) => l.contains(want)),
          hasLength(1),
        );
      },
    );
  });

  // ---- F. tom_ensure_on_manifest_branch
  test(
    'BK-FXR-82: code detached with a commit of its own: re-attached, the '
    'commit kept [2027-01-02]',
    skip: skip,
    () async {
      final lib1 = p.join(h1, 'libs', 'lib');
      git.git(lib1, ['checkout', '-q', '--detach']);
      commitIn(lib1, 'made while detached');
      final c = head(lib1);
      expect(
        (await lib(h1, 'tom_ensure_on_manifest_branch', ['libs/lib'])).$2,
        0,
      );
      expect(branch(lib1), 'main');
      expect(head(lib1), c);
    },
  );

  test(
    'BK-FXR-83: a fork detached at the head of its branch: attached '
    '[2027-01-02]',
    skip: skip,
    () async {
      final fork = p.join(h1, 'forks', 'fork');
      git.git(fork, ['checkout', '-q', '--detach']);
      expect(
        (await lib(h1, 'tom_ensure_on_manifest_branch', ['forks/fork'])).$2,
        0,
      );
      expect(branch(fork), FixtureFleet.forkBranch);
    },
  );

  test(
    'BK-FXR-84: a fork detached and ahead: the branch is fast-forwarded to '
    'it [2027-01-02]',
    skip: skip,
    () async {
      final fork = p.join(h1, 'forks', 'fork');
      git.git(fork, ['checkout', '-q', '--detach']);
      commitIn(fork, 'one more patch');
      final c = head(fork);
      expect(
        (await lib(h1, 'tom_ensure_on_manifest_branch', ['forks/fork'])).$2,
        0,
      );
      expect('${branch(fork)} ${head(fork)}', '${FixtureFleet.forkBranch} $c');
    },
  );

  test(
    'BK-FXR-85: a fork diverged: refused (1), still detached where it was, '
    'the branch not moved [2027-01-02]',
    skip: skip,
    () async {
      final fork = p.join(h1, 'forks', 'fork');
      final c = head(fork);
      git.git(fork, ['checkout', '-q', '--detach', 'HEAD~1']);
      commitIn(fork, 'a patch beside the series');
      final d = head(fork);
      expect(
        (await lib(h1, 'tom_ensure_on_manifest_branch', ['forks/fork'])).$2,
        1,
      );
      expect('${branch(fork)} ${head(fork)}', 'DETACHED $d');
      expect(
        '${git.git(fork, ['rev-parse', 'refs/heads/${FixtureFleet.forkBranch}']).stdout}'
            .trim(),
        c,
      );
      git.git(fork, ['checkout', '-q', FixtureFleet.forkBranch]);
    },
  );

  test(
    'BK-FXR-86: an upstream stays detached at its pin; a path that is no '
    'entry (1) [2027-01-02]',
    skip: skip,
    () async {
      expect((await lib(h1, 'tom_ensure_on_manifest_branch', ['up/up'])).$2, 0);
      final up = p.join(h1, 'up', 'up');
      expect('${branch(up)} ${head(up)}', 'DETACHED ${fleet.upPin}');
      expect(
        (await lib(h1, 'tom_ensure_on_manifest_branch', ['no/entry'])).$2,
        1,
      );
    },
  );

  // ---- G. tom_repo_present_or_clone
  test(
    'BK-FXR-87: present: returns 0 [2027-01-02]',
    skip: skip,
    () async => expect(
      (await lib(h2, 'tom_repo_present_or_clone', ['code/app'])).$2,
      0,
    ),
  );

  test(
    'BK-FXR-88: the dry run clones nothing [2027-01-02]',
    skip: skip,
    () async {
      Directory(p.join(h2, 'libs')).deleteSync(recursive: true);
      await runSkillLib(
        'TOM_DRY_RUN=1; tom_repo_present_or_clone libs/lib',
        lib: 'repos_lib.sh',
        env: git.env({'TOM_WS_ROOT': h2}),
      );
      expect(Directory(p.join(h2, 'libs', 'lib')).existsSync(), isFalse);
    },
  );

  test(
    'BK-FXR-89: missing: cloned from its url, on its branch [2027-01-02]',
    skip: skip,
    () async {
      expect((await lib(h2, 'tom_repo_present_or_clone', ['libs/lib'])).$2, 0);
      final lib2 = p.join(h2, 'libs', 'lib');
      expect(
        '${'${git.git(lib2, ['config', '--get', 'remote.origin.url']).stdout}'.trim()} '
            '${branch(lib2)}',
        '${fleet.url('lib')} main',
      );
    },
  );

  test(
    'BK-FXR-90: a missing upstream: cloned, detached at its pin '
    '[2027-01-02]',
    skip: skip,
    () async {
      expect(
        (await lib(h2, 'tom_repo_present_or_clone', ['up/ondemand'])).$2,
        0,
      );
      final od = p.join(h2, 'up', 'ondemand');
      expect('${branch(od)} ${head(od)}', 'DETACHED ${fleet.ondemandPin}');
    },
  );

  test(
    'BK-FXR-91: moved - a clone at another path (with work only it has) is '
    'an unknown repository there, found by its url and moved to the '
    'entry\'s path [2027-01-02]',
    skip: skip,
    () async {
      final only2 = p.join(h2, 'only2');
      commitIn(only2, 'not pushed');
      final c = head(only2);
      Directory(p.join(h2, 'was')).createSync();
      Directory(only2).renameSync(p.join(h2, 'was', 'here'));
      expect((await lib(h2, 'tom_unknown_nested_repos')).$1, 'was/here');
      expect((await lib(h2, 'tom_repo_present_or_clone', ['only2'])).$2, 0);
      expect(head(only2), c);
      expect(Directory(p.join(h2, 'was', 'here')).existsSync(), isFalse);
    },
  );

  test(
    'BK-FXR-92: a folder that is no clone is refused (1) and not touched; a '
    'path that is no entry (1) [2027-01-02]',
    skip: skip,
    () async {
      final fork = Directory(p.join(h2, 'forks', 'fork'))
        ..deleteSync(recursive: true)
        ..createSync();
      File(p.join(fork.path, 'file')).writeAsStringSync('x\n');
      expect(
        (await lib(h2, 'tom_repo_present_or_clone', ['forks/fork'])).$2,
        1,
      );
      expect(File(p.join(fork.path, 'file')).readAsStringSync(), 'x\n');
      expect((await lib(h2, 'tom_repo_present_or_clone', ['no/entry'])).$2, 1);
    },
  );

  // ---- H. repos.py
  String reposPy() => p.join(fleetLib, 'repos.py');

  test(
    'BK-FXR-93: an invalid repos.yaml: exit 3, each finding named, nothing '
    'printed [2027-01-02]',
    skip: skip,
    () {
      final bad = File(p.join(scratch.path, 'bad.yaml'))
        ..writeAsStringSync('''
version: 1
root: {url: x, branch: main}
repos:
  - {path: a, url: u, kind: code, branch: main}
  - {path: a, url: u, kind: code, branch: main}
  - {path: ../b, url: u, kind: code, branch: main}
  - {path: c, url: u, kind: upstream, pin: abc}
  - {path: d, url: u, kind: code}
  - {path: e, url: u, kind: nonsense, branch: main}
links:
  - {path: f}
''');
      final r = Process.runSync(skillPython!, [
        reposPy(),
        bad.path,
        'validate',
      ]);
      expect(r.exitCode, 3);
      for (final want in [
        'listed twice',
        'relative path inside the root',
        '40-digit',
        'no `branch`',
        'is none of',
        'no `target`',
      ]) {
        expect('${r.stderr}', contains(want));
      }
      expect(
        '${Process.runSync(skillPython!, [reposPy(), bad.path, 'entries']).stdout}',
        isEmpty,
      );
    },
  );

  test(
    'BK-FXR-94: the fixture\'s repos.yaml is valid [2027-01-02]',
    skip: skip,
    () => expect(
      Process.runSync(skillPython!, [
        reposPy(),
        p.join(h1, 'repos.yaml'),
        'validate',
      ]).exitCode,
      0,
    ),
  );

  test(
    'BK-FXR-95: without PyYAML the rows are the same, and they are there '
    '(8) [2027-01-02]',
    skip: skip,
    () {
      final args = [p.join(h1, 'repos.yaml'), '--host', 'host2'];
      final with_ =
          '${Process.runSync(skillPython!, [reposPy(), ...args]).stdout}'
              .replaceAll('\r', '');
      final without =
          '${Process.runSync(skillPython!, withoutPyYaml(reposPy(), args)).stdout}'
              .replaceAll('\r', '');
      expect(without, with_);
      expect(without.split('\n').where((l) => l.isNotEmpty), hasLength(8));
    },
  );
}
